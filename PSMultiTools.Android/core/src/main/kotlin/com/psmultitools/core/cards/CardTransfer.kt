package com.psmultitools.core.cards

import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.FolderWriter
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.text.t

/** Copies files and complete folders between the device and a memory card. */
object CardTransfer {
    private const val MAX_DEPTH = 16
    private const val CLUSTER = CardImage.CLUSTER_SIZE.toLong()
    private const val ENTRY = CardImage.PAGE_SIZE.toLong()

    /**
     * Copies entries of the card into a folder. Folders are copied with everything inside.
     * @return Number of files.
     */
    fun extract(card: MemoryCard, entries: List<CardEntry>, target: StorageFolder, operation: Operation): Int {
        operation.begin(t("Reading the folders"))
        val folders = ArrayList<String>()
        val files = ArrayList<Pair<CardEntry, String>>()
        // Each entry needs a page of the card. More of them can only come from damaged folders that lead back to each other.
        val most = card.info(operation).size / ENTRY

        fun collect(list: List<CardEntry>, folder: String, depth: Int) {
            for (entry in list) {
                operation.throwIfCancelled()
                if (folders.size + files.size >= most) throw UserException(t("The memory card image is damaged."))
                val path = CardPath.join(folder, FileNames.clean(entry.name))
                if (!entry.isFolder) {
                    files += entry to path
                } else if (depth < MAX_DEPTH) {
                    folders += path
                    collect(card.list(entry.path, operation), path, depth + 1)
                }
            }
        }

        collect(entries, "", 0)
        val writer = FolderWriter(target)
        for (path in folders) writer.folder(path)
        files.forEachIndexed { i, (entry, path) ->
            operation.report(i.toLong(), files.size.toLong(), t("Extracting {0}", entry.name))
            card.extract(entry, writer.folder(path.substringBeforeLast('/', "")), path.substringAfterLast('/'), operation)
        }
        operation.report(1, 1)
        return files.size
    }

    /**
     * Copies files and folders of the device into a folder of the card. Files with the same name are replaced.
     * @return Number of files.
     */
    fun add(card: MemoryCard, sources: List<StorageEntry>, folder: String, operation: Operation): Int {
        val folders = ArrayList<String>()
        val groups = ArrayList<Pair<String, List<StorageFile>>>()

        fun collect(entries: List<StorageEntry>, target: String, depth: Int) {
            if (depth > MAX_DEPTH) return
            for (entry in entries) CardPath.checkName(entry.name)
            for (entry in entries.filterIsInstance<StorageFolder>()) {
                val inside = CardPath.join(target, entry.name)
                folders += inside
                collect(contentOf(entry), inside, depth + 1)
            }
            val files = entries.filterIsInstance<StorageFile>()
            if (files.isNotEmpty()) groups += target to files
        }

        operation.throwIfCancelled()
        collect(sources, CardPath.clean(folder), 0)
        // Names on a card are the same in upper and lower case.
        val known = HashMap<String, HashSet<String>>()
        for (path in folders) {
            val (parent, name) = CardPath.split(path)
            val names = known.getOrPut(parent.uppercase()) { card.list(parent, operation).filter { it.isFolder }.mapTo(HashSet()) { it.name.uppercase() } }
            if (!names.add(name.uppercase())) continue
            card.createFolder(path, operation)
            known[path.uppercase()] = HashSet()
        }
        val total = groups.sumOf { it.second.size }
        var done = 0
        for ((target, files) in groups) {
            card.add(files, target, operation.part(done.toDouble() / total, (done + files.size).toDouble() / total))
            done += files.size
        }
        operation.report(1, 1)
        return total
    }

    private fun contentOf(folder: StorageFolder): List<StorageEntry> = folder.list().sortedBy { it.name.uppercase() }

    /** Space that files and folders need on a card: complete clusters, plus one entry each in the list of the folder. */
    fun spaceFor(sources: List<StorageEntry>): Long = sources.sumOf { source ->
        when (source) {
            is StorageFolder -> CLUSTER + ENTRY + spaceFor(source.list())
            is StorageFile -> (source.size + CLUSTER - 1) / CLUSTER * CLUSTER + ENTRY
        }
    }
}
