package com.psmultitools.core.library

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.DetailRow
import com.psmultitools.core.Details
import com.psmultitools.core.files.BackupCandidate
import com.psmultitools.core.files.BackupGroups
import com.psmultitools.core.files.BackupInfo
import com.psmultitools.core.files.BackupSearch
import com.psmultitools.core.formats.FileKind
import com.psmultitools.core.formats.SfoKeys
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.Counts
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t

/**
 * A backup in the library. Unknown values are "". An entry never changes: what is learned later makes a new one with the same [key].
 * Region, group and format are English, show them with t(entry.region).
 */
class LibraryEntry internal constructor(
    internal val candidate: BackupCandidate,
    val kind: FileKind,
    internal val info: BackupInfo,
    val title: String,
    /** Something the user should know, for example that files are missing, or null. */
    val note: String? = null,
    /** Size of all files. 0 for a folder until [LibraryScanner.measure] has looked at it. */
    val size: Long = candidate.files.sumOf { it.size },
    /** What the internet knows about a PS1 or PS2 game, or null. */
    val data: GameData? = null,
    /** True for a PS1 or PS2 game that is not in the title lists. */
    val isNamedByFile: Boolean = false,
) {
    /** The folder of a game, a file, or the CUE sheet of a disc. */
    val entry: StorageEntry get() = candidate.entry

    /** All files of the backup: the parts of a split package, or a CUE sheet with its tracks. Empty for folders. */
    val files: List<StorageFile> get() = candidate.files

    val isFolder: Boolean get() = entry is StorageFolder

    /** Its place below the folder that was searched, for example "PS1/Game.cue". */
    val path: String get() = candidate.path

    /** The same for every version of an entry. */
    val key: String = entry.location

    val console: ConsoleId get() = info.console

    /** Title ID, for example SLES-01234 or CUSA00900. */
    val id: String get() = info.id

    val contentId: String get() = info.contentId

    /** "Europe", "USA", "Japan", ... Homebrew of PS4 and PS5 has content IDs that belong to no region. */
    val region: String get() = if (contentId.startsWith("IV")) mark("Homebrew") else info.region

    /** "Games", "Updates", "Add-ons", "Apps", "Homebrew", "PS1 classics", ... */
    val group: String get() = info.group

    /** "Folder", "PKG", "ISO", "BIN/CUE", ... */
    val format: String = when {
        isFolder -> mark("Folder")
        kind == FileKind.Cue -> "BIN/CUE"
        entry.name.endsWith(BackupSearch.PS2_CLASSIC, ignoreCase = true) -> "BIN.ENC"
        // A split image ends with .iso.0.
        FileNames.extension(entry.name).drop(1).all { it in '0'..'9' } -> "ISO"
        else -> FileNames.extension(entry.name).drop(1).uppercase()
    }

    /** Version of the game, for example 1.05. */
    val version: String get() = TitleTexts.version(info.version)

    /** Lowest firmware, for example 4.75. */
    val firmware: String get() = TitleTexts.version(info.firmware)

    /** Addresses of cover pictures, the best one first. PS1 and PS2 discs have no picture, all others have one inside. */
    val covers: List<String> by lazy {
        val found = data?.coverUrl.orEmpty()
        (CoverAddresses.of(console, id, title) + found).filter { it.isNotEmpty() }.distinct()
    }

    /** True when the picture from the internet is better than the one in the backup. The icon of a PS Vita game is round and small. */
    val prefersOnlineCover: Boolean get() = console == ConsoleId.Vita && covers.isNotEmpty()

    /** ID and size for the line below the title. The size stays in one piece when both do not fit into it. */
    val subtitle: String get() = listOf(id, if (size > 0) ByteSize.format(size).replace(' ', '\u00A0') else "").filter { it.isNotEmpty() }.joinToString("  ")

    /** Two letters for entries without cover. */
    val initials: String get() = title.split(' ').filter { it.isNotEmpty() && it[0].isLetterOrDigit() }.take(2).joinToString("") { it[0].uppercase() }

    /** The rows for the details, in the language of the app. */
    fun details(): List<DetailRow> = Details().apply {
        add(t("Format"), formatText())
        add(t("Size"), if (size > 0) ByteSize.format(size) else null)
        add(t("Region"), t(region))
        add(t("Category"), categoryText())
        add(t("Version"), version)
        add(t("Firmware"), if (firmware.isEmpty()) null else t("{0} or newer", firmware))
        add(t("Content ID"), contentId)
        if (files.size > 1 && kind != FileKind.Cue) add(t("Files"), Counts.files(files.size))
        add(t("Folder"), if (isFolder) entry.location else candidate.place?.folder?.location)
        if (data != null) {
            add(t("Genre"), data.genre)
            add(t("Developer"), data.developer)
            add(t("Publisher"), data.publisher)
            add(t("Release date"), data.releaseDate)
        }
    }.rows

    internal fun with(size: Long): LibraryEntry = LibraryEntry(candidate, kind, info, title, note, size, data, isNamedByFile)

    /** The title lists do not know every game. Then the title of the site is better than the name of the file. */
    internal fun with(data: GameData): LibraryEntry =
        LibraryEntry(candidate, kind, info, if (isNamedByFile && data.title.isNotEmpty()) data.title else title, note, size, data, isNamedByFile)

    private fun formatText(): String = when {
        candidate.game?.isProtected == true -> t("Folder, files encrypted (PFS)")
        kind == FileKind.PopsImage -> t("VCD for POPS")
        kind == FileKind.Cue && files.size > 2 -> t(files.size - 1, "BIN/CUE with {0} file", "BIN/CUE with {0} files", files.size - 1)
        format == "BIN.ENC" -> t("PS2 classic for the PS3")
        else -> t(format)
    }

    private fun categoryText(): String = when (console) {
        ConsoleId.PS3 -> SfoKeys.categoryName(info.category, ConsoleId.PS3)
        ConsoleId.PS4 -> TitleTexts.ps4Category(info.category)
        ConsoleId.PS5 -> if (group == BackupGroups.HOMEBREW) t(group) else t(info.type)
        ConsoleId.PSP -> if (group == BackupGroups.PS1_CLASSICS) t("PS1 classic") else if (group == BackupGroups.HOMEBREW) t(group) else TitleTexts.pspCategory(info.category)
        ConsoleId.Vita -> if (group == BackupGroups.THEMES) t("Theme") else if (group == BackupGroups.MOBILE) group else TitleTexts.vitaCategory(info.category)
        else -> ""
    }

    override fun toString(): String = title
}

/** Where covers are found in the internet. */
object CoverAddresses {
    private const val COLLECTION = "https://raw.githubusercontent.com/SvenGDK/PSMT-Covers/main/"

    /**
     * Addresses to try for a game, the best one first. Only PS1, PS2 and PS Vita have a collection of covers.
     * @param title The site for PS1 games sorts its covers by the title.
     */
    fun of(console: ConsoleId, id: String, title: String): List<String> = when {
        id.isEmpty() -> emptyList()
        console == ConsoleId.PS1 || console == ConsoleId.PS2 -> listOfNotNull("$COLLECTION${console.name}/$id.jpg", PsxDataCenter.guessCover(console, id, title))
        console == ConsoleId.Vita && id.startsWith("PCS", ignoreCase = true) && BackupInfo.regionOf(id).isNotEmpty() -> listOf("${COLLECTION}PSVita/$id.png")
        else -> emptyList()
    }
}
