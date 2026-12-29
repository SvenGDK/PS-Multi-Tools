package com.psmultitools.core.discs

import com.psmultitools.core.io.JoinedSource
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.quietly
import com.psmultitools.core.io.readFully
import java.io.EOFException
import java.io.IOException

/** A piece of an image: where it starts and how long it is. A start of -1 stands for zeros that are not stored. */
data class DiscPart(val offset: Long, val length: Long)

/** One or several parts of another source as one. The files of a disc are read this way. */
class PartsSource(private val source: RandomSource, private val parts: List<DiscPart>, private val ownsSource: Boolean = false) : RandomSource {
    private val starts = LongArray(parts.size + 1)

    init {
        parts.forEachIndexed { i, part -> starts[i + 1] = starts[i] + part.length }
    }

    constructor(source: RandomSource, offset: Long, length: Long, ownsSource: Boolean = false) : this(source, listOf(DiscPart(offset, length)), ownsSource)

    override val size: Long get() = starts.last()

    override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
        if (position >= size) return -1
        var index = starts.binarySearch(position)
        if (index < 0) index = -index - 2
        // Empty parts have the same start as the next one.
        while (parts[index].length == 0L) index++
        val part = parts[index]
        val inside = position - starts[index]
        val wanted = minOf(count.toLong(), part.length - inside).toInt()
        if (part.offset < 0) {
            buffer.fill(0, offset, offset + wanted)
            return wanted
        }
        // The table of a damaged disc can name places behind the end of the image.
        val read = source.read(part.offset + inside, buffer, offset, wanted)
        if (read <= 0 && wanted > 0) throw EOFException()
        return read
    }

    override fun close() {
        if (ownsSource) source.close()
    }
}

/**
 * The user data of raw CD sectors as one source, for example the 2048 bytes inside of each sector of 2352 bytes.
 * @param start Position of the first sector.
 * @param sectorSize Size of a raw sector: 2352, 2448 or 2336.
 * @param dataOffset Position of the user data in the sector: 16 for mode 1, 24 for mode 2.
 * @param dataSize Number of bytes to take from each sector.
 */
class SectorSource(
    private val source: RandomSource,
    private val start: Long,
    private val sectors: Long,
    private val sectorSize: Int,
    private val dataOffset: Int,
    private val dataSize: Int = DiscImage.SECTOR_SIZE,
    private val ownsSource: Boolean = false,
) : RandomSource {
    private var raw = ByteArray(0)
    private var first = -1L
    private var loaded = 0

    init {
        require(dataOffset + dataSize <= sectorSize) { "The data does not fit into the sector." }
    }

    override val size: Long get() = maxOf(0, sectors) * dataSize

    @Synchronized
    override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
        if (position >= size) return -1
        val wanted = minOf(count.toLong(), size - position).toInt()
        var done = 0
        while (done < wanted) {
            val sector = (position + done) / dataSize
            val inside = ((position + done) % dataSize).toInt()
            if (first < 0 || sector < first || sector >= first + loaded) load(sector, (inside + wanted - done + dataSize - 1) / dataSize)
            val part = minOf(wanted - done, dataSize - inside)
            System.arraycopy(raw, ((sector - first) * sectorSize).toInt() + dataOffset + inside, buffer, offset + done, part)
            done += part
        }
        return done
    }

    override fun close() {
        if (ownsSource) source.close()
    }

    /** Reads at least some sectors ahead, and more of them for large requests. */
    private fun load(sector: Long, needed: Int) {
        val count = minOf(needed.coerceIn(READ_AHEAD, MOST_SECTORS).toLong(), sectors - sector).toInt()
        first = -1
        if (raw.size < count * sectorSize) raw = ByteArray(count * sectorSize)
        source.readFully(start + sector * sectorSize, raw, 0, count * sectorSize)
        first = sector
        loaded = count
    }

    private companion object {
        const val READ_AHEAD = 32
        const val MOST_SECTORS = 256
    }
}

/**
 * Keeps the last blocks of a source in memory. The tables of a disc are read in small pieces, and every access to a USB drive takes its time.
 * Large requests go to the source directly.
 */
class CachedSource(private val source: RandomSource, private val blockSize: Int = 1 shl 16, private val mostBlocks: Int = 8) : RandomSource {
    private val blocks = object : LinkedHashMap<Long, ByteArray>(16, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<Long, ByteArray>): Boolean = size > mostBlocks
    }

    override val size: Long get() = source.size

    override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
        if (count >= blockSize) return source.read(position, buffer, offset, count)
        if (position >= size) return -1
        val number = position / blockSize
        val inside = (position - number * blockSize).toInt()
        // A damaged place next to the wanted bytes does not matter, so they are read alone when the block cannot be loaded.
        val block = synchronized(blocks) { blocks[number] ?: load(number)?.also { blocks[number] = it } } ?: return source.read(position, buffer, offset, count)
        val part = minOf(count, block.size - inside)
        System.arraycopy(block, inside, buffer, offset, part)
        return part
    }

    /** Forgets everything, after the source was changed. */
    fun clear() = synchronized(blocks) { blocks.clear() }

    override fun close() = source.close()

    private fun load(number: Long): ByteArray? = try {
        val start = number * blockSize
        ByteArray(minOf(blockSize.toLong(), size - start).toInt()).also { source.readFully(start, it) }
    } catch (_: IOException) {
        null
    } catch (_: UserException) {
        null
    }
}

/** The files one after the other as one source. Closing it closes all of them. */
internal fun List<StorageFile>.openJoined(): RandomSource {
    val open = mutableListOf<RandomSource>()
    try {
        forEach { open += it.open() }
        return if (open.size == 1) open[0] else JoinedSource(open)
    } catch (error: Exception) {
        open.forEach { quietly { it.close() } }
        throw error
    }
}
