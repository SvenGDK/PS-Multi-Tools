package com.psmultitools.core.library

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.files.BackupCandidate
import com.psmultitools.core.files.BackupFormats
import com.psmultitools.core.files.BackupGroups
import com.psmultitools.core.files.BackupInfo
import com.psmultitools.core.files.BackupReader
import com.psmultitools.core.files.BackupSearch
import com.psmultitools.core.files.DiscReader
import com.psmultitools.core.files.FindOptions
import com.psmultitools.core.files.GameFolder
import com.psmultitools.core.files.GameTitles
import com.psmultitools.core.formats.FileKind
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.describe
import com.psmultitools.core.net.mapParallel
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import java.io.IOException
import java.util.concurrent.CancellationException

/** A file or folder that looks like a backup but cannot be read. */
class SkippedBackup(val entry: StorageEntry, val path: String, val reason: String)

/** Finds the backups of all consoles below a folder: extracted games, packages, disc images, PBP and VPK files. */
class LibraryScanner internal constructor(
    private val foundIds: FoundIds?, private val titleOf: (ConsoleId, String) -> String?, private val reader: BackupReader, private val smallestDisc: Long,
) {
    /**
     * @param foundIds Remembers IDs that [searchId] has found.
     * @param titleOf Finds the title of a PS1 or PS2 game by its ID. The discs do not have it.
     */
    constructor(foundIds: FoundIds? = null, titleOf: (ConsoleId, String) -> String? = GameTitles::find) : this(foundIds, titleOf, BackupFormats, SMALLEST_DISC)

    /**
     * Searches a folder and everything below it. Both functions are called from several threads as soon as something is found.
     * @param consoles Backups of other consoles are left out.
     */
    fun scan(folder: StorageFolder, consoles: Set<ConsoleId>, operation: Operation, onFound: (LibraryEntry) -> Unit, onSkipped: (SkippedBackup) -> Unit) {
        operation.begin(t("Searching for backups"))
        val candidates = BackupSearch(reader, FindOptions(), isLibrary = true).find(folder, operation)
        BackupSearch.read(candidates, operation) { candidate ->
            try {
                read(candidate, consoles, operation)?.takeIf { it.console in consoles }?.let(onFound)
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                onSkipped(SkippedBackup(candidate.entry, candidate.path, describe(error)))
            }
        }
    }

    /** The entry with the size of its folder. Folders can have thousands of files, so this takes a while. */
    fun measure(entry: LibraryEntry, operation: Operation): LibraryEntry {
        var level = listOf(entry.entry as? StorageFolder ?: return entry)
        var size = 0L
        var depth = 0
        while (level.isNotEmpty() && depth++ < MAX_DEPTH) {
            val content = level.mapParallel(operation, READERS) { folder ->
                operation.throwIfCancelled()
                try {
                    folder.list()
                } catch (error: CancellationException) {
                    throw error
                } catch (_: Exception) {
                    emptyList() // A folder without access has no size.
                }
            }.flatten()
            size += content.sumOf { (it as? StorageFile)?.size ?: 0 }
            level = content.filterIsInstance<StorageFolder>()
        }
        return entry.with(size)
    }

    /** Searches the complete image of a PS1 or PS2 disc for its title ID, which takes up to some minutes. Returns the entry with all that depends on the ID. */
    fun searchId(entry: LibraryEntry, operation: Operation): LibraryEntry {
        operation.begin(t("Searching"))
        val image = imageOf(entry.candidate)
        val id = reader.findDiscId(image, entry.candidate.place?.near, wholeFile = true, operation) ?: throw UserException(t("The image contains no title ID."))
        foundIds?.add(image, id)
        return ofClassic(entry.candidate, entry.kind, consoleOf(id, entry.console), id, entry.note)
    }

    /** The picture in the backup as PNG, JPG or DDS, null when it has none. */
    internal fun readIcon(entry: LibraryEntry): ByteArray? {
        val candidate = entry.candidate
        candidate.game?.let { return it.readIcon() }
        if (BackupSearch.isPackage(entry.kind)) return reader.readIcon(candidate.entry, entry.kind, candidate.place?.near)
        if (entry.console != ConsoleId.PS3 && entry.console != ConsoleId.PSP) return null
        return reader.openDisc(candidate.entry as StorageFile, candidate.place?.near).use { disc -> iconFiles.firstNotNullOfOrNull { disc.readFile(it, GameFolder.MAX_PICTURE.toInt()) } }
    }

    /** Null for backups of other consoles and for files that are no backups. */
    private fun read(candidate: BackupCandidate, consoles: Set<ConsoleId>, operation: Operation): LibraryEntry? {
        val entry = candidate.entry
        if (entry.name.endsWith(BackupSearch.PS2_CLASSIC, ignoreCase = true)) return ofPs2Classic(candidate)
        val kind = when {
            candidate.kind != FileKind.Unknown -> candidate.kind
            FileNames.extension(entry.name) == ".vpk" -> FileKind.Archive
            else -> reader.kindOf(entry, candidate.place?.near)
        }
        val console = consoleOf(kind)
        if (BackupSearch.isOtherFile(entry, kind) || (console != null && console !in consoles)) return null
        candidate.problem?.let { throw UserException(it) }
        val game = candidate.game
        return when {
            game != null -> ofFolder(candidate, kind, game)
            BackupSearch.isPackage(kind) -> ofPackage(candidate, kind)
            kind == FileKind.OtherIso -> throw UserException(t("This is not a disc for a PlayStation console."))
            kind == FileKind.Unknown -> throw UserException(t("The file is damaged or is not a package."))
            // An audio CD is no backup of a game.
            candidate.sheet?.hasData == false || (candidate.sheet == null && BackupNames.isLaterTrack(entry.name)) -> null
            // Smaller files are programs or parts of other tools.
            kind in classicKinds && candidate.files.sumOf { it.size } < smallestDisc -> null
            else -> ofDisc(candidate, kind, consoles, operation)
        }
    }

    private fun ofFolder(candidate: BackupCandidate, kind: FileKind, game: GameFolder): LibraryEntry? {
        val read = game.read()
        // Game data belongs to another game, and save data cannot be started.
        if (game.isInstalled && read.category in dataCategories) return null
        val info = if (read.console == ConsoleId.PS5 && patchFolder.containsMatchIn(candidate.entry.name)) read.copy(group = BackupGroups.UPDATES, type = "Update") else read
        val missing = if (info.console == ConsoleId.PS5 && info.group == BackupGroups.GAMES) game.missingFiles() else emptyList()
        val note = Texts.sentences(
            if (info.console == ConsoleId.PS4 && info.group == BackupGroups.GAMES && !game.hasProgram) t("The program file eboot.bin is missing.") else null,
            firmwareNote(info),
            if (missing.isEmpty()) null else t("Files are missing: {0}.", Texts.listOf(missing)),
        )
        return create(candidate, kind, info, note)
    }

    private fun ofPackage(candidate: BackupCandidate, kind: FileKind): LibraryEntry {
        val info = reader.readPackage(candidate.entry, kind, candidate.place?.near)
        val note = when {
            info.missingBytes == 0L -> firmwareNote(info)
            info.console == ConsoleId.PS4 && candidate.files.size > 1 -> t("This package consists of several files. The PKG sender joins them while it sends. Merge the parts before you extract the package.")
            else -> t("The package is incomplete. {0} is missing.", ByteSize.format(info.missingBytes))
        }
        return create(candidate, kind, info, note)
    }

    private fun ofDisc(candidate: BackupCandidate, kind: FileKind, consoles: Set<ConsoleId>, operation: Operation): LibraryEntry {
        var console = consoleOf(kind)
        var problem: String? = null
        try {
            reader.openDisc(candidate.entry as StorageFile, candidate.place?.near).use { disc ->
                parametersOf(disc)?.let { return create(candidate, kind, it, sizeNote(candidate, it)) }
                val id = disc.titleId
                if (id == null && kind in signedKinds) return ofName(candidate, kind, consoleOf(kind)!!)
                if (id != null) return ofClassic(candidate, kind, if (disc.isPs2) ConsoleId.PS2 else ConsoleId.PS1, id, null)
                val isGame = disc.hasFile("SYSTEM.CNF") || disc.hasFile("PSX.EXE")
                // An image without any sign of the console can be anything.
                if (kind == FileKind.CompressedIso && !isGame) throw UserException(t("This is not a disc for a PlayStation console."))
                if (isGame) console = if (disc.isPs2) ConsoleId.PS2 else ConsoleId.PS1
            }
        } catch (error: Exception) {
            // The raw data of a damaged disc can still tell the ID.
            if (kind !in rawKinds || (error !is UserException && error !is IOException)) throw error
            operation.throwIfCancelled()
            problem = t("The files on this disc cannot be read. {0}", describe(error))
        }
        val image = imageOf(candidate)
        val id = reader.findDiscId(image, candidate.place?.near, wholeFile = false, operation) ?: foundIds?.find(image) ?: BackupNames.discId(candidate.entry.name)
        // PS2 games on CD are rare, so an image that does not tell its console counts as PS1 disc.
        return ofClassic(candidate, kind, console ?: consoleOf(id, if (ConsoleId.PS1 in consoles) ConsoleId.PS1 else ConsoleId.PS2), id.orEmpty(), problem)
    }

    /** The parameters of a PS3, PSP or UMD disc, null for all others. */
    private fun parametersOf(disc: DiscReader): BackupInfo? {
        if (disc.hasFile("PS3_GAME/PARAM.SFO") || disc.hasFile("PSP_GAME/PARAM.SFO")) return BackupInfo.ofDisc(disc, titleOf)
        return BackupInfo.ofUmd(disc)
    }

    /** A PS2 game that was made for the PS3. It is encrypted, so the file name is all there is. */
    private fun ofPs2Classic(candidate: BackupCandidate): LibraryEntry {
        val entry = ofName(candidate, FileKind.Unknown, ConsoleId.PS2)
        return listedTitle(ConsoleId.PS2, entry.id)?.let { LibraryEntry(candidate, entry.kind, entry.info, it) } ?: entry
    }

    /** A disc without readable parameters. */
    private fun ofName(candidate: BackupCandidate, kind: FileKind, console: ConsoleId): LibraryEntry = BackupNames.parse(candidate.entry.name).let { name ->
        LibraryEntry(candidate, kind, BackupInfo(console, id = name.id, region = BackupInfo.regionOf(name.id)), name.title)
    }

    private fun ofClassic(candidate: BackupCandidate, kind: FileKind, console: ConsoleId, id: String, note: String?): LibraryEntry {
        val listed = listedTitle(console, id)
        val title = listed ?: BackupNames.discTitle(candidate.entry.name, candidate.place?.folder?.name)
        return LibraryEntry(candidate, kind, BackupInfo(console, id = id, region = BackupInfo.regionOf(id)), title, note, isNamedByFile = listed == null)
    }

    private fun listedTitle(console: ConsoleId, id: String): String? = titleOf(console, id)?.let(GameTitles::tidy)

    private fun create(candidate: BackupCandidate, kind: FileKind, info: BackupInfo, note: String?): LibraryEntry {
        // The PSP writes ULES-01234 on its discs and ULES01234 everywhere else.
        val clean = if (info.console == ConsoleId.PSP) info.copy(id = info.id.replace("-", "")) else info
        return LibraryEntry(candidate, kind, clean, info.title.ifEmpty { nameOf(candidate) }, note?.ifEmpty { null })
    }

    private fun nameOf(candidate: BackupCandidate): String {
        val name = candidate.entry.name
        // Games on a Memory Stick are all called EBOOT.PBP. Their folder has the name.
        val shown = if (name.equals("EBOOT.PBP", ignoreCase = true)) candidate.place?.folder?.name ?: name else name
        return BackupNames.parse(shown).title
    }

    /** A PS3 disc knows its size. */
    private fun sizeNote(candidate: BackupCandidate, info: BackupInfo): String? {
        val size = candidate.files.sumOf { it.size }
        return if (info.missingBytes == 0L) null else t("The image is incomplete: {0} of {1}.", ByteSize.format(size), ByteSize.format(size + info.missingBytes))
    }

    private fun firmwareNote(info: BackupInfo): String? {
        if (info.console != ConsoleId.PS5) return null
        val (major, minor) = (info.firmware.split('.') + "0").map { it.toIntOrNull() ?: 0 }
        return if (major * 100 + minor > HIGHEST_FIRMWARE) t("Needs firmware {0}. It may not start on consoles with homebrew support (10.01 and older).", info.firmware) else null
    }

    /** The title lists tell the console of an ID. */
    private fun consoleOf(id: String?, usual: ConsoleId): ConsoleId {
        val other = if (usual == ConsoleId.PS1) ConsoleId.PS2 else ConsoleId.PS1
        return if (id != null && titleOf(usual, id) == null && titleOf(other, id) != null) other else usual
    }

    /** The file with the data: the first track of a sheet, else the file itself. */
    private fun imageOf(candidate: BackupCandidate): StorageFile = candidate.files.getOrNull(if (candidate.sheet == null) 0 else 1) ?: candidate.entry as StorageFile

    private companion object {
        const val READERS = 4
        const val MAX_DEPTH = 64
        const val SMALLEST_DISC = 300_000L

        /** Highest firmware of the PS5 for which homebrew support is known: 10.01. */
        const val HIGHEST_FIRMWARE = 1001

        /** "PPSA01234-patch0" is the folder of an update. */
        val patchFolder = Regex("-patch[0-9]", RegexOption.IGNORE_CASE)
        val dataCategories = setOf("GD", "SD", "MS")
        val iconFiles = listOf("PS3_GAME/ICON0.PNG", "PS3_GAME/PKGDIR/ICON0.PNG", "PSP_GAME/ICON0.PNG") + BackupInfo.umdFolders.map { "$it/ICON0.PNG" }
        val rawKinds = setOf(FileKind.RawImage, FileKind.PopsImage, FileKind.Cue)
        val classicKinds = rawKinds + setOf(FileKind.Ps1Iso, FileKind.Ps2Iso)
        val signedKinds = setOf(FileKind.Ps3Iso, FileKind.PspIso)

        /** The console of a file kind, null when the content has to tell it. */
        fun consoleOf(kind: FileKind): ConsoleId? = when (kind) {
            FileKind.Ps1Iso, FileKind.PopsImage -> ConsoleId.PS1
            FileKind.Ps2Iso -> ConsoleId.PS2
            FileKind.Ps3Folder, FileKind.Ps3Package, FileKind.Ps3Iso -> ConsoleId.PS3
            FileKind.PspFolder, FileKind.PspPackage, FileKind.PspIso, FileKind.Pbp -> ConsoleId.PSP
            FileKind.VitaFolder, FileKind.VitaPackage, FileKind.Archive -> ConsoleId.Vita
            FileKind.Ps4Folder, FileKind.Ps4Package -> ConsoleId.PS4
            FileKind.Ps5Folder, FileKind.Ps5Package, FileKind.Ps5DiscBackup, FileKind.OtherFolder -> ConsoleId.PS5
            else -> null
        }
    }
}
