package com.psmultitools.core.ps5

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.packages.PackageMerger
import com.psmultitools.core.text.t
import java.io.IOException

/**
 * The name of an official update package: "content ID-version_part.pkg", where the part is a number, "sc" for the last part of a set, or something else.
 * When an update has only two files, the first one is "content ID-version.pkg".
 * @property set Common part of the names of all pieces.
 * @property part "0", "1", "sc", or "" when the file is no piece.
 */
data class UpdatePackage(val fileName: String, val titleId: String, val set: String, val part: String) {
    /** The last part, which is the start of a merge. */
    val isSource: Boolean get() = part.equals(LAST_PART, ignoreCase = true)

    val isMerged: Boolean get() = fileName.endsWith(MERGED_END, ignoreCase = true)

    val mergedName: String get() = set + MERGED_END

    companion object {
        private const val MERGED_END = "-merged.pkg"
        private const val LAST_PART = "sc"
        private val name = Regex("[^-]+-([A-Z]{4}[0-9]{5})_.+\\.pkg", RegexOption.IGNORE_CASE)
        private val piece = Regex("(.+)_([0-9]{1,4}|sc)\\.pkg", RegexOption.IGNORE_CASE)

        /** Splits a file name. Null when it does not contain a title ID between "-" and "_". */
        fun parse(fileName: String): UpdatePackage? {
            val titleId = name.matchEntire(fileName)?.groupValues?.get(1) ?: return null
            if (fileName.endsWith(MERGED_END, ignoreCase = true)) return UpdatePackage(fileName, titleId, fileName.dropLast(MERGED_END.length), "")
            val (set, part) = piece.matchEntire(fileName)?.destructured ?: return UpdatePackage(fileName, titleId, fileName.dropLast(4), "")
            return UpdatePackage(fileName, titleId, set, part)
        }

        /** All update packages below a folder, sorted by name. Folders without access are left out. */
        fun find(folder: StorageFolder, operation: Operation): List<UpdateFile> {
            val found = ArrayList<UpdateFile>()
            fun search(folder: StorageFolder) {
                operation.throwIfCancelled()
                val entries = try {
                    folder.list()
                } catch (_: IOException) {
                    emptyList<StorageEntry>()
                }
                for (entry in entries) {
                    if (entry is StorageFolder) search(entry)
                    else if (entry is StorageFile) parse(entry.name)?.let { found += UpdateFile(it, entry, folder) }
                }
            }
            search(folder)
            return found.sortedWith(compareBy(String.CASE_INSENSITIVE_ORDER) { it.update.fileName })
        }
    }
}

/** An update package on this device and the folder it is in. */
class UpdateFile internal constructor(val update: UpdatePackage, val file: StorageFile, internal val folder: StorageFolder) {
    /** True for a piece of a set. A file without a number is one when it is only the start of a package. */
    val isPiece: Boolean = update.part.isNotEmpty() || !update.isMerged && PackageMerger.isFirstOfTwo(file)

    /**
     * All pieces of the set in their order, as the merger expects them. The last part, "_sc", gets the next number as its name.
     * On the drive nothing changes. Pieces can also be in a folder with the name of the set, where the desktop program collects them.
     */
    fun pieces(): List<StorageFile> {
        if (!isPiece) throw UserException(t("{0} is not part of a split update.", file.name))
        val set = update.set
        // After a try of the desktop program the last part has its number already.
        var isPrepared = folder.name.equals(set, ignoreCase = true)
        val target = if (isPrepared) folder else folder.find(set) as? StorageFolder

        class Piece(val file: StorageFile, val folder: StorageFolder)
        val pieces = HashMap<Int, Piece>()
        var last: Piece? = null
        var single: Piece? = null
        for (place in listOfNotNull(target, folder).distinct()) {
            for (entry in place.list()) {
                val found = (entry as? StorageFile)?.let { UpdatePackage.parse(it.name) } ?: continue
                if (found.isMerged || !found.set.equals(set, ignoreCase = true)) continue
                val piece = Piece(entry, place)
                if (found.part.isEmpty()) {
                    if (single == null && PackageMerger.isFirstOfTwo(entry)) single = piece
                    continue
                }
                if (found.isSource) {
                    last = piece
                    continue
                }
                val number = found.part.toInt()
                val other = pieces[number]
                if (other == null) pieces[number] = piece
                else if (other.file.size != entry.size) throw UserException(t("{0} exists twice with different sizes: in {1} and in {2}. Delete the wrong one.", entry.name, other.folder.location, place.location))
            }
        }
        if (pieces.isEmpty()) single?.let { pieces[0] = it }
        for (i in 0 until pieces.size) if (i !in pieces) throw UserException(t("{0}_{1}.pkg is missing. Download all pieces of the update first.", set, i))
        if (pieces.isEmpty()) throw UserException(t("{0}_0.pkg is missing. Download all pieces of the update first.", set))
        // The last part was downloaded again after an earlier try, where it got its number already.
        if (last != null && pieces.size > 1) {
            val highest = pieces.getValue(pieces.size - 1)
            if (highest.folder === target && highest.file.size == last.file.size) {
                last = null
                isPrepared = true
            }
        }
        if (last == null && !isPrepared) throw UserException(t("{0}_sc.pkg is missing. On the site it is the button SC.", set))
        val files = List(pieces.size) { pieces.getValue(it).file }
        return (if (last == null) files else files + last.file).mapIndexed { i, file -> NamedFile(file, "${set}_$i.pkg") }
    }

    /** A file under another name. */
    private class NamedFile(private val file: StorageFile, override val name: String) : StorageFile by file
}
