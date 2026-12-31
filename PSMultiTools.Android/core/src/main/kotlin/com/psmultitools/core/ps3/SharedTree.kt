package com.psmultitools.core.ps3

import com.psmultitools.core.discs.compareCapitals
import com.psmultitools.core.discs.openJoined
import com.psmultitools.core.discs.two
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.parseHex
import java.io.IOException

/**
 * A file or folder that the server shows.
 * @property folders The real folders behind a folder. Lists can join several.
 */
internal class SharedEntry(val name: String, val file: StorageFile?, val folders: List<StorageFolder>, val size: Long, val modified: Long) {
    val isFolder: Boolean get() = file == null
}

/** A file that a console reads. */
internal class OpenFile(val source: RandomSource, val modified: Long)

/**
 * The shared folders as the console sees them. Only names that a listing contains lead further, so a path can never leave the shared folders.
 * Listings are kept for a short time, because reading a folder is slow on a phone and webMAN MOD looks for several files next to each backup. For any number of threads.
 */
internal class SharedTree(private val share: NetServerShare) {
    private val lists = share.lists.filterValues { it.isNotEmpty() }
    private val root = SharedEntry("", null, listOfNotNull(share.folder), 0, share.folder?.modified ?: 0)
    private val listings = object : LinkedHashMap<String, Listing>(64, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, Listing>): Boolean = size > MOST_LISTINGS
    }

    private class Listing(val entries: List<SharedEntry>, private val created: Long, private val duration: Long) {
        private val names = HashMap<String, SharedEntry>(entries.size * 2)

        init {
            for (entry in entries) names.putIfAbsent(entry.name.lowercase(), entry)
        }

        private val age: Long get() = System.nanoTime() - created
        val isUsable: Boolean get() = age < KEEP_TIME

        /** A file that is not in the listing may be new. Looking again must not take more than a small part of the time. */
        val isWorthReading: Boolean get() = age > maxOf(LOOK_AGAIN, duration * 20)

        fun find(name: String): SharedEntry? = names[name.lowercase()]?.let { first -> if (first.name == name) first else entries.firstOrNull { it.name == name } ?: first }
    }

    /** The names of a path, null when it tries to leave the shared folders. */
    fun namesOf(path: String): List<String>? {
        val names = path.replace('\\', '/').split('/').filter { it.isNotEmpty() && it != "." }
        return names.takeIf { ".." !in it }
    }

    /** The entry at a path, null when there is none. */
    fun find(names: List<String>): SharedEntry? {
        var entry = root
        var key = ""
        for (name in names) {
            if (!entry.isFolder) return null
            entry = childOf(key, entry, name) ?: return null
            key += "/" + name.lowercase()
        }
        return entry
    }

    /** The current content of a folder, sorted by name. Null when it does not exist. */
    fun list(names: List<String>): List<SharedEntry>? {
        val entry = find(names)?.takeIf { it.isFolder } ?: return null
        return read(names.joinToString("") { "/" + it.lowercase() }, entry).entries
    }

    /**
     * Opens a file. The parts of a split file are joined, no matter whether its first part or the complete file is wanted. Every other part is a file of its own.
     * A disc image tells the console how large it is. For other files nobody would notice a missing part, so they are not opened without it.
     * Null when the file does not exist.
     */
    fun open(names: List<String>): OpenFile? {
        val last = names.lastOrNull() ?: return null
        val folder = names.dropLast(1)
        // "game.iso.0" stands for "game.iso", but "data.0" has nothing to do with "data".
        val first = find(names) ?: listOf("$last.0", "$last.66600").filter { SplitFiles.isPart(it) }.firstNotNullOfOrNull { find(folder + it) }
        val file = first?.file ?: return null
        val partNames = partNames(first.name).toList()
        val parts = partNames.asSequence().map { find(folder + it)?.file }.takeWhile { it != null }.filterNotNull().toList()
        val isImage = SplitFiles.joinedName(first.name).endsWith(".iso", ignoreCase = true)
        if (!isImage && partNames.drop(parts.size + 1).any { find(folder + it)?.file != null }) throw SplitFiles.missingPart(partNames[parts.size])
        return OpenFile(parts.ifEmpty { listOf(file) }.openJoined(), first.modified)
    }

    /** True for a folder in the root that comes from the lists of the user. */
    fun isList(name: String): Boolean = lists.keys.any { it.equals(name, ignoreCase = true) }

    /** Forgets all listings after a change. */
    fun forget() = synchronized(listings) { listings.clear() }

    private fun childOf(key: String, folder: SharedEntry, name: String): SharedEntry? {
        val listing = synchronized(listings) { listings[key] }?.takeIf { it.isUsable } ?: return read(key, folder).find(name)
        return listing.find(name) ?: if (listing.isWorthReading) read(key, folder).find(name) else null
    }

    private fun read(key: String, folder: SharedEntry): Listing {
        val start = System.nanoTime()
        val found = LinkedHashMap<String, SharedEntry>()
        var problem: Exception? = null
        for (source in folder.folders) {
            try {
                source.list().forEach { add(found, entryOf(it)) }
            } catch (error: Exception) {
                // One of several joined folders can be on a drive that is not connected any more.
                problem = error
            }
        }
        if (key.isEmpty()) for ((name, folders) in lists) add(found, SharedEntry(name, null, folders, 0, folders.maxOf { it.modified }))
        if (found.isEmpty() && problem != null) throw problem
        val listing = Listing(found.values.sortedWith { a, b -> compareCapitals(a.name, b.name) }, start, System.nanoTime() - start)
        synchronized(listings) { listings[key] = listing }
        return listing
    }

    private fun entryOf(entry: StorageEntry): SharedEntry = when (entry) {
        is StorageFolder -> SharedEntry(entry.name, null, listOf(entry), 0, entry.modified)
        is StorageFile -> {
            val size = try {
                entry.size
            } catch (_: Exception) {
                0
            }
            SharedEntry(entry.name, entry, emptyList(), size, entry.modified)
        }
    }

    /** Folders with the same name become one. Of files with the same name the console sees the first one. */
    private fun add(found: MutableMap<String, SharedEntry>, entry: SharedEntry) {
        // Without lists all entries come from one folder, which knows best which names are different.
        val key = if (lists.isEmpty()) entry.name else entry.name.lowercase()
        val known = found[key]
        if (known == null) {
            found[key] = entry
        } else if (known.isFolder && entry.isFolder) {
            found[key] = SharedEntry(known.name, null, known.folders + entry.folders, 0, maxOf(known.modified, entry.modified))
        }
    }

    companion object {
        private const val MOST_LISTINGS = 64
        private const val KEEP_TIME = 60_000_000_000L
        private const val LOOK_AGAIN = 3_000_000_000L

        /** The names of all possible parts of a split file in their order. Empty when the name does not belong to a first part. */
        fun partNames(first: String): Sequence<String> {
            val whole = SplitFiles.joinedName(first)
            // "game.iso.0", "game.iso.1" ... for images and "file.66600", "file.66601" ... for files of a game.
            val isImage = first.length <= whole.length + 3
            val names = (0 until SplitFiles.MAX_PARTS).asSequence().map { if (isImage) "$whole.$it" else "$whole.666${two(it)}" }
            // Later parts have another name, and so has "game.iso.00".
            return if (names.first() == first) names else emptySequence()
        }
    }
}

/** Finds the key of an encrypted disc image: a key file with the same name next to it or in the folder REDKEY, as ps3netsrv expects it. */
internal object SharedKeys {
    fun find(tree: SharedTree, image: List<String>): ByteArray? {
        val folder = image.dropLast(1)
        val name = FileNames.stem(SplitFiles.joinedName(image.last()))
        // "PS3ISO/Sport/Game.iso" has its key in "REDKEY/Sport" or in "REDKEY".
        val places = listOf(folder, listOf("REDKEY") + folder.drop(1), listOf("REDKEY"), folder + "REDKEY").distinct()
        return places.firstNotNullOfOrNull { place -> listOf(".dkey", ".key").firstNotNullOfOrNull { extension -> tree.find(place + (name + extension))?.file?.let { read(it) } } }
    }

    /** Null for a file without a key. */
    private fun read(file: StorageFile): ByteArray? = try {
        parseHex(DiscKeys.readFile(file))
    } catch (_: UserException) {
        null
    } catch (_: IOException) {
        null
    }
}
