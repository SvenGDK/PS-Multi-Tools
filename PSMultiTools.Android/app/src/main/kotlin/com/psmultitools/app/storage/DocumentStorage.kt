package com.psmultitools.app.storage

import android.content.ContentResolver
import android.content.Context
import android.database.Cursor
import android.net.Uri
import android.os.Environment
import android.os.ParcelFileDescriptor
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import android.provider.OpenableColumns
import android.system.ErrnoException
import android.system.Os
import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.PendingFile
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.RandomTarget
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.quietly
import com.psmultitools.core.text.t
import java.io.File
import java.io.FileNotFoundException
import java.io.IOException

/** Files and folders that the user has chosen with the system picker or that another app has shared. */
object Documents {
    /** A single file. */
    fun file(context: Context, uri: Uri): StorageFile {
        if (uri.scheme == ContentResolver.SCHEME_FILE) return DiskFile(File(uri.path.orEmpty()))
        var name = ""
        var size = -1L
        var modified = 0L
        try {
            context.contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME).let { if (it >= 0 && !cursor.isNull(it)) name = cursor.getString(it) }
                    cursor.getColumnIndex(OpenableColumns.SIZE).let { if (it >= 0 && !cursor.isNull(it)) size = cursor.getLong(it) }
                    cursor.getColumnIndex(Document.COLUMN_LAST_MODIFIED).let { if (it >= 0 && !cursor.isNull(it)) modified = cursor.getLong(it) }
                }
            }
        } catch (error: SecurityException) {
            throw UserException(t("The app has no access to this file anymore. Choose it again."), error)
        } catch (error: IllegalArgumentException) {
            // The answer of the system storage for a file in a chosen folder.
            throw UserException(t("This file does not exist anymore."), error)
        }
        if (name.isEmpty()) name = uri.lastPathSegment?.substringAfterLast('/').orEmpty().ifEmpty { "file" }
        // Not every app tells the size. Finding it out can take time and fail, so it happens here and not where a page shows it.
        if (size < 0) size = DocumentFile(context, uri, name, size, modified).size
        return DocumentFile(context, uri, name, size, modified)
    }

    /** A file from another app. A path must lead to the shared storage, so no app can make this one open its own private files. */
    fun received(context: Context, uri: Uri): StorageFile {
        if (uri.scheme == ContentResolver.SCHEME_FILE && !File(uri.path.orEmpty()).canonicalFile.startsWith("/storage")) {
            throw UserException(t("The app has no access to this file anymore. Choose it again."))
        }
        return file(context, uri)
    }

    /** A folder that the user has allowed the app to use, or one below it. */
    fun folder(context: Context, address: Uri): StorageFolder {
        if (address.scheme == ContentResolver.SCHEME_FILE) return DiskFolder(File(address.path.orEmpty()))
        val id = if (address.pathSegments.size > 2) DocumentsContract.getDocumentId(address) else DocumentsContract.getTreeDocumentId(address)
        val uri = DocumentsContract.buildDocumentUriUsingTree(address, id)
        val name = try {
            context.contentResolver.query(uri, arrayOf(Document.COLUMN_DISPLAY_NAME), null, null, null)?.use { if (it.moveToFirst()) it.getString(0) else null }
        } catch (error: SecurityException) {
            throw UserException(t("The app has no access to this folder anymore. Choose it again."), error)
        } catch (error: IllegalArgumentException) {
            throw UserException(t("The folder does not exist anymore."), error)
        } ?: throw UserException(t("The folder does not exist anymore."))
        return DocumentFolder(context, uri, name, 0)
    }

    /** The address for [file] or [folder], null for entries that are no real files. */
    fun addressOf(entry: StorageEntry): Uri? = when (entry) {
        is DiskFile -> Uri.fromFile(entry.file)
        is DiskFolder -> Uri.fromFile(entry.file)
        is DocumentPlace -> entry.address
        else -> null
    }

    /** The same text for the same file or folder, no matter through which chosen folder the app reaches it. */
    fun keyOf(entry: StorageEntry): String {
        val address = addressOf(entry) ?: return entry.location
        return if (address.scheme == ContentResolver.SCHEME_CONTENT && address.pathSegments.size > 1) "${address.authority}/${DocumentsContract.getDocumentId(address)}" else address.toString()
    }

    /** Keeps the access to a chosen file or folder, also after a restart of the device. */
    fun keepAccess(context: Context, uri: Uri) = quietly {
        context.contentResolver.takePersistableUriPermission(uri, android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION or android.content.Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
    }

    /**
     * Gives a document another name and returns its new address. The system storage silently makes "name (1)" of a name that exists,
     * so this function looks at the names before and after the change.
     */
    internal fun rename(context: Context, uri: Uri, from: String, to: String): Uri {
        if (from == to) return uri
        val resolver = context.contentResolver

        fun change(document: Uri, name: String): Uri = try {
            DocumentsContract.renameDocument(resolver, document, name) ?: throw IOException("no address")
        } catch (error: Exception) {
            throw UserException(t("{0} could not be renamed.", from), error)
        }

        // Its drives do not tell upper and lower case apart. A change of the case alone needs a name in between.
        val isCaseOnly = from.equals(to, ignoreCase = true)
        if (!isCaseOnly && siblingOf(uri, to)?.let { nameOf(resolver, it) } != null) throw UserException(t("{0} already exists.", to))
        val next = change(if (isCaseOnly) change(uri, "$to.${System.nanoTime().toString(36)}") else uri, to)
        val name = nameOf(resolver, next)
        if (name != null && name != to) {
            quietly { DocumentsContract.renameDocument(resolver, next, from) }
            throw UserException(t("{0} already exists.", to))
        }
        return next
    }

    /** The name of a document, null when it does not exist or its app does not tell. */
    private fun nameOf(resolver: ContentResolver, uri: Uri): String? = try {
        resolver.query(uri, arrayOf(Document.COLUMN_DISPLAY_NAME), null, null, null)?.use { if (it.moveToFirst()) it.getString(0) else null }
    } catch (_: Exception) {
        null
    }

    /** The address that another name in the same folder has. Only the system storage builds its addresses from the path. */
    private fun siblingOf(uri: Uri, name: String): Uri? {
        if (uri.authority != SYSTEM || !DocumentsContract.isTreeUri(uri)) return null
        val id = DocumentsContract.getDocumentId(uri)
        val folder = if ('/' in id) id.substringBeforeLast('/') + "/" else id.substringBefore(':') + ":"
        return DocumentsContract.buildDocumentUriUsingTree(uri, folder + name)
    }

    /** The system app for the internal storage, memory cards and USB drives. */
    internal const val SYSTEM = "com.android.externalstorage.documents"

    /** The place in words: "Download/Games/a.iso" or "USB: Games". The system storage names its documents "volume:path". */
    internal fun locationOf(uri: Uri, name: String): String {
        val id = try {
            DocumentsContract.getDocumentId(uri)
        } catch (_: IllegalArgumentException) {
            return name
        }
        if (uri.authority != SYSTEM || ':' !in id) return name
        val volume = id.substringBefore(':')
        val path = id.substringAfter(':')
        return if (volume == "primary") path.ifEmpty { t("Internal storage") } else if (path.isEmpty()) volume else "$volume/$path"
    }

    /** The folder of a document of the system storage, null when it is not known. */
    internal fun parentOf(uri: Uri): Uri? {
        if (uri.authority != SYSTEM) return null
        val id = DocumentsContract.getDocumentId(uri)
        return DocumentsContract.buildDocumentUri(uri.authority, if ('/' in id) id.substringBeforeLast('/') else id.substringBefore(':') + ":")
    }

    /** The real place of a document of the system storage. Only good for questions about free space. */
    internal fun diskOf(uri: Uri): File? {
        if (uri.authority != SYSTEM) return null
        val id = DocumentsContract.getDocumentId(uri)
        return if (id.startsWith("primary:")) Environment.getExternalStorageDirectory() else File("/storage/${id.substringBefore(':')}")
    }
}

