package com.psmultitools.core.cards

import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.copyTo
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.putU16le
import com.psmultitools.core.io.readFully
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.u16le
import com.psmultitools.core.io.u32le
import com.psmultitools.core.io.u8
import com.psmultitools.core.io.zeroTerminated
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import java.io.OutputStream
import java.time.LocalDateTime
import java.time.YearMonth

/**
 * The file system of a PS2 memory card in an image file: PCSX2 (.ps2), Open PS2 Loader (VMC), PS3 (.vm2) and images saved from a real card.
 * Only the parts that are needed are read. The file is not changed before [commit].
 */
internal class CardImage private constructor(private val file: RandomSource, private val pages: CardPages) {
    private val firstData: Int
    private val clusterCount: Int
    private val indirect = IntArray(32)
    private var searchFrom = 0

    /** Number of files that start with a cluster, null until it is needed. */
    private var namesOf: HashMap<Long, Int>? = null

    init {
        val head = pages.read(0)
        if (head.u16le(40) != PAGE_SIZE || head.u16le(42) != PAGES_PER_CLUSTER) throw UserException(t("Memory cards with this page size are not supported."))
        val clusters = minOf(head.u32le(48), (pages.count / PAGES_PER_CLUSTER).toLong()).toInt()
        firstData = head.u32le(52).toInt()
        for (i in indirect.indices) indirect[i] = head.u32le(80 + 4 * i).toInt()
        if (firstData <= 0 || firstData >= clusters) throw UserException(t("The memory card image is damaged."))

        // The console uses only 1000 of every 1024 clusters, one more for the root folder. Blocks with errors are left out.
        val badBlocks = (0 until 32).mapTo(HashSet()) { head.u32le(208 + 4 * it) }
        val wanted = clusters / 1000 * 1000 + 1
        var end = firstData
        var found = 0
        while (found < wanted && end < clusters) {
            if ((end / CLUSTERS_PER_BLOCK).toLong() !in badBlocks) found++
            end++
        }
        clusterCount = minOf((end - firstData).toLong(), head.u32le(56)).toInt()
    }

    /** True when the file also stores the error correction data of the pages (528 instead of 512 bytes). */
    val hasEcc: Boolean get() = pages.hasEcc

    /** Size of the card without error correction data. */
    val size: Long get() = if (hasEcc) pages.count.toLong() * PAGE_SIZE else file.size

    /** Size of a page in the file. */
    val stride: Int get() = pages.stride

    val pageCount: Int get() = pages.count

    /** Free space in bytes. */
    val freeSpace: Long get() = freeClusters().toLong() * CLUSTER_SIZE

    /** Files and folders of a folder. "" is the root. */
    fun list(folder: String): List<CardEntry> {
        val parent = requireFolder(folder)
        val prefix = realPath(folder)
        return content(parent).map { CardEntry(CardPath.join(prefix, it.name), it.isFolder, if (it.isFolder) null else it.length.toLong(), it.modified) }.toList()
    }

    fun readFile(path: String, output: OutputStream, operation: Operation) {
        val entry = find(path)?.takeUnless { it.isFolder } ?: throw UserException(t("The file {0} is not on the memory card.", path))
        val needed = clustersOf(entry.length.toLong()).toInt()
        val clusters = chain(entry.cluster, needed + 1)
        if (clusters.size < needed) throw UserException(t("The file {0} on the memory card is damaged.", path))
        val buffer = ByteArray(minOf(MOST_CLUSTERS, maxOf(1, needed)) * PAGES_PER_CLUSTER * pages.stride)
        var left = entry.length
        var i = 0
        while (i < needed) {
            operation.throwIfCancelled()
            // Neighbours are read together.
            var count = 1
            while (count < MOST_CLUSTERS && i + count < needed && clusters[i + count] == clusters[i] + count) count++
            file.readFully(pageOf(clusters[i]).toLong() * pages.stride, buffer, 0, count * PAGES_PER_CLUSTER * pages.stride)
            for (page in 0 until count * PAGES_PER_CLUSTER) {
                val part = minOf(left, PAGE_SIZE)
                output.write(buffer, page * pages.stride, part)
                left -= part
            }
            i += count
        }
    }

    /** Has to be called before the first change. */
    fun begin(change: CardJournal.Change) {
        pages.change = change
    }

