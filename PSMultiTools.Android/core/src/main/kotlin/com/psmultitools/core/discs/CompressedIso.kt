package com.psmultitools.core.discs

import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.TargetStream
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.putI64le
import com.psmultitools.core.io.quietly
import com.psmultitools.core.io.readFully
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.requireSpace
import com.psmultitools.core.io.write
import com.psmultitools.core.io.writeZeros
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import java.io.Closeable
import java.io.EOFException
import java.util.concurrent.ConcurrentLinkedQueue
import java.util.zip.Deflater

/** Writes and decompresses disc images in the formats CSO, ZSO and DAX. */
object CompressedIso {
    const val DEFAULT_BLOCK_SIZE = 2048
    private const val PIECE_SIZE = 1 shl 20

    /** Numbers of the table that are written together. */
    private const val PAGE_NUMBERS = 1 shl 16

    /**
     * Compresses a disc image. A CSO or ZSO file as source is converted.
     * @param source ISO or another image. The content is not checked.
     * @param name Name of the new file. An existing file is replaced.
     * @param level 1 (fast) to 9 (small).
     * @param blockSize 2048 works everywhere. Larger blocks (a power of two up to 262144) save space, but not every reader knows them.
     */
    fun compress(
        source: StorageFile, folder: StorageFolder, name: String, operation: Operation,
        format: CompressedIsoFormat = CompressedIsoFormat.Cso, level: Int = 9, blockSize: Int = DEFAULT_BLOCK_SIZE,
    ): StorageFile {
        require(level in 1..9) { "The level is a number from 1 to 9." }
        require(format != CompressedIsoFormat.Dax) { "DAX files can only be read." }
        if (blockSize !in DEFAULT_BLOCK_SIZE..CompressedIsoSource.MAX_BLOCK_SIZE || blockSize and (blockSize - 1) != 0) {
            throw UserException(t("The block size has to be a power of two from 2048 to 262144."))
        }
        return openPlain(source).use { input ->
            val size = input.size
            val blocks = (size + blockSize - 1) / blockSize
            if (size == 0L) throw UserException(t("{0} is empty.", source.name))
            if (blocks >= Int.MAX_VALUE / 4) throw UserException(t("{0} is too large for this block size.", source.name))
            operation.report(0, size, t("Writing {0}", name))
            folder.create(name).use { file ->
                TargetStream(file.target).use { output -> writeBlocks(input, output, format, level, blockSize, operation) { position, data, count -> file.target.write(position, data, 0, count) } }
                file.commit()
            }
        }
    }

    /** Writes the original image of a CSO, ZSO or DAX file. */
    fun decompress(source: StorageFile, folder: StorageFolder, name: String, operation: Operation): StorageFile = source.open().use { file ->
        try {
            CompressedIsoSource(file, ownsSource = false).use { input ->
                folder.requireSpace(input.size)
                operation.report(0, input.size, t("Writing {0}", name))
                folder.write(name) { output -> readBlocks(file, input, output, operation) }
            }
        } catch (error: FormatException) {
            throw UserException(Texts.titled(source.name, error.message.orEmpty()), error)
        }
    }

    private fun readBlocks(file: RandomSource, input: CompressedIsoSource, output: TargetStream, operation: Operation) {
        val most = maxOf(1, PIECE_SIZE / input.blockSize)
        val inflaters = ConcurrentLinkedQueue<InflaterPair>()
        var next = 0L
        var done = 0L
        try {
            OrderedWork.process(
                operation,
                create = { PackedPiece(ByteArray(most * input.blockSize)) },
                read = { piece ->
                    val count = minOf(most.toLong(), input.blockCount - next).toInt()
                    piece.places = List(count) { input.locate(next + it) }
                    piece.load(file)
                    next += count
                    count > 0
                },
                work = { piece ->
                    val own = inflaters.poll() ?: InflaterPair()
                    piece.places.forEachIndexed { i, place -> input.decompress(place, piece.packed, piece.positions[i], piece.plain, i * input.blockSize, own) }
                    inflaters += own
                },
                write = { piece ->
                    val count = piece.places.sumOf { input.sizeOf(it.number) }
                    output.write(piece.plain, 0, count)
                    done += count
                    operation.report(done, input.size)
                },
            )
        } finally {
            inflaters.forEach { it.close() }
        }
    }