private class DocumentFile(
    private val context: Context,
    private val uri: Uri,
    override val name: String,
    private val knownSize: Long,
    override val modified: Long,
) : StorageFile, DocumentPlace {
    override val address: Uri get() = uri
    override val fileUri: Uri get() = uri
    override val folderUri: Uri? get() = Documents.parentOf(uri)

    override val location: String get() = Documents.locationOf(uri, name)

    override val size: Long by lazy { if (knownSize >= 0) knownSize else open().use { it.size } }

    override fun open(): RandomSource {
        val file = descriptor("r")
        return if (FileDescriptorTarget.canSeek(file)) FileDescriptorTarget(file) else copy(file)
    }

    override fun edit(): RandomTarget {
        val file = descriptor("rw")
        if (FileDescriptorTarget.canSeek(file)) return FileDescriptorTarget(file)
        quietly { file.close() }
        throw UserException(t("The app that offers {0} does not allow changes. Copy the file to this device first.", name))
    }

    override fun replace(data: ByteArray) = ParcelFileDescriptor.AutoCloseOutputStream(descriptor("wt")).use { it.write(data) }

    override fun rename(name: String): StorageEntry = DocumentFile(context, Documents.rename(context, uri, this.name, name), name, knownSize, modified)

    override fun delete() {
        val isDeleted = try {
            DocumentsContract.deleteDocument(context.contentResolver, uri)
        } catch (error: Exception) {
            throw UserException(t("{0} could not be deleted.", name), error)
        }
        if (!isDeleted) throw UserException(t("{0} could not be deleted.", name))
    }

    private fun descriptor(mode: String): ParcelFileDescriptor = try {
        context.contentResolver.openFileDescriptor(uri, mode) ?: throw FileNotFoundException(name)
    } catch (error: Exception) {
        val problem = when {
            error !is SecurityException && !exists() -> t("{0} does not exist anymore.", name)
            mode != "r" -> t("The app cannot change {0}. The file or its drive is write-protected.", name)
            error is SecurityException -> t("The app has no access to {0} anymore. Choose it again.", name)
            else -> t("{0} could not be opened.", name)
        }
        throw UserException(problem, error)
    }

    /** False when the app that offers the file does not know it anymore. For files in a chosen folder, the system storage reports this as a wrong address. */
    private fun exists(): Boolean = try {
        context.contentResolver.query(uri, null, null, null, null)?.use { it.moveToFirst() } == true
    } catch (_: IllegalArgumentException) {
        false
    } catch (_: Exception) {
        true
    }

    /** Some apps, for example for cloud storage, send a file only from start to end. Its content is copied to the memory of the app first. */
    private fun copy(file: ParcelFileDescriptor): RandomSource {
        val copy = File.createTempFile("stream", null, TemporaryFiles.folder(context))
        try {
            ParcelFileDescriptor.AutoCloseInputStream(file).use { input ->
                copy.outputStream().use { output ->
                    val buffer = ByteArray(1 shl 20)
                    var done = 0L
                    while (true) {
                        val read = input.read(buffer)
                        if (read < 0) break
                        done += read
                        if (done > MOST_COPY) throw UserException(t("The app that offers {0} does not allow quick access to large files. Copy the file to this device first.", name))
                        output.write(buffer, 0, read)
                    }
                }
            }
            return FileDescriptorTarget(ParcelFileDescriptor.open(copy, ParcelFileDescriptor.MODE_READ_ONLY)) { copy.delete() }
        } catch (error: Exception) {
            copy.delete()
            throw error
        }
    }

    private companion object {
        const val MOST_COPY = 1L shl 30
    }
}

