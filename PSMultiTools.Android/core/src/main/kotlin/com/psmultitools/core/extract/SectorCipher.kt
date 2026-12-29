package com.psmultitools.core.extract

import com.psmultitools.core.io.AesEcb
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.i64le
import com.psmultitools.core.io.putI64le
import java.io.EOFException
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Decrypts many sectors at once (AES-XTS-128). The cipher of the system has a cost for every call, so the values of all sectors go through it
 * together. One object belongs to one thread at a time.
 */
internal class SectorCipher(dataKey: ByteArray, tweakKey: ByteArray) {
    private val blocks = AesEcb(dataKey, decrypt = true)
    private val starts = AesEcb(tweakKey, decrypt = false)
    private val startValues = ByteArray(RUN / SMALLEST_SECTOR * 16)
    private val values = LongArray(RUN / 8)
    private val mask = ByteArray(RUN)

    /** Decrypts whole sectors. The bytes in [input] are changed on the way, and [output] has to be another array. */
    fun decrypt(firstSector: Long, sectorSize: Int, input: ByteArray, inputOffset: Int, count: Int, output: ByteArray, outputOffset: Int) {
        var done = 0
        while (done < count) {
            val part = minOf(count - done, RUN)
            fillMask(firstSector + done / sectorSize, sectorSize, part)
            xor(input, inputOffset + done, part)
            blocks.process(input, inputOffset + done, part, output, outputOffset + done)
            xor(output, outputOffset + done, part)
            done += part
        }
    }

    private fun fillMask(firstSector: Long, sectorSize: Int, count: Int) {
        val sectors = count / sectorSize
        startValues.fill(0)
        for (i in 0 until sectors) startValues.putI64le(i * 16, firstSector + i)
        starts.process(startValues, 0, sectors * 16, startValues, 0)
        val perSector = sectorSize / 8
        for (sector in 0 until sectors) {
            var low = startValues.i64le(sector * 16)
            var high = startValues.i64le(sector * 16 + 8)
            var at = sector * perSector
            val end = at + perSector
            while (at < end) {
                values[at] = low
                values[at + 1] = high
                val carry = (high shr 63) and 0x87
                high = (high shl 1) or (low ushr 63)
                low = (low shl 1) xor carry
                at += 2
            }
        }
        ByteBuffer.wrap(mask).order(ByteOrder.LITTLE_ENDIAN).asLongBuffer().put(values, 0, count / 8)
    }

    private fun xor(data: ByteArray, offset: Int, count: Int) {
        val mask = mask
        for (i in 0 until count) data[offset + i] = (data[offset + i].toInt() xor mask[i].toInt()).toByte()
    }

    companion object {
        /** Sectors have 4 KB or 64 KB, so a run always has whole ones. */
        const val RUN = 1 shl 16
        const val SMALLEST_SECTOR = 0x1000
    }
}

/**
 * An image whose sectors of 4 KB are encrypted one by one. The sectors in front of [firstEncrypted], the superblock, are readable.
 * Several threads can read at the same time.
 */
internal class EncryptedImage(private val source: RandomSource, dataKey: ByteArray, tweakKey: ByteArray, private val firstEncrypted: Long) : RandomSource {
    private class Work(dataKey: ByteArray, tweakKey: ByteArray) {
        val cipher = SectorCipher(dataKey, tweakKey)
        val input = ByteArray(AT_ONCE)
        val output = ByteArray(AT_ONCE)
    }

    private val works = Pool { Work(dataKey, tweakKey) }

    override val size: Long get() = source.size

    override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
        if (position < 0) throw EOFException()
        if (position >= size) return -1
        val wanted = minOf(count.toLong(), size - position).toInt()
        works.use { work ->
            var done = 0
            while (done < wanted) {
                val sector = (position + done) / SECTOR_SIZE
                val inside = ((position + done) % SECTOR_SIZE).toInt()
                val bytes = minOf((inside + wanted - done + SECTOR_SIZE - 1) / SECTOR_SIZE * SECTOR_SIZE, AT_ONCE)
                val part = minOf(bytes - inside, wanted - done)
                source.readPadded(sector * SECTOR_SIZE, work.input, 0, bytes)
                if (part == bytes) {
                    decrypt(work, sector, bytes, buffer, offset + done)
                } else {
                    decrypt(work, sector, bytes, work.output, 0)
                    System.arraycopy(work.output, inside, buffer, offset + done, part)
                }
                done += part
            }
        }
        return wanted
    }

    private fun decrypt(work: Work, sector: Long, bytes: Int, output: ByteArray, offset: Int) {
        val readable = ((firstEncrypted - sector).coerceAtLeast(0) * SECTOR_SIZE).coerceAtMost(bytes.toLong()).toInt()
        if (readable > 0) System.arraycopy(work.input, 0, output, offset, readable)
        work.cipher.decrypt(sector + readable / SECTOR_SIZE, SECTOR_SIZE, work.input, readable, bytes - readable, output, offset + readable)
    }

    companion object {
        const val SECTOR_SIZE = 0x1000
        private const val AT_ONCE = 1 shl 19
    }
}
