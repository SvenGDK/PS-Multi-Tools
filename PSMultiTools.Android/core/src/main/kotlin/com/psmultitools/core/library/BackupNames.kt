package com.psmultitools.core.library

import com.psmultitools.core.files.BLANKS
import com.psmultitools.core.files.TitleIds
import com.psmultitools.core.io.FileNames

/** Title and title ID as a file name tells them. The ID is "" when the name has none. */
data class NameParts(val title: String, val id: String)

/** Reads title and title ID out of the file names that backup managers use: "BLES01234-[Game]", "Game [BLES01234].iso", "SLES_012.34.Game.iso". */
object BackupNames {
    private const val LETTERS = "(?:[BUN][CLP][A-Z]{2}|S[CLI][A-Z]{2}|MRTC|KTGS|KOEI|XC[A-Z]{2}|XL[A-Z]{2})"
    private const val ID = "($LETTERS[-_]?[0-9]{3}\\.?[0-9]{2})"

    private val extensions = listOf(".bin.enc", ".iso.0", ".iso", ".bin", ".cue", ".img", ".mdf", ".pkg", ".cso", ".zso", ".dax", ".vcd", ".pbp", ".vpk")

    /** ps3netsrv and IRISMAN put the console in front: "[PS2ISO] Game". */
    private val prefix = Regex("^\\[(?:PS2ISO|PSPISO|PSXISO|PS3ISO)\\][$BLANKS]*", RegexOption.IGNORE_CASE)
    private val idInFront = Regex("^$ID(?:[-_. ]+\\[?(.+?)\\]?)?$", RegexOption.IGNORE_CASE)
    private val idInBrackets = Regex("[$BLANKS]*[\\[(]$ID[\\])]", RegexOption.IGNORE_CASE)

    private val laterTrack = Regex("\\(Track[$BLANKS]*([0-9]+)\\)[$BLANKS]*$", RegexOption.IGNORE_CASE)
    private val discNumber = Regex("\\(Dis[ck][$BLANKS]*([0-9]+)", RegexOption.IGNORE_CASE)
    private val brackets = Regex("[$BLANKS]*[\\(\\[][^\\)\\]]*[\\)\\]]")
    private val popsName = Regex("IMAGE[0-9]", RegexOption.IGNORE_CASE)

    /** The name without the known endings. */
    fun withoutExtension(name: String): String = extensions.firstOrNull { name.endsWith(it, ignoreCase = true) }?.let { name.dropLast(it.length) } ?: name

    /** Splits a file or folder name. */
    fun parse(fileName: String): NameParts {
        val plain = withoutExtension(fileName)
        var name = prefix.replaceFirst(plain, "")
        var id = ""
        val front = idInFront.find(name)
        if (front != null) {
            id = front.groupValues[1]
            name = front.groupValues[2]
        } else {
            idInBrackets.find(name)?.let {
                id = it.groupValues[1]
                name = name.removeRange(it.range)
            }
        }
        return NameParts(name.trim(' ', '.', '-', '_').ifEmpty { plain }, normalize(id))
    }

    /** PS1 and PS2 use "SLES-01234", all others "BLES01234". */
    fun normalize(id: String): String {
        val known = TitleIds.normalize(id)
        return if (known != null && TitleIds.regionOf(known).isNotEmpty()) known else id.filter { it !in "-_." }.uppercase()
    }

    /** The ID of a PS1 or PS2 disc in a file name, null when there is none. Only letters count that these consoles use. */
    fun discId(fileName: String): String? = TitleIds.normalize(fileName)?.takeIf { TitleIds.regionOf(it).isNotEmpty() }

    /**
     * The title of a PS1 or PS2 disc: the file name without region, languages, version and track.
     * @param folderName POPS wants every image to be called IMAGE0.VCD. Then the folder has the name of the game.
     */
    fun discTitle(fileName: String, folderName: String? = null): String {
        val name = FileNames.stem(fileName)
        if (popsName.matches(name) && !folderName.isNullOrEmpty()) return folderName
        val clean = brackets.replace(name, "").replace('_', ' ').trim(' ', '-', '.')
        if (clean.isEmpty()) return name
        val disc = discNumber.find(name)?.groupValues?.get(1)
        return if (disc == null) clean else "$clean (Disc ${disc.trimStart('0')})"
    }

    /** "Game (Track 2).bin" belongs to "Game (Track 1).bin". A name such as "Track & Field.bin" is a game. */
    fun isLaterTrack(fileName: String): Boolean = laterTrack.find(FileNames.stem(fileName))?.groupValues?.get(1)?.trimStart('0').let { it != null && it != "1" && it.isNotEmpty() }
}