private class DocumentFolder(private val context: Context, private val uri: Uri, override val name: String, override val modified: Long) : StorageFolder, DocumentPlace {
    override val address: Uri get() = uri
    override val fileUri: Uri? get() = null
    override val folderUri: Uri get() = DocumentsContract.buildDocumentUri(uri.authority, DocumentsContract.getDocumentId(uri))

    private val resolver get() = context.contentResolver

    override val location: String get() = Documents.locationOf(uri, name)

    override fun list(): List<StorageEntry> {
        val children = DocumentsContract.buildChildDocumentsUriUsingTree(uri, DocumentsContract.getDocumentId(uri))
        val entries = ArrayList<StorageEntry>()
        try {
            resolver.query(children, COLUMNS, null, null, null)?.use { cursor ->
                while (cursor.moveToNext()) read(cursor)?.let { entries += it }
            } ?: throw UserException(t("The app could not read the folder {0}.", location))
        } catch (error: SecurityException) {
            throw UserException(t("The app has no access to this folder anymore. Choose it again."), error)
        } catch (error: IllegalArgumentException) {
            throw UserException(t("The folder does not exist anymore."), error)
        }
        return entries
    }

    /** The system storage builds the names of its documents from the path, so one entry is found without reading the whole folder. */
    override fun find(name: String): StorageEntry? {
        if (uri.authority != Documents.SYSTEM) return super.find(name)
        val id = DocumentsContract.getDocumentId(uri)
        val child = DocumentsContract.buildDocumentUriUsingTree(uri, if (id.endsWith(':')) id + name else "$id/$name")
        return try {
            resolver.query(child, COLUMNS, null, null, null)?.use { if (it.moveToFirst()) read(it) else null } ?: super.find(name)
        } catch (_: Exception) {
            // The provider reports a missing file with an error. The name can still exist in upper or lower case.
            super.find(name)
        }
    }

