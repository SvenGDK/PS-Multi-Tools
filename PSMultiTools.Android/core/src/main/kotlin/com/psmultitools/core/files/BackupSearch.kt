package com.psmultitools.core.files

import com.psmultitools.core.formats.FileKind
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.describe
import com.psmultitools.core.net.mapParallel
import com.psmultitools.core.packages.PackageMerger
import com.psmultitools.core.text.t
import java.util.concurrent.CancellationException
import java.util.concurrent.atomic.AtomicInteger

/** A file or folder that looks like a backup. Its details are not read yet. */
internal class BackupCandidate(
    /** The folder with the entry. Null when the chosen folder itself is a backup. */
    val place: KnownFolder?,
    val entry: StorageEntry,
    /** The part of the name that a new name replaces: "Game" of "Game.iso" and of the split package "Game_0.pkg". */
    val stem: String,
    /** All files of the backup: the parts of a split package, or a CUE sheet with its tracks. Empty for folders. */
    val files: List<StorageFile>,
    val kind: FileKind = FileKind.Unknown,
    val game: GameFolder? = null,
    val sheet: Sheet? = null,
    /** Why it cannot be read, or null. */
    val problem: String? = null,
    /** Names of other files with the same name, for example covers. */
    val companions: List<String> = emptyList(),
) {
    /** Its place below the folder that was searched. */
    val path: String get() = place?.pathOf(entry.name) ?: entry.name

    fun with(companions: List<String>) = BackupCandidate(place, entry, stem, files, kind, game, sheet, problem, companions)
}

/**
 * Finds everything below a folder that looks like a backup.
 * @param isLibrary A library shows more kinds of files than the ones that can be renamed.
 */
internal class BackupSearch(private val reader: BackupReader, private val options: FindOptions, private val isLibrary: Boolean = false) {
    private class Waiting(val folder: StorageFolder, val parent: KnownFolder?)

    private class Seen(val found: List<BackupCandidate> = emptyList(), val next: List<Waiting> = emptyList())

    /** Looks at all folders of one level at the same time, because the drive has to be asked for every folder on its own. */
    fun find(root: StorageFolder, operation: Operation): List<BackupCandidate> {
        val found = mutableListOf<BackupCandidate>()
        var level = listOf(Waiting(root, null))
        var depth = 0
        while (level.isNotEmpty() && depth < MAX_DEPTH) {
            val isGameOnly = depth > 0 && !options.subFolders
            val seen = level.mapParallel(operation, READERS) { waiting ->
                operation.throwIfCancelled()
                look(waiting, isGameOnly)
            }
            seen.forEach { found += it.found }
            level = seen.flatMap { it.next }
            depth++
        }
        return found
    }

    /** Lists a folder. A game is one entry, all other folders are searched for files and more folders. */
    private fun look(waiting: Waiting, isGameOnly: Boolean): Seen {
        val folder = waiting.folder
        val parent = waiting.parent
        val content: List<StorageEntry>
        val game: BackupCandidate?
        try {
            content = folder.list()
            game = gameOf(folder, parent, content)
        } catch (error: Exception) {
            // The chosen folder has to be readable. Others may belong to the system.
            if (parent == null || error is CancellationException) throw error
            return Seen()
        }
        // The files of an extracted backup are never renamed one by one.
        if (game != null) return if (options.folders) Seen(listOf(game)) else Seen()
        if (isGameOnly) return Seen()
        val visible = content.filter { !it.name.startsWith(HIDDEN) }
        val place = KnownFolder(folder, parent?.pathOf(folder.name).orEmpty(), visible)
        return Seen(filesOf(place), if (options.subFolders || options.folders) visible.filterIsInstance<StorageFolder>().map { Waiting(it, place) } else emptyList())
    }

    /** The folder as a backup, null when it is a normal folder. */
    private fun gameOf(folder: StorageFolder, parent: KnownFolder?, content: List<StorageEntry>): BackupCandidate? {
        fun candidate(kind: FileKind, game: GameFolder? = null, problem: String? = null) = BackupCandidate(parent, folder, folder.name, emptyList(), kind, game, problem = problem)
        GameFolder.of(content)?.let { return candidate(it.kind, it) }
        if (GameFolder.mayBeDiscCopy(content) && reader.kindOf(folder, null) == FileKind.Ps5DiscBackup) return candidate(FileKind.Ps5DiscBackup)
        if (!isLibrary) return null
        GameFolder.ofScript(content)?.let { return candidate(it.kind, it) }
        return if (GameFolder.isIncomplete(content)) candidate(FileKind.OtherFolder, problem = t("The file sce_sys/param.json is missing.")) else null
    }