    /** Writes a file into a folder that exists. A file with the same name is replaced. */
    fun writeFile(path: String, content: RandomSource, time: LocalDateTime, operation: Operation) {
        val (folder, name) = CardPath.split(path)
        CardPath.checkName(name)
        val existing = find(path)
        if (existing != null && existing.isFolder) throw UserException(t("{0} is already a folder on the memory card.", name))
        val clusters = clustersOf(content.size)
        val freed = if (existing == null || isShared(existing)) 0 else chain(existing.cluster).size
        // The folder itself may need one more cluster for its list.
        if (clusters + 1 > freeClusters() + freed) {
            throw UserException(t("The memory card does not have enough space for {0}. Needed: {1}, free: {2}.", name, ByteSize.format(content.size), ByteSize.format(freeSpace)))
        }
        if (existing != null) remove(existing)
        val first = writeContent(content, clusters.toInt(), operation)
        addEntry(requireFolder(folder), name, NEW_FILE, content.size.toInt(), first, time)
        namesOf?.merge(first, 1, Int::plus)
    }

    /** Returns the first cluster of the content. */
    private fun writeContent(content: RandomSource, clusters: Int, operation: Operation): Long {
        val buffer = ByteArray(minOf(MOST_CLUSTERS, maxOf(1, clusters)) * CLUSTER_SIZE)
        val page = ByteArray(pages.stride)
        var first = LAST_CLUSTER
        var before = -1
        for (i in 0 until clusters) {
            val inside = i % MOST_CLUSTERS * CLUSTER_SIZE
            if (inside == 0) {
                operation.throwIfCancelled()
                val position = i.toLong() * CLUSTER_SIZE
                val count = minOf(buffer.size.toLong(), content.size - position).toInt()
                content.readFully(position, buffer, 0, count)
                buffer.fill(0, count, buffer.size)
            }
            val cluster = allocate()
            for (half in 0 until PAGES_PER_CLUSTER) {
                System.arraycopy(buffer, inside + half * PAGE_SIZE, page, 0, PAGE_SIZE)
                if (hasEcc) CardEcc.update(page, 0)
                pages.write(pageOf(cluster) + half, page)
            }
            if (before < 0) first = cluster.toLong() else setFat(before, cluster.toLong() or IN_USE)
            before = cluster
        }
        return first
    }

    fun createFolder(path: String, time: LocalDateTime) {
        val (folder, name) = CardPath.split(path)
        CardPath.checkName(name)
        if (find(path) != null) throw UserException(t("{0} is already on the memory card.", name))
        if (freeClusters() < 2) throw UserException(t("The memory card is full."))
        // The folder above is searched afterwards. On a damaged card it can be lost now, because its cluster was marked as free.
        val cluster = allocateEmpty()
        val parent = requireFolder(folder)
        val index = addEntry(parent, name, NEW_FOLDER, 2, cluster.toLong(), time)
        // "." points to the entry of the folder, ".." to the entry of the folder above.
        val above = entries(parent).first()
        writeEntry(pages.edit(pageOf(cluster)), ".", NEW_FOLDER, 0, parent.cluster.toInt(), index, time)
        writeEntry(pages.edit(pageOf(cluster) + 1), "..", NEW_FOLDER, 0, above.cluster.toInt(), above.parent, time)
    }

    /** Deletes a file, or a folder with everything inside. */
    fun delete(path: String) {
        if (CardPath.clean(path).isEmpty()) throw UserException(t("The root folder cannot be deleted."))
        remove(find(path) ?: throw UserException(t("{0} is not on the memory card.", path)))
    }

    /** Writes the changes into the file. */
    fun commit() = pages.commit()

    /** Size of an image of this card. */
    fun imageSize(withEcc: Boolean): Long = if (withEcc == hasEcc) usedSize else pages.count.toLong() * CardPages.strideOf(withEcc)

    /** Size of this image without data behind its last page. */
    private val usedSize: Long get() = if (hasEcc) pages.count.toLong() * pages.stride else file.size