    override fun folder(name: String): StorageFolder {
        find(name)?.let { return it as? StorageFolder ?: throw UserException(t("{0} is a file, not a folder.", name)) }
        return DocumentFolder(context, create(Document.MIME_TYPE_DIR, name), name, System.currentTimeMillis())
    }

    /** The file gets its final name at the end. Until then its name ends with .part, so other apps do not open it. */
    override fun create(name: String): PendingFile {
        val part = create("application/octet-stream", "$name.part")
        val target = try {
            FileDescriptorTarget(resolver.openFileDescriptor(part, "rw") ?: throw FileNotFoundException(name))
        } catch (error: Exception) {
            quietly { DocumentsContract.deleteDocument(resolver, part) }
            throw error
        }
        return object : PendingFile {
            private var isDone = false
            override val target: RandomTarget = target

            override fun commit(): StorageFile {
                val size = target.size
                target.close()
                val old = find(name)
                if (old is StorageFolder) throw UserException(t("{0} is a folder, not a file.", name))
                if (old != null) {
                    old.delete()
                    // From here on the new file is the only one. It stays, whatever happens to its name.
                    isDone = true
                }
                val final = Documents.rename(context, part, "$name.part", name)
                isDone = true
                return DocumentFile(context, final, name, size, System.currentTimeMillis())
            }

            override fun close() {
                if (isDone) return
                isDone = true
                quietly { target.close() }
                quietly { DocumentsContract.deleteDocument(resolver, part) }
            }
        }
    }

    override fun rename(name: String): StorageEntry = DocumentFolder(context, Documents.rename(context, uri, this.name, name), name, modified)

    override fun delete() {
        val isDeleted = try {
            DocumentsContract.deleteDocument(resolver, uri)
        } catch (error: Exception) {
            throw UserException(t("{0} could not be deleted.", name), error)
        }
        if (!isDeleted) throw UserException(t("{0} could not be deleted.", name))
    }

    override val free: Long?
        get() = try {
            Documents.diskOf(uri)?.let { Os.statvfs(it.path).run { f_bavail * f_frsize } }
        } catch (_: ErrnoException) {
            null
        }

    private fun read(cursor: Cursor): StorageEntry? {
        val child = DocumentsContract.buildDocumentUriUsingTree(uri, cursor.getString(0))
        val name = cursor.getString(1) ?: return null
        val modified = if (cursor.isNull(4)) 0 else cursor.getLong(4)
        if (cursor.getString(2) == Document.MIME_TYPE_DIR) return DocumentFolder(context, child, name, modified)
        return DocumentFile(context, child, name, if (cursor.isNull(3)) -1 else cursor.getLong(3), modified)
    }

    private fun create(type: String, name: String): Uri = try {
        DocumentsContract.createDocument(resolver, uri, type, name)
    } catch (error: SecurityException) {
        throw UserException(t("The app has no access to this folder anymore. Choose it again."), error)
    } catch (error: Exception) {
        throw UserException(t("The app could not create {0} in {1}. Check whether the drive is write-protected.", name, location), error)
    } ?: throw UserException(t("The app could not create {0} in {1}. Check whether the drive is write-protected.", name, location))

    private companion object {
        val COLUMNS = arrayOf(Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME, Document.COLUMN_MIME_TYPE, Document.COLUMN_SIZE, Document.COLUMN_LAST_MODIFIED)
    }
}
