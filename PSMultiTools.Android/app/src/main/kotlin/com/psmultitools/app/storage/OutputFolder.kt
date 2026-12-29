package com.psmultitools.app.storage

import android.content.Context
import android.media.MediaScannerConnection
import android.os.Environment
import androidx.core.net.toUri
import com.psmultitools.app.settings.SettingsStore
import com.psmultitools.app.shell.Permissions
import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.text.t
import java.io.File

/** Files that the app needs for a short time. They are deleted at the next start. */
object TemporaryFiles {
    private val session = System.currentTimeMillis().toString(36)

    fun folder(context: Context): File = context.cacheDir.resolve("work/$session").apply { mkdirs() }

    /** Deletes what earlier starts have left. */
    fun clear(context: Context) {
        context.cacheDir.resolve("work").listFiles().orEmpty().filter { it.name != session }.forEach { it.deleteRecursively() }
    }
}

/** The folder for results: Download/PS Multi Tools, or the one that the user has chosen in the settings. */
class OutputFolder(private val context: Context, private val settings: SettingsStore, private val permissions: Permissions) {
    /** The usual folder. The app needs no permission for its own files there. */
    val usual: File get() = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), "PS Multi Tools")

    val isUsual: Boolean get() = settings.current.outputFolder == null

    /** Name for the user, for example "Download/PS Multi Tools". */
    val label: String
        get() = settings.current.outputFolder?.let {
            try {
                Documents.folder(context, it.toUri()).location
            } catch (error: UserException) {
                error.message.orEmpty()
            }
        } ?: "${Environment.DIRECTORY_DOWNLOADS}/PS Multi Tools"

    /** Opens the folder and creates it when it is missing. Jobs call this, because it can ask the user for a permission. */
    fun open(): StorageFolder {
        settings.current.outputFolder?.let { return Documents.folder(context, it.toUri()) }
        if (!permissions.downloadFolder()) throw UserException(t("Android does not allow the app to write into the folder {0}. Allow it in the settings of Android or choose another output folder in the settings of the app.", label))
        val folder = usual
        if (!folder.isDirectory && !folder.mkdirs() && !folder.isDirectory) throw UserException(t("The folder {0} could not be created.", folder.path))
        return DiskFolder(folder)
    }

    /** The folder when it exists already. */
    fun find(): StorageFolder? = settings.current.outputFolder?.let { Documents.folder(context, it.toUri()) } ?: usual.takeIf { it.isDirectory }?.let(::DiskFolder)

    /** Tells the system about new files, so the gallery, other apps and a computer on the USB cable see them at once. */
    fun announce(entries: List<StorageEntry>) {
        val paths = entries.mapNotNull {
            when (it) {
                is DiskFile -> it.file.path
                is DiskFolder -> it.file.path
                // Files in the folder of another app are the matter of that app.
                else -> null
            }
        }
        if (paths.isNotEmpty()) MediaScannerConnection.scanFile(context, paths.toTypedArray(), null, null)
    }
}