    /** The backups among the files of a folder. */
    private fun filesOf(place: KnownFolder): List<BackupCandidate> {
        val files = place.near.files.sortedBy { it.name.uppercase() }
        val names = files.map { it.name }
        // Track files belong to their sheet, and only the first file of a split package or image is an entry.
        val taken = HashSet<String>()
        val found = mutableListOf<BackupCandidate>()
        if (options.discImages) {
            for (file in files.filter { FileNames.extension(it.name) == ".cue" }) {
                val candidate = readSheet(file, place)
                found += candidate
                taken += file.name.lowercase()
                candidate.sheet?.files.orEmpty().filter { it.isInFolder }.mapTo(taken) { it.name.lowercase() }
            }
        }
        for (file in files) {
            val isPackage = RenameFiles.isPackage(file.name)
            if (file.name.lowercase() in taken || !(if (isPackage) options.packages else options.discImages && isImage(file.name))) continue
            val parts = RenameFiles.partsOf(file.name, names).mapNotNull { place.find(it) as? StorageFile }.ifEmpty { if (isPackage) PackageMerger.pairOf(file, files) else emptyList() }
            parts.mapTo(taken) { it.name.lowercase() }
            // The details of a split PS5 package are in its last part.
            val main = parts.firstOrNull { it.name.endsWith("_sc.pkg", ignoreCase = true) } ?: parts.firstOrNull() ?: file
            val stem = (if (parts.isEmpty()) null else RenameFiles.stemOfPart(main.name)) ?: FileNames.stem(main.name)
            found += BackupCandidate(place, main, stem, parts.ifEmpty { listOf(file) })
        }
        return found.map { candidate ->
            val name = candidate.entry.name
            if (isLibrary || RenameFiles.isPackage(name)) candidate else candidate.with(RenameFiles.companionsOf(name, candidate.stem, names).filter { it.lowercase() !in taken })
        }
    }

    private fun isImage(name: String): Boolean {
        val extension = FileNames.extension(name)
        return extension in imageExtensions || name.endsWith(".iso.0", ignoreCase = true) || (isLibrary && (extension in libraryExtensions || name.endsWith(PS2_CLASSIC, ignoreCase = true)))
    }

    private fun readSheet(file: StorageFile, place: KnownFolder): BackupCandidate {
        val stem = FileNames.stem(file.name)
        return try {
            val content = reader.readSheet(file, place.near)
            // A sheet can name files of other folders.
            val entries = content.files.map { SheetEntry(it.file.name, it.track, isInFolder = place.find(it.file.name)?.location == it.file.location) }
            BackupCandidate(place, file, stem, listOf(file) + content.files.map { it.file }, FileKind.Cue, sheet = Sheet(entries, content.trackCount, content.hasData))
        } catch (error: CancellationException) {
            throw error
        } catch (error: Exception) {
            BackupCandidate(place, file, stem, listOf(file), FileKind.Cue, problem = describe(error))
        }
    }

    companion object {
        /** Name of a PS2 game that was made for the PS3. */
        const val PS2_CLASSIC = ".bin.enc"

        private const val READERS = 4

        /** Deeper folders do not occur. Links that lead back to a folder above would never end. */
        private const val MAX_DEPTH = 32

        /** Names of trash, previews and unfinished files begin with a point. */
        private const val HIDDEN = "."

        private val imageExtensions = setOf(".iso", ".cso", ".zso", ".dax", ".bin", ".img", ".cue")
        private val libraryExtensions = setOf(".mdf", ".vcd", ".pbp", ".vpk")

        /** Files with these extensions can be anything. */
        private val uncertainExtensions = setOf(".bin", ".img", ".mdf")
        private val rawKinds = setOf(FileKind.RawImage, FileKind.Ps1Iso, FileKind.Ps2Iso)
        private val packageKinds = setOf(
            FileKind.Ps3Package, FileKind.PspPackage, FileKind.VitaPackage, FileKind.Ps4Package, FileKind.Ps5Package, FileKind.Ps5DiscBackup, FileKind.Pbp, FileKind.Archive,
        )

        fun isPackage(kind: FileKind): Boolean = kind in packageKinds

        /** True for files that have nothing to do with backups, such as payloads with the extension .bin. */
        fun isOtherFile(entry: StorageEntry, kind: FileKind): Boolean = kind !in rawKinds && FileNames.extension(entry.name) in uncertainExtensions

        /** Reads the details of all candidates on several threads. The ones without a result are left out. */
        fun <T : Any> read(candidates: List<BackupCandidate>, operation: Operation, block: (BackupCandidate) -> T?): List<T> {
            val done = AtomicInteger()
            return candidates.mapParallel(operation, READERS) { candidate ->
                val result = block(candidate)
                operation.report(done.incrementAndGet().toLong(), candidates.size.toLong(), candidate.entry.name)
                result
            }.filterNotNull()
        }
    }
}
