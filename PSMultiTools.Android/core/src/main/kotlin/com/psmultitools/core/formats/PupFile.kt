package com.psmultitools.core.formats

import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.FolderWriter
import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.TargetStream
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.copyTo
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.i64le
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.requireSpace
import com.psmultitools.core.io.u16be
import com.psmultitools.core.io.u16le
import com.psmultitools.core.io.u32le
import com.psmultitools.core.io.u8
import com.psmultitools.core.io.zeroTerminated
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import java.io.Closeable
import java.io.EOFException
import java.util.zip.DataFormatException
import java.util.zip.Inflater

/**
 * One part of a decrypted PUP file.
 * @property storedSize Size in the PUP file.
 * @property size Size of the decompressed part.
 * @property name File name with "/" relative to the output folder.
 */
data class PupPart(val index: Int, val flags: Long, val offset: Long, val storedSize: Long, val size: Long, val name: String = "") {
    val id: Int get() = (flags ushr 20).toInt()

    /** Stored in blocks with a table that is a part of its own. */
    val isBlocked: Boolean get() = flags and 0x800 != 0L

    val isCompressed: Boolean get() = flags and 8 != 0L

    /** A table with the checksums and positions of the blocks of another part. */
    val isTable: Boolean get() = flags and 1 != 0L

    /** Parts that belong to the signature and hold no file. */
    internal val isSpecial: Boolean get() = flags >= 0xE0000000

    internal val blockSize: Int get() = 1 shl ((flags.toInt() and 0xF000 shr 12) + 12)
}

/** Result of an extraction: the number of written parts and the names of those that could not be read. */
class PupResult(val written: Int, val failed: List<String>)

/**
 * System software of PS4 and PS5. Decrypted files (PS4UPDATE1.PUP.dec) are split into their parts and decompressed. The file from the download
 * (PS4UPDATE.PUP) is a container with several encrypted files, which are written as they are.
 * @property isContainer True for the update file as it is downloaded. Its parts are encrypted PUP files.
 * @property parts All parts with a file, in the order of the PUP file.
 */
class PupFile private constructor(private val source: RandomSource, val isPs5: Boolean, val isContainer: Boolean, val parts: List<PupPart>) : Closeable {
    /**
     * Writes the parts into a folder. A part that cannot be read does not stop the others.
     * @param withTables Also writes the block tables, which only matter for research.
     */
    fun extract(folder: StorageFolder, withTables: Boolean, operation: Operation): PupResult {
        val chosen = parts.filter { withTables || !it.name.startsWith(TABLE_FOLDER) }
        // Damaged sizes can be so large that their sum does not fit into a number.
        val total = chosen.fold(0L) { sum, part -> if (part.size > Long.MAX_VALUE - sum) Long.MAX_VALUE else sum + part.size }.coerceAtLeast(1)
        folder.requireSpace(total)
        val writer = FolderWriter(folder)
        val failed = ArrayList<String>()
        var done = 0L
        for (part in chosen) {
            val facts = listOf(
                if (isContainer) null else t("part {0}", part.id), ByteSize.format(part.size), if (part.isBlocked) t("in blocks") else null, if (part.isCompressed) t("compressed") else null,
            )
            operation.log(Texts.titled(part.name, Texts.listOf(facts)))
            operation.report(done, total, t("Extracting {0}", part.name))
            try {
                writer.write(part.name) { write(part, it, operation, done, total) }
            } catch (error: Exception) {
                if (error !is FormatException && error !is EOFException) throw error
                failed += part.name
                operation.log(t("{0} could not be unpacked: {1}", part.name, describe(error)))
            }
            done += part.size
        }
        operation.report(1, 1)
        return PupResult(chosen.size - failed.size, failed)
    }

    override fun close() = source.close()

