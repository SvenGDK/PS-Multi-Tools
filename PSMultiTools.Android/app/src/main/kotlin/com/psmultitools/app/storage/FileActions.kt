package com.psmultitools.app.storage

import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ClipboardManager
import android.content.ComponentName
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.DocumentsContract
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import androidx.core.net.toUri
import com.psmultitools.app.AppHost
import com.psmultitools.app.MainActivity
import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.text.t
import java.io.File

/** Hands results over to other apps. */
object FileActions {
    /** So many files one message to another app can name. */
    const val MOST_SHARED = 100

    fun canShare(entry: StorageEntry): Boolean = uriOf(entry) != null

    fun share(entries: List<StorageEntry>) {
        val uris = ArrayList(entries.mapNotNull(::uriOf))
        if (uris.isEmpty()) return
        // Android limits the size of a message to another app.
        if (uris.size > MOST_SHARED) return AppHost.toast(t("You can share up to {0} files at once.", MOST_SHARED))
        val intent = if (uris.size == 1) Intent(Intent.ACTION_SEND).putExtra(Intent.EXTRA_STREAM, uris[0]) else Intent(Intent.ACTION_SEND_MULTIPLE).putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
        intent.type = if (uris.size == 1) typeOf(entries.first { uriOf(it) != null }.name) else "*/*"
        start(Intent.createChooser(withAccess(intent, uris), null))
    }

    /** Opens a file with the app that the user has for its type. */
    fun open(entry: StorageEntry) {
        val uri = uriOf(entry) ?: return showFolder(entry)
        start(withAccess(Intent(Intent.ACTION_VIEW).setDataAndType(uri, typeOf(entry.name)), listOf(uri)))
    }

    /** Lets the user choose another app for a file, for example an emulator for a disc image. */
    fun openWith(entry: StorageEntry) {
        val uri = uriOf(entry) ?: return
        val view = withAccess(Intent(Intent.ACTION_VIEW).setDataAndType(uri, typeOf(entry.name)), listOf(uri))
        start(Intent.createChooser(view, null).putExtra(Intent.EXTRA_EXCLUDE_COMPONENTS, arrayOf(ComponentName(AppHost.context, MainActivity::class.java))))
    }

    /** Opens the folder of a file, or the folder itself, in the file manager. */
    fun showFolder(entry: StorageEntry) {
        val uri = when (entry) {
            is DiskFile -> systemUri(entry.file.parentFile!!)
            is DiskFolder -> systemUri(entry.file)
            is DocumentPlace -> entry.folderUri
            else -> null
        }
        val folder = uri?.let { Intent(Intent.ACTION_VIEW).setDataAndType(it, DocumentsContract.Document.MIME_TYPE_DIR).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION) }
        if (folder == null || !tryStart(folder)) start(Intent(android.app.DownloadManager.ACTION_VIEW_DOWNLOADS))
    }

    /** Opens a web page. */
    fun browse(address: String) = start(Intent(Intent.ACTION_VIEW, address.toUri()))

    /** Copies a text. Android 13 and newer show that themselves, older versions need a message. */
    fun copy(text: String) {
        try {
            AppHost.context.getSystemService(ClipboardManager::class.java).setPrimaryClip(ClipData.newPlainText("PS Multi Tools", text))
        } catch (_: RuntimeException) {
            // The system takes about 500,000 letters.
            AppHost.toast(t("The text is too long for the clipboard."))
            return
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) AppHost.toast(t("Copied to the clipboard."))
    }

    fun shareText(text: String) = start(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text), null))

    private fun uriOf(entry: StorageEntry): Uri? = when (entry) {
        is DiskFile -> FileProvider.getUriForFile(AppHost.context, "${AppHost.context.packageName}.files", entry.file)
        is DocumentPlace -> entry.fileUri
        else -> null
    }

    /** The name that the file manager of the system has for a folder of the internal storage. */
    private fun systemUri(folder: File): Uri? {
        val root = android.os.Environment.getExternalStorageDirectory()
        if (!folder.startsWith(root)) return null
        return DocumentsContract.buildDocumentUri(Documents.SYSTEM, "primary:${folder.relativeTo(root).path}")
    }

    private fun typeOf(name: String): String = MimeTypeMap.getSingleton().getMimeTypeFromExtension(FileNames.extension(name).removePrefix(".")) ?: "application/octet-stream"

    /** Other apps only get access to files whose addresses stand in the clip data. */
    private fun withAccess(intent: Intent, uris: List<Uri>): Intent = intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION).apply {
        clipData = ClipData.newRawUri(null, uris[0]).also { clip -> uris.drop(1).forEach { clip.addItem(ClipData.Item(it)) } }
    }

    private fun start(intent: Intent) {
        if (!tryStart(intent)) AppHost.toast(t("No app on this device can open this."))
    }

    private fun tryStart(intent: Intent): Boolean = try {
        AppHost.context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        true
    } catch (_: ActivityNotFoundException) {
        false
    } catch (_: SecurityException) {
        false
    }
}

/** The addresses of a document. */
internal interface DocumentPlace {
    /** For the app itself. */
    val address: Uri

    /** For other apps, null for folders. */
    val fileUri: Uri?

    /** The folder for other apps. */
    val folderUri: Uri?
}
