package com.psmultitools.core.ps3

import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.i32be
import com.psmultitools.core.io.putI32be
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.readFully
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.slice
import com.psmultitools.core.io.u32be
import javax.crypto.Cipher
import javax.crypto.spec.IvParameterSpec
import javax.crypto.spec.SecretKeySpec

/**
 * Where the files of a CD are inside of its image. Images of CDs often contain complete sectors with their checksums, for example 2352 bytes in BIN files.
 * @property size Bytes of one sector.
 * @property start First of the 2048 bytes that belong to files.
 */
internal data class SectorLayout(val size: Int, val start: Int) {
    /** Reads only the bytes that belong to files. Fails when the image ends before. */
    fun read(source: RandomSource, sector: Long, count: Int, target: ByteArray, offset: Int) {
        if (size == DATA) return source.readFully(sector * DATA, target, offset, count * DATA)
        val step = minOf(count, READ_AT_ONCE / size)
        val raw = ByteArray(step * size)
        var done = 0
        while (done < count) {
            val part = minOf(step, count - done)
            // What stands behind the files in the last sector may be missing.
            source.readFully((sector + done) * size, raw, 0, (part - 1) * size + start + DATA)
            for (i in 0 until part) System.arraycopy(raw, i * size + start, target, offset + (done + i) * DATA, DATA)
            done += part
        }
    }

    companion object {
        const val DATA = 2048
        private const val READ_AT_ONCE = 1 shl 20

        /** Usual CD sectors of the PS1: 2352 bytes, with the files behind 16 bytes for the position and 8 bytes for the kind of the sector. */
        val usual = SectorLayout(2352, 24)

        /** The most common ones first. 2448 has the subchannels behind each sector, 2336 has no position, 2340 and 2368 come from old programs. */
        private val known = listOf(
            usual, SectorLayout(2048, 0), SectorLayout(2352, 16), SectorLayout(2336, 8), SectorLayout(2448, 24), SectorLayout(2448, 16),
            SectorLayout(2340, 12), SectorLayout(2340, 4), SectorLayout(2368, 24), SectorLayout(2368, 16), SectorLayout(2328, 0),
        )
        private val mark = byteArrayOf(1) + "CD001".toByteArray()

        /** Looks for the description of the disc in sector 16. Discs without one, for example with music only, get the usual layout. */
        fun of(source: RandomSource): SectorLayout = known.firstOrNull { source.readUpTo(16L * it.size + it.start, mark.size).contentEquals(mark) } ?: usual
    }
}

/**
 * An encrypted PS3 disc image that is decrypted while it is read. The first sector lists the areas that are not encrypted. Each sector is encrypted on its own with the key of the disc.
 */
internal class EncryptedDisc private constructor(private val source: RandomSource, key: ByteArray, private val borders: LongArray) : RandomSource {
    private val key = SecretKeySpec(key, "AES")
    private val cipher = Cipher.getInstance("AES/CBC/NoPadding")

    override val size: Long get() = source.size

    @Synchronized
    override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
        if (position >= size) return -1
        val sector = position / SECTOR
        val next = borders.firstOrNull { it > sector } ?: Long.MAX_VALUE
        // The areas take turns, and the first one is not encrypted.
        val isPlain = borders.count { it <= sector } % 2 == 0
        val end = minOf(size, if (next > size / SECTOR) size else next * SECTOR)
        val part = minOf(count.toLong(), end - position).toInt()
        if (isPlain) return source.read(position, buffer, offset, part)

        val inside = (position % SECTOR).toInt()
        if (inside == 0 && part >= SECTOR) {
            val whole = part - part % SECTOR
            source.readFully(position, buffer, offset, whole)
            decrypt(buffer, offset, whole, sector)
            return whole
        }
        // A part of one sector. The end of a cut off image is not a complete one.
        val one = ByteArray(minOf(SECTOR.toLong(), size - sector * SECTOR).toInt())
        source.readFully(sector * SECTOR, one)
        decrypt(one, 0, one.size - one.size % 16, sector)
        val copied = minOf(part, one.size - inside)
        System.arraycopy(one, inside, buffer, offset, copied)
        return copied
    }

    /**
     * Decrypts complete sectors. Each one starts with its own number, but one call for all of them is much faster. So all are decrypted as one piece,
     * and then the first block of each sector gets the number of the sector in place of the last block of the one in front of it.
     * Sectors that contain only zeros were never written, so they are not encrypted.
     */
    private fun decrypt(data: ByteArray, offset: Int, count: Int, first: Long) {
        if (count == 0) return
        val sectors = (count + SECTOR - 1) / SECTOR
        val isEmpty = BooleanArray(sectors) { isEmpty(data, offset + it * SECTOR, offset + minOf(count, (it + 1) * SECTOR)) }
        val last = ByteArray(sectors * 16)
        for (i in 0 until sectors - 1) System.arraycopy(data, offset + (i + 1) * SECTOR - 16, last, i * 16, 16)
        val start = ByteArray(16)
        start.putI32be(12, first.toInt())
        cipher.init(Cipher.DECRYPT_MODE, key, IvParameterSpec(start))
        cipher.doFinal(data, offset, count, data, offset)
        for (i in 1 until sectors) {
            val at = offset + i * SECTOR
            start.putI32be(12, (first + i).toInt())
            for (k in 0 until 16) data[at + k] = (data[at + k].toInt() xor last[(i - 1) * 16 + k].toInt() xor start[k].toInt()).toByte()
        }
        for (i in 0 until sectors) if (isEmpty[i]) data.fill(0, offset + i * SECTOR, offset + minOf(count, (i + 1) * SECTOR))
    }

    override fun close() = source.close()

    companion object {
        private const val SECTOR = 2048

        /** Returns the image as it is when it is not encrypted. */
        fun open(source: RandomSource, key: ByteArray): RandomSource {
            val borders = bordersOf(source) ?: return source
            // Decrypted images keep the list of areas. A program that can be read shows that there is nothing to do.
            return if (isReadable(source)) source else EncryptedDisc(source, key, borders)
        }

        /** First sectors of all areas but the first one. Null when the image has no areas that are encrypted. */
        private fun bordersOf(source: RandomSource): LongArray? {
            if (source.size < 17 * SECTOR) return null
            val head = source.readAt(0, SECTOR)
            val plain = head.i32be(0)
            if (plain !in 2..31) return null
            // For each plain area its first and its last sector.
            val borders = LongArray((plain - 1) * 2) { i -> if (i % 2 == 0) head.u32be(12 + i * 4) + 1 else head.u32be(12 + i * 4) }
            return borders.takeIf { list -> list[0] > 0 && (1 until list.size).all { list[it] >= list[it - 1] } }
        }

        private fun isReadable(source: RandomSource): Boolean = try {
            Ps3Iso.open("", source.slice(0, source.size)).isEncrypted == false
        } catch (_: UserException) {
            false
        }

        private fun isEmpty(data: ByteArray, start: Int, end: Int): Boolean {
            for (i in start until end) if (data[i] != 0.toByte()) return false
            return true
        }
    }
}