    private fun write(part: PupPart, output: TargetStream, operation: Operation, done: Long, total: Long) {
        if (!part.isCompressed) return source.copyTo(output, operation, part.offset, part.storedSize, done, total)
        if (part.isBlocked) return writeBlocks(part, output, operation, done, total)
        var left = part.size
        if (left == 0L) return
        val size = ZlibReader.read(source, part.offset, part.storedSize) { data, count ->
            if (count > left) throw damagedBlock()
            output.write(data, 0, count)
            left -= count
            operation.report(done + part.size - left, total)
        }
        if (size == ZlibReader.DAMAGED) throw damagedBlock()
        if (left > 0) throw EOFException()
    }

    /**
     * Every block is stored as it is or as zlib data. The table holds a checksum per block and then position and length per block.
     * Lengths are filled up to 16 bytes, the lowest four bits tell how many bytes were added.
     */
    private fun writeBlocks(part: PupPart, output: TargetStream, operation: Operation, done: Long, total: Long) {
        val blockSize = part.blockSize
        val count = if (part.size == 0L) 0 else (part.size - 1) / blockSize + 1
        val table = parts.firstOrNull { it.isTable && it.id == part.index } ?: throw FormatException(t("The table of its blocks is missing."))
        if (count > MAX_BLOCKS) throw FormatException(t("The table of its blocks is too large."))
        val places = readPlaces(table, count.toInt())
        BlockReader(source, output).use { blocks ->
            var position = part.offset
            for (i in 0 until count.toInt()) {
                val before = i * blockSize.toLong()
                operation.report(done + before, total)
                val wanted = minOf(blockSize.toLong(), part.size - before).toInt()
                val offset = places.u32le(i * 8)
                val size = places.u32le(i * 8 + 4)
                val padded = size and 0xF.inv()
                val used = padded - (size and 0xF)
                // The first block has the offset 0 and starts with the part. Blocks without offset follow the one before.
                if (offset != 0L) position = part.offset + offset
                if (used == wanted.toLong()) {
                    blocks.copy(position, wanted)
                    position += padded
                } else if (blocks.inflate(position, used, wanted)) {
                    position += padded
                } else {
                    // The last block is stored without filling when packing does not make it smaller.
                    if (size != wanted.toLong()) throw FormatException(t("Block {0} is damaged.", i))
                    output.seek(before)
                    blocks.copy(position, wanted)
                    position += size
                }
            }
        }
    }

    /** Position and length of each block. The checksums in front of them are not needed. */
    private fun readPlaces(table: PupPart, count: Int): ByteArray {
        val start = count.toLong() * HASH_SIZE
        val size = count * 8
        if ((if (table.isCompressed) table.size else table.storedSize) < start + size) throw FormatException(t("The table of its blocks is too short."))
        if (!table.isCompressed) return source.readAt(table.offset + start, size)
        val places = ByteArray(size)
        if (size == 0) return places
        var position = 0L
        val decompressed = ZlibReader.read(source, table.offset, table.storedSize) { data, length ->
            val from = maxOf(position, start)
            val to = minOf(position + length, start + size)
            if (from < to) System.arraycopy(data, (from - position).toInt(), places, (from - start).toInt(), (to - from).toInt())
            position += length
        }
        if (decompressed == ZlibReader.DAMAGED) throw damagedBlock()
        return if (position >= start + size) places else throw EOFException()
    }

    /** Copies and decompresses blocks with the same buffers. */
    private class BlockReader(private val source: RandomSource, private val output: TargetStream) : Closeable {
        private val inflater = Inflater()

        /** Reads the data behind the header of two bytes and does not compare the checksum. */
        private val unchecked = Inflater(true)
        private val packed = ByteArray(1 shl 16)
        private val plain = ByteArray(1 shl 16)

        fun copy(position: Long, count: Int) {
            var done = 0
            while (done < count) {
                val read = source.read(position + done, plain, 0, minOf(count - done, plain.size))
                if (read <= 0) throw EOFException()
                output.write(plain, 0, read)
                done += read
            }
        }

