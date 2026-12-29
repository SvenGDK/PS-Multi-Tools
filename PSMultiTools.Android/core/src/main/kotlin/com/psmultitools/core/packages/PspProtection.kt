// The keys, the formats and the order of the steps come from pkg2zip (pkg2zip_psp.c and pkg2zip_aes.c), https://github.com/lusid1/pkg2zip.
// It is in the public domain. The code in this file is new.
package com.psmultitools.core.packages

import com.psmultitools.core.discs.OrderedWork
import com.psmultitools.core.io.AesEcb
import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.TargetStream
import com.psmultitools.core.io.aesCbc
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.i32le
import com.psmultitools.core.io.parseHex
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.readFully
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.u32le
import com.psmultitools.core.io.u8
import com.psmultitools.core.text.t

/** The second protection of files in packages for the PSP. Its keys are the same for all games and are in every PSP. */
internal object PspProtection {
    private val KEY_38 = parseHex("12468D7E1C42209BBA5426835EB03303")!!
    private val KEY_39 = parseHex("C43BB6D653EE67493EA95FBC0CED6F8A")!!
    private val KEY_63 = parseHex("9C9B1372F8C640CF1C62F5D592DDB582")!!
    private val HASH_3 = parseHex("E350ED1D910A1FD029BB1C3EF34077FB")!!
    private val HASH_4 = parseHex("135FA47CAB395BA476B8CCA98F3A0445")!!
    private val HASH_5 = parseHex("678D7FA32A9CA0D1508AD8385E4B017E")!!
    private const val PGD_MAGIC = "\u0000PGD"
    private const val PGD_SIZE = 0x90

    /** The key stream of one file. The stream is the decryption of counted blocks, each combined with the one before. Several threads can use it. */
    class Stream(private val start: ByteArray) {
        /** Decrypts bytes in place. [block] is the number of the first 16 bytes in the file. */
        fun process(block: Int, data: ByteArray, offset: Int, count: Int) {
            if (count <= 0) return
            val counters = ByteArray((count + 15) / 16 * 16)
            for (i in counters.indices step 16) {
                start.copyInto(counters, i, 0, 12)
                counters.putI32le(i + 12, block + i / 16 + 1)
            }
            val before = if (block == 0) ByteArray(16) else start.copyOf().also { it.putI32le(12, block) }
            val stream = aesCbc(KEY_63, before, counters, decrypt = true)
            for (i in 0 until count) data[offset + i] = (data[offset + i].toInt() xor stream[i].toInt()).toByte()
        }
    }

    /**
     * The stream of a file.
     * @param mac Signature of the header, see [macOf].
     * @param key 16 bytes behind the signed ones.
     * @param seed 16 more bytes of the header.
     */
    fun streamOf(mac: ByteArray, key: ByteArray, seed: ByteArray): Stream {
        val start = xor(mac, AesEcb(KEY_38, decrypt = true).process(key), seed, HASH_3, HASH_5)
        return Stream(xor(AesEcb(KEY_39, decrypt = true).process(start), HASH_4))
    }

    /** The stream of a disc image. Its key has a second encryption. */
    fun streamOfImage(header: ByteArray): Stream =
        streamOf(macOf(header, 0xC0), AesEcb(KEY_63, decrypt = true).process(header.copyOfRange(0xC0, 0xD0)), header.copyOfRange(0xA0, 0xB0))

    /**
     * Content of a file with the ending .EDAT, or null when it has another kind of protection.
     * The file starts with a header, whose size is in it. A block with the letters PGD and the data follow.
     */
    fun openEdat(source: RandomSource): RandomSource? {
        val start = source.readUpTo(0, 0x10)
        if (start.size < 0x10) return null
        val place = start.u8(0x0C).toLong()
        val header = source.readUpTo(place, PGD_SIZE)
        if (header.size < PGD_SIZE || !isPgd(header)) return null
        // The signature is the one of the encrypted header.
        val mac = macOf(header, 0x70)
        val key = header.copyOfRange(0x70, 0x80)
        streamOf(mac, key, header.copyOfRange(0x10, 0x20)).process(0, header, 0x30, 0x30)
        val size = header.u32le(0x44)
        if (header.i32le(0x4C) != PGD_SIZE || size > source.size - place - PGD_SIZE) return null
        val stream = streamOf(mac, key, header.copyOfRange(0x30, 0x40))
        return object : RandomSource {
            override val size: Long = size

            override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
                if (position >= size) return -1
                val part = minOf(count.toLong(), size - position).toInt()
                val skip = (position % 16).toInt()
                val data = ByteArray(skip + part)
                source.readFully(place + PGD_SIZE + position - skip, data)
                stream.process((position / 16).toInt(), data, 0, data.size)
                data.copyInto(buffer, offset, skip)
                return part
            }
        }
    }

    /** KEYS.BIN of a PS1 game: with it, the game starts on every PSP. Null when the disc has another kind of protection. */
    fun keysOf(disc: RandomSource): ByteArray? {
        val magic = disc.readUpTo(0, 16)
        val place = when {
            magic.hasAt(0, "PSTITLE") -> 0x200L
            magic.hasAt(0, "PSISO") -> 0x400L
            else -> return null
        }
        val header = disc.readUpTo(place, PGD_SIZE)
        if (header.size < PGD_SIZE || !isPgd(header)) return null
        return xor(macOf(header, 0x70), AesEcb(KEY_38, decrypt = true).process(header.copyOfRange(0x70, 0x80)), HASH_3)
    }

    private fun isPgd(header: ByteArray): Boolean = header.hasAt(0, PGD_MAGIC) && header.i32le(4) == 1 && header.i32le(8) == 1

    /** AES-CMAC of the first bytes. Their number is a multiple of 16. */
    internal fun macOf(data: ByteArray, count: Int): ByteArray {
        val key = AesEcb(KEY_38, decrypt = false).process(ByteArray(16))
        val last = ByteArray(16)
        for (i in 0..15) last[i] = ((key.u8(i) shl 1) or (if (i < 15) key.u8(i + 1) shr 7 else 0)).toByte()
        if (key.u8(0) and 0x80 != 0) last[15] = (last.u8(15) xor 0x87).toByte()
        val signed = data.copyOf(count)
        for (i in 0..15) signed[count - 16 + i] = (signed.u8(count - 16 + i) xor last.u8(i)).toByte()
        return aesCbc(KEY_38, ByteArray(16), signed, decrypt = false).copyOfRange(count - 16, count)
    }

    private fun xor(vararg parts: ByteArray): ByteArray = ByteArray(16) { i -> parts.fold(0) { sum, part -> sum xor part[i].toInt() }.toByte() }
}