    private fun writeBlocks(input: RandomSource, output: TargetStream, format: CompressedIsoFormat, level: Int, blockSize: Int, operation: Operation, writeAt: (Long, ByteArray, Int) -> Unit) {
        val size = input.size
        val blocks = (size + blockSize - 1) / blockSize

        // Positions are stored in 31 bits. Larger files are aligned to 2, 4, ... bytes.
        val first = CompressedIsoSource.HEADER_SIZE + 4 * (blocks + 1)
        var shift = 0
        while ((first + (1L shl shift) + blocks * blockSize) shr shift > Int.MAX_VALUE) shift++
        val align = 1 shl shift
        output.writeZeros(aligned(first, align))
        // Nothing of the empty table may be left in the buffer, because its parts are written at other times than the blocks.
        output.flush()

        val page = ByteArray(4 * PAGE_NUMBERS)
        var number = 0L
        fun writePage() {
            val count = ((number - 1) % PAGE_NUMBERS + 1).toInt()
            writeAt(CompressedIsoSource.HEADER_SIZE + 4 * (number - count), page, 4 * count)
        }
        fun addNumber(value: Int) {
            page.putI32le((number % PAGE_NUMBERS).toInt() * 4, value)
            if (++number % PAGE_NUMBERS == 0L) writePage()
        }

        val most = maxOf(1, PIECE_SIZE / blockSize)
        val packers = ConcurrentLinkedQueue<BlockPacker>()
        var next = 0L
        var done = 0L
        try {
            OrderedWork.process(
                operation,
                create = { PlainPiece(ByteArray(most * blockSize), ByteArray(most * blockSize), IntArray(most), BooleanArray(most)) },
                read = { piece ->
                    val wanted = minOf(piece.plain.size.toLong(), size - next).toInt()
                    if (wanted > 0) input.readFully(next, piece.plain, 0, wanted)
                    next += wanted
                    piece.count = (wanted + blockSize - 1) / blockSize
                    // The last block is filled up with zeros. The header keeps the real size.
                    piece.plain.fill(0, wanted, piece.count * blockSize)
                    wanted > 0
                },
                work = { piece ->
                    val packer = packers.poll() ?: BlockPacker(blockSize, level, format)
                    for (i in 0 until piece.count) {
                        piece.lengths[i] = packer.pack(piece.plain, i * blockSize, piece.packed, i * blockSize, align)
                        piece.isLz4[i] = packer.isLz4
                    }
                    packers += packer
                },
                write = { piece ->
                    for (i in 0 until piece.count) {
                        val length = piece.lengths[i]
                        val entry = (output.position shr shift).toInt()
                        val isMarked = if (format == CompressedIsoFormat.Cso2) piece.isLz4[i] else length == 0
                        addNumber(if (isMarked) entry or CompressedIsoSource.FLAG else entry)
                        output.write(if (length == 0) piece.plain else piece.packed, i * blockSize, if (length == 0) blockSize else length)
                        output.writeZeros(aligned(output.position, align) - output.position)
                    }
                    done = minOf(size, done + piece.count.toLong() * blockSize)
                    operation.report(done, size)
                },
            )
        } finally {
            packers.forEach { it.close() }
        }
        addNumber((output.position shr shift).toInt())
        if (number % PAGE_NUMBERS != 0L) writePage()
        output.flush()
        val header = header(format, size, blockSize, shift)
        writeAt(0, header, header.size)
    }

