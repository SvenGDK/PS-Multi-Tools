package com.psmultitools.app.tools.connection

import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import androidx.core.net.toUri
import com.psmultitools.app.AppHost
import com.psmultitools.app.storage.Documents
import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.asInputStream
import com.psmultitools.core.io.quietly
import com.psmultitools.core.io.requireSpace
import com.psmultitools.core.io.sha256
import com.psmultitools.core.io.toHex
import com.psmultitools.core.io.write
import java.io.File

/**
 * Files that the user chooses once and that the app needs again after a restart. The functions work with files, so they belong on a worker thread.
 * @param name Folder for copies in the private storage of the app.
 */
internal class KeptFiles(private val name: String) {
    private val copies: File get() = File(AppHost.context.filesDir, name)

    /** Returns the address for [find]. The app makes a copy of files that only stay for a moment, for example of another app. */
    fun keep(file: StorageFile): Pair<String, StorageFile> {
        val address = Documents.addressOf(file)
        if (address != null && stays(file, address)) return address.toString() to file
        // Files of different apps can have the same name, so every copy has a folder of its own. The same file always gets the same one.
        val id = sha256((address?.toString() ?: file.location).toByteArray()).toHex(0, 8)
        val folder = DiskFolder(File(copies, id).apply { mkdirs() })
        folder.requireSpace(file.size)
        val copy = folder.write(FileNames.clean(file.name)) { output -> file.open().use { it.asInputStream().copyTo(output, 1 shl 18) } } as DiskFile
        return Uri.fromFile(copy.file).toString() to copy
    }

    /** The file, or null when it is gone. */
    fun find(address: String): StorageFile? = try {
        Documents.file(AppHost.context, address.toUri()).takeUnless { it is DiskFile && !it.file.isFile }
    } catch (_: Exception) {
        // The access to the file or the app that had offered it is gone.
        null
    }

    /** Deletes the copy of a file when the app has made one. */
    fun forget(address: String) {
        val folder = File(address.toUri().path.orEmpty()).parentFile
        if (folder?.parentFile == copies) quietly { DiskFolder(folder).delete() }
    }

    /** Whether the app can still read a file after a restart. The user has to have chosen a document itself or a folder above it. */
    private fun stays(file: StorageFile, address: Uri): Boolean {
        if (file is DiskFile) return !file.file.startsWith(AppHost.context.cacheDir)
        val resolver = AppHost.context.contentResolver
        quietly { resolver.takePersistableUriPermission(address, Intent.FLAG_GRANT_READ_URI_PERMISSION) }
        return resolver.persistedUriPermissions.any {
            val isInside = DocumentsContract.isTreeUri(it.uri) && DocumentsContract.isTreeUri(address) && it.uri.authority == address.authority &&
                DocumentsContract.getTreeDocumentId(it.uri) == DocumentsContract.getTreeDocumentId(address)
            it.isReadPermission && (it.uri == address || isInside)
        }
    }
}
