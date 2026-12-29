package com.psmultitools.core.files

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.formats.FileKind
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.describe
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import java.util.concurrent.CancellationException

/** What a search looks for. */
data class FindOptions(val folders: Boolean = true, val packages: Boolean = true, val discImages: Boolean = true, val subFolders: Boolean = true) {
    /** False when nothing would be found. */
    val isAnyChosen: Boolean get() = folders || packages || discImages
}

/** A backup or package that was found, with the files that belong to it. */
class FoundBackup internal constructor(
    private val candidate: BackupCandidate,
    val kind: FileKind,
    /** Null when the details cannot be read. */
    val info: BackupInfo?,
    /** Why the details cannot be read or the entry has to keep its name, or null. */
    val problem: String?,
) {
    /** The folder of a game, a file, the CUE sheet of a disc, or the part of a split package that has the details. */
    val entry: StorageEntry get() = candidate.entry

    /** All files of the backup: the parts of a split package, or a CUE sheet with its tracks. Empty for folders. */
    val files: List<StorageFile> get() = candidate.files

    val name: String get() = entry.name

    val isFolder: Boolean get() = entry is StorageFolder

    /** Its place below the folder that was searched, for example "PS1/Game.cue". */
    val path: String get() = candidate.path

    /** Size of all files, 0 for folders. */
    val size: Long get() = files.sumOf { it.size }

    internal val place: KnownFolder? get() = candidate.place

    internal val stem: String get() = candidate.stem

    internal val sheet: Sheet? get() = candidate.sheet

    internal val companions: List<String> get() = candidate.companions

    override fun toString(): String = path
}

/**
 * Finds backups and packages below a folder and reads their details.
 * @param titleOf Finds the title of a PS1 or PS2 game by its ID. The discs do not have it.
 */
class BackupFinder internal constructor(private val titleOf: (ConsoleId, String) -> String?, private val reader: BackupReader) {
    constructor(titleOf: (ConsoleId, String) -> String? = GameTitles::find) : this(titleOf, BackupFormats)

    /** All backups of a folder, sorted by their place. Folders without access are left out. */
    fun find(folder: StorageFolder, options: FindOptions, operation: Operation): List<FoundBackup> {
        operation.begin(t("Searching"))
        val found = BackupSearch.read(BackupSearch(reader, options).find(folder, operation), operation) { readDetails(it) }
        val order = Texts.collator()
        return found.sortedWith { a, b -> order.compare(a.path, b.path) }
    }

    /** Null for files that have nothing to do with backups. */
    private fun readDetails(candidate: BackupCandidate): FoundBackup? {
        val entry = candidate.entry
        val kind = if (candidate.kind == FileKind.Unknown) reader.kindOf(entry, candidate.place?.near) else candidate.kind
        if (BackupSearch.isOtherFile(entry, kind)) return null
        val problem = candidate.problem ?: when {
            candidate.game?.isInstalled == true -> t("This is an installed game. The PS3 finds it by the name of its folder.")
            kind == FileKind.OtherIso -> t("This is not a disc for a PlayStation console.")
            kind == FileKind.Unknown -> t("The file is damaged or is not a package.")
            else -> null
        }
        if (problem != null) return FoundBackup(candidate, kind, null, problem)
        return try {
            FoundBackup(candidate, kind, read(candidate, kind), null)
        } catch (error: CancellationException) {
            throw error
        } catch (error: Exception) {
            // One damaged file must not stop the others.
            FoundBackup(candidate, kind, null, describe(error))
        }
    }

    private fun read(candidate: BackupCandidate, kind: FileKind): BackupInfo = when {
        candidate.game != null -> candidate.game.read()
        BackupSearch.isPackage(kind) -> reader.readPackage(candidate.entry, kind, candidate.place?.near)
        else -> reader.openDisc(candidate.entry as StorageFile, candidate.place?.near).use { BackupInfo.ofDisc(it, titleOf) }
    }
}