    /** Writes the complete card with or without error correction data. */
    fun writeImage(output: OutputStream, withEcc: Boolean, operation: Operation) {
        if (withEcc == hasEcc) return file.copyTo(output, operation, 0, usedSize)
        val source = ByteArray(MOST_CLUSTERS * PAGES_PER_CLUSTER * pages.stride)
        val page = ByteArray(PAGE_SIZE + CardEcc.SIZE)
        var number = 0
        while (number < pages.count) {
            operation.report(number.toLong() * pages.stride, pages.count.toLong() * pages.stride)
            val count = minOf(MOST_CLUSTERS * PAGES_PER_CLUSTER, pages.count - number)
            file.readFully(number.toLong() * pages.stride, source, 0, count * pages.stride)
            for (i in 0 until count) {
                System.arraycopy(source, i * pages.stride, page, 0, PAGE_SIZE)
                if (withEcc) CardEcc.updateUnlessErased(page, 0)
                output.write(page, 0, CardPages.strideOf(withEcc))
            }
            number += count
        }
    }

    // --- Entries ---

    /** @property page Number of the page that holds the entry. */
    private class Entry(val name: String, val mode: Int, val length: Int, val cluster: Long, val parent: Int, val modified: LocalDateTime?, val page: Int) {
        val isUsed: Boolean get() = mode and EXISTS != 0
        val isFolder: Boolean get() = mode and FOLDER != 0
    }

    /** The root folder. Its own entry "." holds the number of its entries. */
    private val root: Entry get() = readEntry(pageOf(0), 0)

    private fun find(path: String): Entry? {
        var current = root
        for (part in CardPath.parts(path)) {
            if (!current.isFolder) return null
            current = content(current).firstOrNull { it.name.equals(part, ignoreCase = true) } ?: return null
        }
        return current
    }

    /** The path with the upper and lower case letters that are on the card. */
    private fun realPath(path: String): String = CardPath.parts(path).fold("") { real, part -> CardPath.join(real, find(CardPath.join(real, part))?.name ?: part) }

    private fun requireFolder(path: String): Entry = find(path)?.takeIf { it.isFolder } ?: throw UserException(t("The folder {0} is not on the memory card.", path))

    /** The entries of a folder. The allocation table is only read as far as the caller goes through the list. */
    private fun entries(folder: Entry): Sequence<Entry> = sequence {
        var cluster = folder.cluster
        var index = 0
        while (cluster < clusterCount && index < clusterCount * PAGES_PER_CLUSTER) {
            for (half in 0 until PAGES_PER_CLUSTER) {
                if (index++ >= folder.length) return@sequence
                yield(readEntry(pageOf(cluster.toInt()) + half))
            }
            cluster = next(cluster.toInt())
        }
    }

    /** The files and folders in a folder. The first two entries are the folder itself and the one above. */
    private fun content(folder: Entry): Sequence<Entry> = entries(folder).drop(2).filter { it.isUsed }

    private fun pageOf(cluster: Int): Int = (firstData + cluster) * PAGES_PER_CLUSTER

    private fun readEntry(page: Int, cluster: Long? = null): Entry {
        val data = pages.read(page)
        val length = minOf(data.u32le(4), Int.MAX_VALUE.toLong()).toInt()
        return Entry(data.zeroTerminated(64, NAME_SIZE, Charsets.ISO_8859_1), data.u16le(0), length, cluster ?: data.u32le(16), data.u32le(20).toInt(), readTime(data, 24), page)
    }

    /**
     * Uses a free entry of the folder or makes the folder longer.
     * @return Number of the entry in the folder.
     */
    private fun addEntry(folder: Entry, name: String, mode: Int, length: Int, cluster: Long, time: LocalDateTime): Int {
        val entries = entries(folder).toList()
        if (entries.size < 2) throw UserException(t("The memory card image is damaged."))
        // The length of a folder is in its entry in the folder above. The root keeps it in its own first entry.
        val free = entries.drop(2).firstOrNull { !it.isUsed }
        val index = if (free != null) entries.indexOf(free) else entries.size
        val page = free?.page ?: lengthen(folder, index)
        writeEntry(pages.clear(page), name, mode, length, cluster.toInt(), 0, time)
        writeTime(pages.edit(folder.page), 24, time)
        return index
    }

    /** Makes room for one more entry and returns its page. */
    private fun lengthen(folder: Entry, index: Int): Int {
        val clusters = chain(folder.cluster)
        val cluster = if (index / PAGES_PER_CLUSTER < clusters.size) clusters[index / PAGES_PER_CLUSTER]
        else allocateEmpty().also { setFat(clusters.last(), it.toLong() or IN_USE) }
        pages.edit(folder.page).putI32le(4, index + 1)
        return pageOf(cluster) + index % PAGES_PER_CLUSTER
    }