/**
 * The disc image of a PSP game in the last part of its program (DATA.PSAR), which starts with NPUMDIMG.
 * It has encrypted blocks, most of them also compressed.
 */
internal class PspDiscImage private constructor(private val source: RandomSource, private val header: ByteArray) {
    private val stream = PspProtection.streamOfImage(header)
    private val blockSize: Int = header.i32le(0x0C) * SECTOR
    private val blocks: Int
    private val table: Long

    /** Size of the image in bytes. */
    val size: Long

    init {
        if (blockSize !in SECTOR..MOST_SECTORS * SECTOR) throw damaged()
        stream.process(0, header, 0x40, 0x60)
        // The sectors of the image, including the last one.
        val sectors = header.u32le(0x64) - header.u32le(0x54) - 1
        val perBlock = blockSize / SECTOR
        val count = (sectors + perBlock - 1) / perBlock
        table = header.u32le(0x6C)
        if (sectors <= 0 || count > Int.MAX_VALUE || table + count * ROW > source.size) throw damaged()
        blocks = count.toInt()
        size = count * blockSize
    }

    /** One part of the image for one thread. */
    private inner class Piece {
        private val decoder = Lzrc()
        private val rows = LongArray(BLOCKS_AT_ONCE)
        private val sizes = IntArray(BLOCKS_AT_ONCE)
        private val flags = IntArray(BLOCKS_AT_ONCE)
        private val stored = Array(BLOCKS_AT_ONCE) { ByteArray(blockSize) }
        private val decompressed = ByteArray(blockSize)
        private var count = 0
        val data = ByteArray(BLOCKS_AT_ONCE * blockSize)
        val size: Int get() = count * blockSize

        fun read(first: Int): Boolean {
            count = minOf(BLOCKS_AT_ONCE, blocks - first)
            if (count <= 0) return false
            val list = source.readAt(table + first.toLong() * ROW, count * ROW)
            for (i in 0 until count) {
                val numbers = IntArray(8) { list.i32le(i * ROW + it * 4) }
                rows[i] = (numbers[4] xor numbers[2] xor numbers[3]).toLong() and 0xFFFFFFFFL
                sizes[i] = numbers[5] xor numbers[1] xor numbers[2]
                flags[i] = numbers[6] xor numbers[0] xor numbers[3]
                if (sizes[i] !in 1..blockSize || rows[i] + sizes[i] > source.size) throw damaged()
                source.readFully(rows[i], stored[i], 0, sizes[i])
            }
            return true
        }

        fun decode() {
            for (i in 0 until count) {
                if (flags[i] and PLAIN == 0) stream.process((rows[i] / 16).toInt(), stored[i], 0, sizes[i])
                if (sizes[i] == blockSize) {
                    stored[i].copyInto(data, i * blockSize)
                    continue
                }
                val size = try {
                    decoder.decode(stored[i], sizes[i], decompressed)
                } catch (error: Lzrc.DamagedDataException) {
                    throw damaged(error)
                }
                if (size != blockSize) throw damaged()
                decompressed.copyInto(data, i * blockSize)
            }
        }
    }

    /** Writes the image. [doneBefore] and [total] are for the progress of several files. */
    fun write(output: TargetStream, operation: Operation, doneBefore: Long = 0, total: Long = size) {
        var next = 0
        var done = doneBefore
        OrderedWork.process(
            operation,
            create = { Piece() },
            read = { piece -> piece.read(next).also { next += BLOCKS_AT_ONCE } },
            work = { it.decode() },
            write = { piece ->
                output.write(piece.data, 0, piece.size)
                done += piece.size
                operation.report(done, total)
            },
        )
    }

    companion object {
        private const val MAGIC = "NPUMDIMG"
        private const val HEADER_SIZE = 0x100
        private const val ROW = 32
        private const val SECTOR = 2048
        private const val MOST_SECTORS = 16
        private const val BLOCKS_AT_ONCE = 16

        /** The mark of a block without encryption. */
        private const val PLAIN = 4

        /** Null when the data is no disc image. */
        fun open(source: RandomSource): PspDiscImage? {
            val header = source.readUpTo(0, HEADER_SIZE)
            return if (header.size == HEADER_SIZE && header.hasAt(0, MAGIC)) PspDiscImage(source, header) else null
        }

        private fun damaged(cause: Throwable? = null) = FormatException(t("The disc image in the package is damaged."), cause)
    }
}