        /**
         * Decompresses a block. False when it is not zlib data of the wanted size. Then a part of it can be written already, and it can still be a block that is stored as it is.
         * Fails when the block has this size, but a wrong checksum.
         */
        fun inflate(position: Long, length: Long, wanted: Int): Boolean {
            if (length <= 2 || length > source.size - position) return false
            try {
                return fills(inflater, position, length, wanted) { output.write(plain, 0, it) }
            } catch (_: DataFormatException) {
                val isPacked = try {
                    fills(unchecked, position + 2, length - 2, wanted) {}
                } catch (_: DataFormatException) {
                    false
                }
                return if (isPacked) throw damagedBlock() else false
            }
        }

        /** Reads up to the end, because the checksum is behind the last byte. */
        private inline fun fills(inflater: Inflater, position: Long, length: Long, wanted: Int, sink: (Int) -> Unit): Boolean {
            inflater.reset()
            var at = 0L
            var done = 0
            while (!inflater.finished()) {
                val count = inflater.inflate(plain)
                if (count > 0) {
                    done += count
                    if (done > wanted) return false
                    sink(count)
                    continue
                }
                if (inflater.finished() || inflater.needsDictionary() || at >= length) break
                val read = source.read(position + at, packed, 0, minOf(length - at, packed.size.toLong()).toInt())
                if (read <= 0) break
                inflater.setInput(packed, 0, read)
                at += read
            }
            return done == wanted
        }

        override fun close() {
            inflater.end()
            unchecked.end()
        }
    }

