package com.psmultitools.core.discs

import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.at
import com.psmultitools.core.text.t

/**
 * The files next to a chosen one. A file from the system picker does not know its folder, so everything that belongs to it, for example the BIN files
 * of a CUE sheet or the parts of a split image, is looked for in a folder, in a list of files that were chosen together, or in both.
 * The folder is only listed once. That is slow on USB drives, so use the same object for all files of a folder.
 */
class Neighbours private constructor(val folder: StorageFolder?, private val chosen: List<StorageFile>, private val listing: Lazy<List<StorageEntry>>) {
    private val below = HashMap<String, List<StorageEntry>>()

    constructor(folder: StorageFolder? = null, files: List<StorageFile> = emptyList()) : this(folder, files, lazy { folder?.list().orEmpty() })

    /** True when nothing is known about the place of the file, so other files cannot be found. */
    val isUnknown: Boolean get() = folder == null && chosen.isEmpty()

    /** All files next to the chosen one, sorted by name. */
    val files: List<StorageFile> get() = (chosen + listing.value).filterIsInstance<StorageFile>().distinctBy { it.name.lowercase() }.sortedBy { it.name.lowercase() }

    /** A file by its name. The exact name counts first, then the same name in other upper and lower case letters. */
    fun find(name: String): StorageFile? = if (name.isEmpty()) null else pick(chosen, name) ?: pick(listing.value, name)

    /** A file at a path that starts in the folder, for example "cd/track 01.bin". Null for paths that lead out of the folder. */
    fun findAt(path: String): StorageFile? {
        val parts = path.split('/', '\\').filter { it.isNotEmpty() && it != "." }
        if (parts.isEmpty() || parts.any { it == ".." || ':' in it }) return null
        if (parts.size == 1) return find(parts[0])
        val parent = parts.dropLast(1).joinToString("/")
        val content = synchronized(below) { below.getOrPut(parent) { (folder?.at(parent) as? StorageFolder)?.list().orEmpty() } }
        return pick(content, parts.last())
    }

    /** The same files and one more. */
    internal fun with(file: StorageFile): Neighbours = Neighbours(folder, listOf(file) + chosen, listing)

    private fun pick(entries: List<StorageEntry>, name: String): StorageFile? =
        entries.firstOrNull { it is StorageFile && it.name == name } as StorageFile? ?: entries.firstOrNull { it is StorageFile && it.name.equals(name, ignoreCase = true) } as StorageFile?

    companion object {
        /** For files that stand alone. */
        val None = Neighbours()
    }
}

/**
 * True for two objects that stand for the same file. The system gives a chosen file and the same file in a chosen folder different addresses,
 * so name, size and time count, too.
 */
internal fun isSameFile(a: StorageFile, b: StorageFile): Boolean =
    a == b || (a.name.equals(b.name, ignoreCase = true) && a.size == b.size && a.modified == b.modified && a.modified > 0)

/** True when writing a file with this name into the folder would replace one of the given files. */
internal fun StorageFolder.wouldReplace(name: String, files: List<StorageFile>): Boolean {
    if (files.none { it.name.equals(name, ignoreCase = true) }) return false
    val existing = find(name) as? StorageFile ?: return false
    return files.any { isSameFile(it, existing) }
}

/** The message for a file from the system picker that needs other files. */
internal fun unseenText(name: String): String = t("The app cannot see the files next to {0}. Choose its folder, or choose all files that belong together.", name)