    /** @param visited Folders of this call. In a damaged card they can lead back to each other. */
    private fun remove(entry: Entry, visited: HashSet<Long> = HashSet()) {
        if (entry.isFolder && visited.size < MAX_DEPTH && visited.add(entry.cluster)) {
            for (child in content(entry).toList()) remove(child, visited)
            visited.remove(entry.cluster)
        }
        val isShared = isShared(entry)
        if (!entry.isFolder) namesOf?.merge(entry.cluster, -1, Int::plus)
        pages.edit(entry.page).putU16le(0, entry.mode and EXISTS.inv())
        if (!isShared) for (cluster in chain(entry.cluster)) setFat(cluster, getFat(cluster) and IN_USE.inv())
        searchFrom = 0
    }

    /** Free MC Boot stores one program under several names. The data has to stay until the last name is deleted. */
    private fun isShared(entry: Entry): Boolean {
        if (entry.isFolder || entry.length == 0) return false
        val counts = namesOf ?: HashMap<Long, Int>().also { counts ->
            allFiles().forEach { counts.merge(it.cluster, 1, Int::plus) }
            namesOf = counts
        }
        return (counts[entry.cluster] ?: 0) > 1
    }

    /** All files of the card. Each folder is visited once, because folders of a damaged card can lead back to each other. */
    private fun allFiles(): Sequence<Entry> = sequence {
        val visited = hashSetOf(0L)
        val folders = arrayListOf(root)
        while (folders.isNotEmpty()) {
            for (entry in content(folders.removeAt(folders.size - 1))) {
                if (!entry.isFolder) yield(entry) else if (visited.add(entry.cluster)) folders += entry
            }
        }
    }

    // --- Clusters ---

    private fun clustersOf(size: Long): Long = (size + CLUSTER_SIZE - 1) / CLUSTER_SIZE

    /** The clusters of a file or folder, or only the first ones. A chain with an error ends early. */
    private fun chain(first: Long, most: Int = Int.MAX_VALUE): IntArray {
        var clusters = IntArray(16)
        var count = 0
        var current = first
        while (current < clusterCount && count < clusterCount) {
            if (count == clusters.size) clusters = clusters.copyOf(count * 2)
            clusters[count++] = current.toInt()
            if (count == most) break
            current = next(current.toInt())
        }
        return clusters.copyOf(count)
    }

    /** The cluster that follows in a file or folder. Its end and an error in the table lead to a number that no cluster has. */
    private fun next(cluster: Int): Long {
        val value = getFat(cluster)
        return if (value == LAST_CLUSTER || value and IN_USE == 0L) LAST_CLUSTER else value and IN_USE.inv()
    }

    /** Position of the value of a cluster in the allocation table. */
    private fun fatPlace(cluster: Int): Int {
        val table = cluster / NUMBERS_PER_CLUSTER
        val place = indirect[table / NUMBERS_PER_CLUSTER].toLong() * CLUSTER_SIZE + 4 * (table % NUMBERS_PER_CLUSTER)
        val end = pages.count.toLong() * PAGE_SIZE
        val fat = if (place in 0..end - 4) pages.read((place / PAGE_SIZE).toInt()).u32le((place % PAGE_SIZE).toInt()) else Long.MAX_VALUE
        if (fat >= end / CLUSTER_SIZE) throw UserException(t("The allocation table of the memory card is damaged."))
        return (fat * CLUSTER_SIZE).toInt() + 4 * (cluster % NUMBERS_PER_CLUSTER)
    }

    private fun getFat(cluster: Int): Long = fatPlace(cluster).let { pages.read(it / PAGE_SIZE).u32le(it % PAGE_SIZE) }

    private fun setFat(cluster: Int, value: Long) = fatPlace(cluster).let { pages.edit(it / PAGE_SIZE).putI32le(it % PAGE_SIZE, value.toInt()) }

    private fun freeClusters(): Int {
        var free = 0
        for (start in 0 until clusterCount step NUMBERS_PER_PAGE) {
            // The values of neighbours are in the same page.
            val table = pages.read(fatPlace(start) / PAGE_SIZE)
            for (i in 0 until minOf(NUMBERS_PER_PAGE, clusterCount - start)) if (table[i * 4 + 3] >= 0) free++
        }
        return free
    }

    private fun allocate(): Int {
        for (i in searchFrom until clusterCount) {
            if (getFat(i) and IN_USE != 0L) continue
            setFat(i, LAST_CLUSTER)
            searchFrom = i + 1
            return i
        }
        throw UserException(t("The memory card is full."))
    }