    companion object {
        private const val PS4_MAGIC = 0x1D3D154FL
        private const val PS5_MAGIC = 0xEEF51454L
        private const val HEADER_SIZE = 0x20
        private const val ENTRY_SIZE = 0x20
        private const val HASH_SIZE = 32
        private const val TABLE_FOLDER = "tables/"
        private const val CONTAINER_SECTOR = 512
        private const val CONTAINER_ENTRY_SIZE = 48

        /** Enough for a part with 8 GB in the smallest blocks. */
        private const val MAX_BLOCKS = 1L shl 21

        fun open(file: StorageFile): PupFile {
            val source = file.open()
            try {
                return read(source, file.name)
            } catch (error: Throwable) {
                source.close()
                throw error
            }
        }

        private fun read(source: RandomSource, name: String): PupFile {
            val head = source.readUpTo(0, HEADER_SIZE)
            if (head.size < HEADER_SIZE) throw UserException(t("{0} is not a PUP file.", name))
            if (head.hasAt(0, "SLB2")) {
                val files = readContainer(source, name, minOf(64, head.u32le(12)).toInt())
                return PupFile(source, files.any { it.name.contains("PS5", ignoreCase = true) }, true, files)
            }
            val magic = head.u32le(0)
            if (magic != PS4_MAGIC && magic != PS5_MAGIC) throw UserException(t("{0} is not a PS4 or PS5 PUP file.", name))
            val count = head.u16le(0x18)
            val entries = source.readUpTo(HEADER_SIZE.toLong(), count * ENTRY_SIZE)
            if (count == 0 || entries.size < count * ENTRY_SIZE) throw encrypted(name)

            val parts = (0 until count).map { i ->
                val at = i * ENTRY_SIZE
                val part = PupPart(i, entries.u32le(at), entries.i64le(at + 8), entries.i64le(at + 16), entries.i64le(at + 24))
                // The table of an encrypted file is random data, so its numbers point anywhere.
                val isInside = part.offset in 0..source.size && part.storedSize in 0..source.size - part.offset && part.size >= 0
                if (!isInside && !part.isSpecial) throw encrypted(name)
                part
            }
            val named = giveNames(parts, magic == PS5_MAGIC)
            checkStart(source, name, named)
            return PupFile(source, magic == PS5_MAGIC, false, named)
        }

        /**
         * The header of an encrypted PUP file from the update container looks the same, only the data behind it differs.
         * The first compressed part has to start with a zlib header.
         */
        private fun checkStart(source: RandomSource, name: String, parts: List<PupPart>) {
            val part = parts.firstOrNull { it.isCompressed && !it.isBlocked && it.storedSize >= 2 } ?: return
            val start = source.readAt(part.offset, 2)
            if (start.u8(0) and 0x0F != 8 || start.u16be(0) % 31 != 0) throw encrypted(name)
        }

        private fun damagedBlock() = FormatException(t("The compressed block is damaged."))

        private fun encrypted(name: String) =
            UserException(t("{0} is encrypted or damaged. Only decrypted files can be split. They are created on a console and usually end with .PUP.dec.", name))

        /** The container has a list of positions in sectors, sizes in bytes and names. */
        private fun readContainer(source: RandomSource, name: String, count: Int): List<PupPart> {
            val parts = (0 until count).map { i ->
                val entry = source.readAt(HEADER_SIZE + i * CONTAINER_ENTRY_SIZE.toLong(), CONTAINER_ENTRY_SIZE)
                val offset = entry.u32le(0) * CONTAINER_SECTOR
                val size = entry.u32le(4)
                if (offset + size > source.size) throw UserException(t("{0} is incomplete or damaged.", name))
                PupPart(i, 0, offset, size, size, FileNames.clean(entry.zeroTerminated(16, 32, Charsets.US_ASCII).replace('\uFFFD', '?'), "part${i + 1}.PUP"))
            }
            return parts.ifEmpty { throw UserException(t("{0} is empty.", name)) }
        }

        private fun giveNames(parts: List<PupPart>, isPs5: Boolean): List<PupPart> {
            val named = parts.filterNot { it.isSpecial }.map { part ->
                val owner = if (part.isTable) parts.getOrNull(part.id)?.takeIf { it.isBlocked } else null
                part.copy(name = if (owner != null) "$TABLE_FOLDER${part.id}_for_${owner.id}.img" else if (isPs5) "parts/${part.id}.bin" else nameOf(part.id) ?: "unknown/${part.id}.img")
            }
            // Several parts belong to the same device, for example one per hardware revision. They get their number, so none replaces another.
            val byName = named.groupBy { it.name }
            val byNumber = named.groupingBy { it.name to it.id }.eachCount()
            return named.map { part ->
                when {
                    byName.getValue(part.name).size == 1 -> part
                    byNumber.getValue(part.name to part.id) > 1 -> part.copy(name = withNumber(part.name, "${part.id}_${part.index}"))
                    else -> part.copy(name = withNumber(part.name, "${part.id}"))
                }
            }
        }

        /** "orbis_swu.self" becomes "orbis_swu_512.self". The device names have no real extension. */
        private fun withNumber(name: String, number: String): String {
            val (stem, extension) = FileNames.split(name)
            return if (extension in setOf(".bin", ".img", ".self", ".xml")) "${stem}_$number$extension" else "${name}_$number"
        }

        /** Usual file names of the PS4 parts, as other programs use them, too. */
        private fun nameOf(id: Int): String? = when (id) {
            3 -> "wlan_firmware.bin"
            5 -> "secure_modules.bin"
            6 -> "system_fs_image.img"
            8 -> "eap_fs_image.img"
            9 -> "recovery_fs_image.img"
            11 -> "preinst_fs_image.img"
            12 -> "system_ex_fs_image.img"
            34 -> "torus2_firmware.bin"
            257 -> "eula.xml"
            512, 514 -> "orbis_swu.self"
            3337 -> "cp_firmware.bin"
            1, 13, 32, 36, 40, 42, 44, 46 -> "dev/sflash0s0x32b"
            2, 14, 33, 37, 43 -> "dev/sflash0s0x33"
            48 -> "dev/sflash0s0x38"
            4, 35, 38, 39, 45 -> "dev/sflash0s1.cryptx2b"
            10 -> "dev/sflash0s1.cryptx40"
            7 -> "dev/da0x2"
            in 16..22 -> "dev/sbram0"
            3328, 3335, 3336 -> "dev/sc_fw_update0"
            3329 -> "dev/cd0"
            3330 -> "dev/da0"
            15, 782, 783 -> "test"
            769, 770 -> "update"
            else -> null
        }
    }
}
