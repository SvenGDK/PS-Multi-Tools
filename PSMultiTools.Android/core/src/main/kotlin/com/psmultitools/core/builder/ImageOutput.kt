package com.psmultitools.core.builder

import com.psmultitools.core.extract.Sha3
import com.psmultitools.core.io.RandomTarget
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.i64le
import com.psmultitools.core.packages.Crc32C
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import java.util.concurrent.Future
import java.util.concurrent.atomic.AtomicLongArray

/** SHA3-256 values one after the other. They are kept in parts, so a growing list does not have to be copied. */
internal class DigestList {
    private val parts = ArrayList<ByteArray>()

    var count = 0
        private set

    fun add(source: ByteArray, offset: Int = 0) {
        if (count % PER_PART == 0) parts += ByteArray(PER_PART * Sha3.SIZE)
        System.arraycopy(source, offset, parts.last(), count % PER_PART * Sha3.SIZE, Sha3.SIZE)
        count++
    }

    fun copyTo(index: Int, target: ByteArray, offset: Int) =
        System.arraycopy(parts[index / PER_PART], index % PER_PART * Sha3.SIZE, target, offset, Sha3.SIZE)

    operator fun get(index: Int) = ByteArray(Sha3.SIZE).also { copyTo(index, it, 0) }

    private companion object {
        const val PER_PART = 4096
    }
}

/**
 * Finds blocks with the same data by their hash. Only the calling thread adds blocks and gets their numbers, but the other threads can ask whether a block is
 * known. The answer needs half of the hash, which is enough to tell all blocks of a package apart.
 * @param blocks The largest number of blocks.
 */
internal class KnownBlocks(blocks: Int) {
    private val places = maxOf(16, Integer.highestOneBit(blocks) * 4)
    private val marks = AtomicLongArray(2 * places)
    private val numbers = IntArray(places)

    fun contains(digest: ByteArray): Boolean {
        val first = firstHalf(digest)
        val second = digest.i64le(8)
        var place = startOf(digest)
        while (true) {
            // Another block can take a free place at any time, so every place is read only once.
            val mark = marks.get(2 * place)
            if (mark == 0L) return false
            if (mark == first && marks.get(2 * place + 1) == second) return true
            place = place + 1 and places - 1
        }
    }

    /** The number of the block with this hash, or -1. */
    fun find(digest: ByteArray): Int {
        val place = placeOf(digest)
        return if (marks.get(2 * place) != 0L) numbers[place] else -1
    }

    fun add(digest: ByteArray, number: Int) {
        val place = placeOf(digest)
        numbers[place] = number
        // The first half shows the other threads that the place is taken, so it comes last.
        marks.set(2 * place + 1, digest.i64le(8))
        marks.set(2 * place, firstHalf(digest))
    }

    /** The place that has the hash or that is free for it. */
    private fun placeOf(digest: ByteArray): Int {
        val first = firstHalf(digest)
        val second = digest.i64le(8)
        var place = startOf(digest)
        while (true) {
            val mark = marks.get(2 * place)
            if (mark == 0L || mark == first && marks.get(2 * place + 1) == second) return place
            place = place + 1 and places - 1
        }
    }

    /** The place that is tried first. */
    private fun startOf(digest: ByteArray) = digest.i64le(16).toInt() and places - 1

    /** Zero means that a place is free. */
    private fun firstHalf(digest: ByteArray) = digest.i64le(0).let { if (it == 0L) 1L else it }
}

/**
 * Takes the bytes of the image and writes them to the package. The hash (SHA3-256) and the checksum (CRC-32C) of every 64 KB are calculated by other
 * threads at the same time.
 * @param start Place of the image in [target].
 */
internal class ImageOutput(private val target: RandomTarget, private val start: Long, private val workers: Workers) {
    private class Part(val data: ByteArray, val hashes: Future<Hashes>)

    private class Hashes(val digests: ByteArray, val checksums: IntArray)

    /** The hash of every 64 KB. They are complete after [finish]. */
    val digests = DigestList()

    /** The checksum of every 64 KB. They are complete after [finish]. */
    val checksums = IntList()

    /** End of the data. */
    var position = 0L
        private set

    private val free = ArrayDeque<ByteArray>()
    private val waiting = ArrayDeque<Part>()
    private var data = ByteArray(PART_SIZE)
    private var used = 0

    fun append(source: ByteArray, offset: Int = 0, count: Int = source.size) {
        var done = 0
        while (done < count) {
            val part = minOf(count - done, PART_SIZE - used)
            System.arraycopy(source, offset + done, data, used, part)
            used += part
            done += part
            position += part
            if (used == PART_SIZE) send()
        }
    }

    /** Fills the rest of the last 64 KB with zeros. */
    fun fillBlock() {
        val count = (-position and BLOCK_SIZE - 1L).toInt()
        if (count == 0) return
        data.fill(0, used, used + count)
        used += count
        position += count
        if (used == PART_SIZE) send()
    }

    /** Fills the last 64 KB, writes everything and waits for the hashes. */
    fun finish() {
        fillBlock()
        if (used > 0) send()
        while (waiting.isNotEmpty()) takeHashes()
    }

    private fun send() {
        val data = data
        val count = used
        val hashes = workers.start { hash(data, count) }
        target.write(start + position - count, data, 0, count)
        waiting += Part(data, hashes)
        if (waiting.size > workers.threads) takeHashes()
        this.data = free.removeLastOrNull() ?: ByteArray(PART_SIZE)
        used = 0
    }

    private fun takeHashes() {
        val part = waiting.removeFirst()
        val hashes = part.hashes.await()
        for (i in hashes.checksums.indices) {
            digests.add(hashes.digests, i * Sha3.SIZE)
            checksums.add(hashes.checksums[i])
        }
        free += part.data
    }

    private fun hash(data: ByteArray, count: Int): Hashes {
        val sha3 = Sha3()
        val digest = ByteArray(Sha3.SIZE)
        val result = Hashes(ByteArray(count / BLOCK_SIZE * Sha3.SIZE), IntArray(count / BLOCK_SIZE))
        for (i in result.checksums.indices) {
            sha3.hash(data, i * BLOCK_SIZE, BLOCK_SIZE, digest)
            digest.copyInto(result.digests, i * Sha3.SIZE)
            result.checksums[i] = Crc32C.of(data, i * BLOCK_SIZE, BLOCK_SIZE)
        }
        return result
    }

    companion object {
        private const val BLOCK_SIZE = FileSystem.BLOCK_SIZE
        private const val PART_SIZE = 16 * BLOCK_SIZE

        /** Stops when the packed inner image gets too large for the format. */
        fun checkSize(bytes: Long) {
            if (bytes <= OuterTables.MOST_BLOCKS * BLOCK_SIZE) return
            throw UserException(t(mark("LibProsperoPkg", "The files are too large for a package. The limit is {0} GiB."), OuterTables.MOST_BLOCKS * BLOCK_SIZE shr 30))
        }
    }
}

/** A growing list of numbers. */
internal class IntList {
    private var values = IntArray(256)

    var count = 0
        private set

    operator fun get(index: Int) = values[index]

    fun add(value: Int) {
        if (count == values.size) values = values.copyOf(2 * count)
        values[count++] = value
    }
}
