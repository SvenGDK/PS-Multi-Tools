package com.psmultitools.core.ps3

import com.psmultitools.core.discs.isSpace
import com.psmultitools.core.formats.SfoFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.fileAt
import com.psmultitools.core.text.t
import java.text.Normalizer

/** A disc game as folder: the folder that contains PS3_GAME. */
object Ps3GameFolder {
    /** Folder with the packages, the title and the picture of a disc that only installs a game. */
    internal const val PACKAGE_FOLDER = "PS3_GAME/PKGDIR"

    private const val PARAMETERS = "PS3_GAME/PARAM.SFO"

    /** True for a folder that contains PS3_GAME with its parameters. */
    fun isGame(folder: StorageFolder): Boolean = folder.fileAt(PARAMETERS) != null

    /** Stops with a clear error when the folder is no disc game. */
    fun require(folder: StorageFolder) {
        if (!isGame(folder)) throw notGame(folder)
    }

    fun readSfo(gameFolder: StorageFolder): SfoFile = SfoFile.load(gameFolder.fileAt(PARAMETERS) ?: throw notGame(gameFolder))

    /** Title of the game, "" when there is none. */
    fun readTitle(gameFolder: StorageFolder): String = titleOf(readSfo(gameFolder)) { gameFolder.fileAt("$PACKAGE_FOLDER/PARAM.SFO")?.let { SfoFile.load(it) } }

    /** The title on one line. Discs that only install packages are called "Install Disc" and name the game in the parameters of the packages. */
    fun titleOf(sfo: SfoFile?, packages: () -> SfoFile? = { null }): String {
        val title = oneLine(sfo)
        return if (title.equals("Install Disc", ignoreCase = true)) oneLine(packages()).ifEmpty { title } else title
    }

    /** File name for a disc image: "Game title-BLES-01234". Only letters that every file system and the console can show, at most 32 for the title. */
    fun isoName(title: String, titleId: String): String {
        val text = StringBuilder()
        for (c in Normalizer.normalize(title, Normalizer.Form.NFD)) {
            if (text.length == 32) break
            if (Character.getType(c) == Character.NON_SPACING_MARK.toInt()) continue
            val plain = when (c) {
                ':', '?', '"', '<', '>', '|', '*' -> '_'
                '/', '\\' -> '-'
                in '!'..'~' -> c
                else -> ' '
            }
            if (plain != ' ' || (text.isNotEmpty() && text.last() != ' ')) text.append(plain)
        }
        return "${text.trim().ifEmpty { "PS3" }}-${dashedId(titleId)}"
    }

    /** "BLES01234" as it is on the disc: "BLES-01234". */
    fun dashedId(titleId: String): String = if (titleId.length > 4 && titleId[4] != '-') "${titleId.take(4)}-${titleId.drop(4)}" else titleId

    private fun oneLine(sfo: SfoFile?): String = sfo?.text("TITLE").orEmpty().map { if (isSpace(it)) ' ' else it }.joinToString("").split(' ').filter { it.isNotEmpty() }.joinToString(" ")

    private fun notGame(folder: StorageFolder) = UserException(t("{0} is not a disc game. Choose the folder that contains PS3_GAME with the file PARAM.SFO.", folder.location))
}
