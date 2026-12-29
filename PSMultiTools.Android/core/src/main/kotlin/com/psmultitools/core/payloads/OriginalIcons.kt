package com.psmultitools.core.payloads

import com.psmultitools.core.Outcome
import com.psmultitools.core.OutcomeState
import com.psmultitools.core.imaging.DdsImage
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.describe
import com.psmultitools.core.net.ConsoleFtp
import com.psmultitools.core.net.FtpEntry
import com.psmultitools.core.net.RemotePath
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t

/**
 * Brings back the icons of installed apps after the payload "App titles" has written on them. The console keeps every icon
 * twice: icon0.png is the one the payload changes, icon0.dds still has the original picture.
 */
object OriginalIcons {
    private const val FOLDER = "/user/appmeta"

    /** The original icons (icon0.dds) of all installed apps. */
    fun find(console: ConsoleFtp, operation: Operation): List<FtpEntry> = console.listTree(FOLDER, operation).filter { !it.isFolder && it.name.equals("icon0.dds", ignoreCase = true) }

    /** Writes a new icon0.png next to each original. */
    fun restore(console: ConsoleFtp, icons: List<FtpEntry>, operation: Operation): Outcome {
        var restored = 0
        var failed = 0
        icons.forEachIndexed { index, icon ->
            val folder = RemotePath.folderOf(icon.path)
            val app = RemotePath.nameOf(folder)
            operation.report(index.toLong(), icons.size.toLong(), t("Restoring {0}", app))
            try {
                if (restore(console, icon.path, RemotePath.combine(folder, "icon0.png"), operation)) {
                    operation.log(t("{0}: restored", app))
                    restored++
                } else {
                    operation.log(t("{0}: already restored", app))
                }
            } catch (error: UserException) {
                operation.log(Texts.titled(app, describe(error)))
                failed++
            }
        }
        operation.report(1, 1)
        val text = when {
            restored == 0 && failed == 0 -> t("All icons are already the originals.")
            else -> t(restored, "{0} icon was restored. Restart the PS5 to see it.", "{0} icons were restored. Restart the PS5 to see them.", restored)
        }
        if (failed == 0) return Outcome(text)
        return Outcome(Texts.sentences(text, t(failed, "{0} icon could not be restored. See the log.", "{0} icons could not be restored. See the log.", failed)), OutcomeState.Warning)
    }

    /** False when the picture is the original already. */
    private fun restore(console: ConsoleFtp, original: String, target: String, operation: Operation): Boolean {
        val picture = DdsImage.decode(console.read(original, operation) ?: throw UserException(t("The icon disappeared."))).toPng()
        if (console.read(target, operation)?.contentEquals(picture) == true) return false
        console.write(target, picture, operation)
        return true
    }
}