    private fun openPlain(file: StorageFile): RandomSource {
        val source = file.open()
        return try {
            if (CompressedIsoSource.isCompressed(source.readUpTo(0, 4))) CompressedIsoSource(source) else source
        } catch (error: Exception) {
            quietly { source.close() }
            throw error
        }
    }

    private fun aligned(position: Long, align: Int): Long = (position + align - 1) / align * align

    private fun header(format: CompressedIsoFormat, size: Long, blockSize: Int, shift: Int): ByteArray {
        val header = ByteArray(CompressedIsoSource.HEADER_SIZE)
        (if (format == CompressedIsoFormat.Zso) "ZISO" else "CISO").toByteArray().copyInto(header)
        header.putI32le(4, CompressedIsoSource.HEADER_SIZE)
        header.putI64le(8, size)
        header.putI32le(16, blockSize)
        header[20] = if (format == CompressedIsoFormat.Cso2) 2 else 1
        header[21] = shift.toByte()
        return header
    }

    /** Several blocks on their way into a compressed image. */
    private class PlainPiece(val plain: ByteArray, val packed: ByteArray, val lengths: IntArray, val isLz4: BooleanArray) {
        var count = 0
    }

    /** Several blocks on their way out of a compressed image. */
    private class PackedPiece(val plain: ByteArray) {
        var places: List<CompressedIsoSource.StoredBlock> = emptyList()
        var packed = ByteArray(0)
        var positions = IntArray(0)

        /** Reads all blocks at once when they stand together, which is the normal case. */
        fun load(file: RandomSource) {
            if (places.isEmpty()) return
            val first = places.minOf { it.offset }
            val end = places.maxOf { it.offset + it.length }
            if (end > file.size) throw EOFException()
            val total = places.sumOf { it.length.toLong() }
            positions = IntArray(places.size)
            if (end - first <= maxOf(total, PIECE_SIZE.toLong()) * 2) {
                reserve(end - first)
                file.readFully(first, packed, 0, (end - first).toInt())
                places.forEachIndexed { i, place -> positions[i] = (place.offset - first).toInt() }
                return
            }
            reserve(total)
            var position = 0
            places.forEachIndexed { i, place ->
                file.readFully(place.offset, packed, position, place.length)
                positions[i] = position
                position += place.length
            }
        }

        private fun reserve(count: Long) {
            if (packed.size < count) packed = ByteArray(count.toInt())
        }
    }

    /** Compresses blocks on one thread. */
    private class BlockPacker(private val blockSize: Int, level: Int, private val format: CompressedIsoFormat) : Closeable {
        private val deflater = if (format == CompressedIsoFormat.Zso) null else Deflater(level, true)
        private val lz4 = if (format == CompressedIsoFormat.Cso) null else Lz4Encoder(blockSize, level)
        private val second = ByteArray(blockSize)

        /** True when the last block uses LZ4. */
        var isLz4 = false
            private set

        /** Length of the compressed block, or 0 when compressing does not save space. */
        fun pack(plain: ByteArray, offset: Int, target: ByteArray, targetOffset: Int, align: Int): Int {
            var length = 0
            isLz4 = false
            if (deflater != null) {
                deflater.reset()
                deflater.setInput(plain, offset, blockSize)
                deflater.finish()
                val count = deflater.deflate(target, targetOffset, blockSize)
                if (deflater.finished() && count < blockSize) length = count
            }
            if (lz4 != null) {
                val other = lz4.compress(plain, offset, blockSize, second, 0, blockSize)
                // LZ4 is faster to read, so it wins when both have the same size.
                if (other > 0 && (length == 0 || other <= length)) {
                    System.arraycopy(second, 0, target, targetOffset, other)
                    length = other
                    isLz4 = true
                }
            }
            // With the alignment the block may be as large as the original. Version 2 even relies on the size to find plain blocks.
            if (length > 0 && aligned(length.toLong(), align) < blockSize) return length
            isLz4 = false
            return 0
        }

        override fun close() {
            deflater?.end()
        }
    }
}