    /** A cluster for the list of a folder. */
    private fun allocateEmpty(): Int = allocate().also { cluster -> for (half in 0 until PAGES_PER_CLUSTER) pages.clear(pageOf(cluster) + half) }

    companion object {
        const val PAGE_SIZE = 512
        const val PAGES_PER_BLOCK = 16
        const val PAGES_PER_CLUSTER = 2
        const val CLUSTER_SIZE = PAGE_SIZE * PAGES_PER_CLUSTER
        const val CLUSTERS_PER_BLOCK = PAGES_PER_BLOCK / PAGES_PER_CLUSTER
        const val NUMBERS_PER_PAGE = PAGE_SIZE / 4
        const val ERASED: Byte = -1
        const val MAGIC = "Sony PS2 Memory Card Format "
        const val LAST_CLUSTER = 0xFFFFFFFF
        const val FREE_CLUSTER = 0x7FFFFFFFL
        private const val IN_USE = 0x80000000
        private const val NUMBERS_PER_CLUSTER = CLUSTER_SIZE / 4
        private const val NAME_SIZE = 32
        private const val MAX_DEPTH = 32
        private const val PS1_SIZE = 128L shl 10

        /** Clusters that are read or written together. */
        private const val MOST_CLUSTERS = 256

        // Attributes of an entry.
        private const val EXISTS = 0x8000
        private const val FOLDER = 0x0020
        const val NEW_FOLDER = 0x8427
        private const val NEW_FILE = 0x8497
        const val ROOT_PARENT = 0xA426

        fun open(source: RandomSource, name: String): CardImage {
            val head = source.readUpTo(0, PAGE_SIZE)
            if (source.size >= PS1_SIZE && head.hasAt(0, "MC")) throw UserException(t("{0} is an image of a PS1 memory card. Only PS2 cards can be opened.", name))
            if (source.size !in (1L shl 20)..(512L shl 20)) throw UserException(t("{0} is not an image of a PS2 memory card.", name))
            if (!head.hasAt(0, MAGIC)) throw UserException(t("{0} is not an image of a PS2 memory card, or the card is not formatted.", name))
            // The card itself tells its size. The rest of a larger file is the error correction data.
            val wanted = head.u32le(48) * PAGES_PER_CLUSTER
            val hasEcc = source.size >= wanted * (PAGE_SIZE + CardEcc.SIZE)
            val count = if (hasEcc) wanted else source.size / PAGE_SIZE
            try {
                if (count == 0L) throw UserException(t("The memory card image is damaged."))
                return CardImage(source, CardPages(source, hasEcc, count.toInt()))
            } catch (error: UserException) {
                throw UserException(Texts.titled(name, error.message.orEmpty()), error)
            }
        }

        /** Fills a page with an entry. */
        fun writeEntry(page: ByteArray, name: String, mode: Int, length: Int, cluster: Int, parent: Int, time: LocalDateTime) {
            page.fill(0, 0, PAGE_SIZE)
            page.putU16le(0, mode)
            page.putI32le(4, length)
            writeTime(page, 8, time)
            page.putI32le(16, cluster)
            page.putI32le(20, parent)
            writeTime(page, 24, time)
            name.toByteArray(Charsets.ISO_8859_1).copyInto(page, 64)
        }

        /** Unused byte, second, minute, hour, day, month, year (two bytes). */
        private fun readTime(data: ByteArray, offset: Int): LocalDateTime? {
            val year = data.u16le(offset + 6)
            val month = data.u8(offset + 5)
            val day = data.u8(offset + 4)
            val hour = data.u8(offset + 3)
            val minute = data.u8(offset + 2)
            val second = data.u8(offset + 1)
            if (year !in 1971..2199 || month !in 1..12 || day !in 1..YearMonth.of(year, month).lengthOfMonth() || hour > 23 || minute > 59 || second > 59) return null
            return LocalDateTime.of(year, month, day, hour, minute, second)
        }

        private fun writeTime(data: ByteArray, offset: Int, time: LocalDateTime) {
            data[offset] = 0
            data[offset + 1] = time.second.toByte()
            data[offset + 2] = time.minute.toByte()
            data[offset + 3] = time.hour.toByte()
            data[offset + 4] = time.dayOfMonth.toByte()
            data[offset + 5] = time.monthValue.toByte()
            data.putU16le(offset + 6, time.year)
        }
    }
}
