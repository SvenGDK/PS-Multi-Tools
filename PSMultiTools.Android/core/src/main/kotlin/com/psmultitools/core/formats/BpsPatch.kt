package com.psmultitools.core.formats

import com.psmultitools.core.io.Counts
import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.RandomTarget
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.u32le
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import java.io.OutputStream
import java.util.zip.CRC32
import java.util.zip.CheckedOutputStream

/**
 * A BPS patch (format BPS1): the difference between two files with checksums of both and of the patch itself. All files are read in small parts, so they can
 * have up to 1 GB.
 */
class BpsPatch private constructor(private val open: () -> RandomSource) {
    val sourceSize: Long
    val targetSize: Long

    /** CRC-32 of the file the patch was made for. */
    val sourceCrc: Long
    val targetCrc: Long

    /** Free text of the creator, normally empty. */
    val metadata: String

    private val actions: Long

    init {
        open().use { patch ->
            if (patch.size < 4 + 3 + FOOTER_SIZE || !patch.readAt(0, 4).hasAt(0, "BPS1")) throw FormatException(t("This is not a BPS patch."))
            val footer = patch.readAt(patch.size - FOOTER_SIZE, FOOTER_SIZE)
            if (crcOf(patch, patch.size - 4) != footer.u32le(8)) throw FormatException(t("The patch file is damaged. Its checksum is wrong."))
            val reader = Reader(patch, 4)
            val source = reader.number()
            val target = reader.number()
            val text = reader.number()
            if (text > reader.end - reader.position || text > MAX_TEXT) throw FormatException(t("The patch file is damaged. Its header is invalid."))
            if (source > MAX_SIZE || target > MAX_SIZE) throw UserException(t("The patch is made for files over 1 GB, which cannot be patched here."))
            sourceSize = source
            targetSize = target
            metadata = String(patch.readAt(reader.position, text.toInt()), Charsets.UTF_8)
            actions = reader.position + text
            sourceCrc = footer.u32le(0)
            targetCrc = footer.u32le(4)
        }
    }

    /** True when the patch was made for this file. */
    fun fits(source: RandomSource, operation: Operation = Operation()): Boolean = source.size == sourceSize && crcOf(source, source.size, operation) == sourceCrc

    /** Applies the patch. Stops when the file is not the one the patch was made for. When this fails, the target is incomplete. */
    fun apply(source: RandomSource, target: RandomTarget, operation: Operation) {
        val crc = crcOf(source, source.size, operation)
        if (source.size != sourceSize || crc != sourceCrc) {
            throw UserException(
                Texts.sentences(
                    t("The patch is made for another file."), if (source.size == targetSize && crc == targetCrc) t("It is already patched.") else null,
                    t("Needed: {0} with CRC-32 {1}. Chosen: {2} with CRC-32 {3}.", Counts.bytes(sourceSize), crcText(sourceCrc), Counts.bytes(source.size), crcText(crc)),
                ),
            )
        }

        open().use { patch ->
            val reader = Reader(patch, actions)
            val original = PagedBytes(source)
            val output = Output(target)
            var sourceOffset = 0L
            var targetOffset = 0L
            while (reader.position < reader.end) {
                val action = reader.number()
                val count = (action shr 2) + 1
                if (count > targetSize - output.written) throw damaged()
                when ((action and 3).toInt()) {
                    0 -> {
                        if (output.written + count > source.size) throw damaged()
                        original.forEachPiece(output.written, count, output::add)
                    }
                    1 -> {
                        if (count > reader.end - reader.position) throw damaged()
                        reader.copy(count, output::add)
                    }
                    2 -> {
                        sourceOffset += reader.signed()
                        if (sourceOffset < 0 || sourceOffset + count > source.size) throw damaged()
                        original.forEachPiece(sourceOffset, count, output::add)
                        sourceOffset += count
                    }
                    else -> {
                        targetOffset += reader.signed()
                        if (targetOffset < 0 || targetOffset >= output.written) throw damaged()
                        output.repeat(targetOffset, count)
                        targetOffset += count
                    }
                }
                operation.report(output.written, targetSize)
            }
            output.finish()
            if (output.written != targetSize || output.crc.value != targetCrc) throw FormatException(t("The patched file has a wrong checksum. The patch is damaged."))
        }
    }

    /** Applies the patch to data in memory. */
    fun apply(source: ByteArray, operation: Operation = Operation()): ByteArray {
        val target = MemoryTarget()
        apply(MemorySource(source), target, operation)
        return target.toByteArray()
    }

    /** Reads numbers and data one after the other. */
    private class Reader(private val patch: RandomSource, var position: Long) {
        val end = patch.size - FOOTER_SIZE
        private val buffer = ByteArray(1 shl 16)
        private var start = 0L
        private var filled = 0

        private fun next(): Int {
            if (position >= end) throw damaged()
            if (position < start || position >= start + filled) fill()
            return buffer[(position++ - start).toInt()].toInt()
        }

        private fun fill() {
            start = position
            filled = patch.read(position, buffer)
            if (filled <= 0) throw damaged()
        }

        fun number(): Long {
            var value = 0L
            var shift = 1L
            while (true) {
                if (shift > 1L shl 42) throw damaged()
                val next = next()
                value += (next and 0x7F) * shift
                if (next and 0x80 != 0) return value
                shift = shift shl 7
                value += shift
            }
        }

        fun signed(): Long {
            val value = number()
            return if (value and 1 != 0L) -(value shr 1) else value shr 1
        }

        inline fun copy(count: Long, action: (ByteArray, Int, Int) -> Unit) {
            var left = count
            while (left > 0) {
                if (position < start || position >= start + filled) fill()
                val inside = (position - start).toInt()
                val part = minOf(left, (filled - inside).toLong()).toInt()
                action(buffer, inside, part)
                position += part
                left -= part
            }
        }
    }

    /** The new file. Finished pages are written at once, and older ones are read again when the patch needs them. */
    private class Output(private val target: RandomTarget) {
        private val page = ByteArray(PagedBytes.PAGE_SIZE)
        private val pattern = ByteArray(2 * PagedBytes.PAGE_SIZE)
        private val before = PagedBytes(target)
        val crc = CRC32()
        var written = 0L
            private set

        fun add(data: ByteArray, offset: Int, count: Int) {
            var from = offset
            var left = count
            while (left > 0) {
                val inside = written.toInt() and PagedBytes.MASK
                val part = minOf(left, page.size - inside)
                System.arraycopy(data, from, page, inside, part)
                written += part
                from += part
                left -= part
                if (inside + part == page.size) flush(page.size)
            }
        }

        private fun flush(count: Int) {
            crc.update(page, 0, count)
            target.write(written - count, page, 0, count)
        }

        fun finish() {
            val rest = written.toInt() and PagedBytes.MASK
            if (rest > 0) flush(rest)
        }

        /** Copies a part of the new file. The part can go on into what this call writes: a short pattern repeats itself. */
        fun repeat(position: Long, count: Long) {
            val distance = written - position
            if (distance >= count || distance > pattern.size) {
                var at = position
                var left = count
                while (left > 0) {
                    val part = minOf(left, distance, pattern.size.toLong()).toInt()
                    read(at, part)
                    add(pattern, 0, part)
                    at += part
                    left -= part
                }
                return
            }
            var filled = distance.toInt()
            read(position, filled)
            // Whole patterns, as many as fit and are needed.
            val size = minOf(count, (pattern.size / filled * filled).toLong()).toInt()
            while (filled < size) {
                val part = minOf(filled, size - filled)
                System.arraycopy(pattern, 0, pattern, filled, part)
                filled += part
            }
            var left = count
            while (left > 0) {
                val part = minOf(left, size.toLong()).toInt()
                add(pattern, 0, part)
                left -= part
            }
        }

        /** Puts a part of the new file into [pattern]. Its end can still be in memory only. */
        private fun read(position: Long, count: Int) {
            val stored = written and PagedBytes.MASK.toLong().inv()
            var filled = 0
            if (position < stored) {
                before.forEachPiece(position, minOf(count.toLong(), stored - position)) { data, offset, part ->
                    System.arraycopy(data, offset, pattern, filled, part)
                    filled += part
                }
            }
            if (filled < count) System.arraycopy(page, (position + filled - stored).toInt(), pattern, filled, count - filled)
        }
    }

    companion object {
        /** Files up to 1 GB can be patched. */
        const val MAX_SIZE = 1L shl 30

        private const val FOOTER_SIZE = 12
        private const val MAX_TEXT = 1L shl 24
        private const val MIN_MATCH = 8
        private const val TABLE_BITS = 18

        /** Reads a patch and checks its own checksum. */
        fun open(file: StorageFile): BpsPatch {
            if (file.size > MAX_SIZE) throw UserException(t("{0} is larger than 1 GB.", file.name))
            return BpsPatch(file::open)
        }

        fun parse(data: ByteArray): BpsPatch = BpsPatch { MemorySource(data) }

        /** A CRC-32 as eight signs. */
        fun crcText(crc: Long): String = crc.toString(16).uppercase().padStart(8, '0')

        private fun damaged() = FormatException(t("The patch file is damaged. It points outside of the files."))

        internal fun crcOf(source: RandomSource, count: Long, operation: Operation = Operation()): Long {
            val crc = CRC32()
            val buffer = ByteArray(minOf(count, 1L shl 18).toInt().coerceAtLeast(1))
            var position = 0L
            while (position < count) {
                operation.throwIfCancelled()
                val read = source.read(position, buffer, 0, minOf(count - position, buffer.size.toLong()).toInt())
                if (read <= 0) throw java.io.EOFException()
                crc.update(buffer, 0, read)
                position += read
            }
            return crc.value
        }

        /** Creates a patch that turns one file into another. */
        fun create(source: RandomSource, target: RandomSource, output: OutputStream, operation: Operation, metadata: String = "") {
            for (file in arrayOf(source, target)) if (file.size > MAX_SIZE) throw UserException(t("The file is too large."))
            Creator(source, target, CheckedOutputStream(output, CRC32()), operation).write(metadata)
        }

        fun create(source: ByteArray, target: ByteArray, metadata: String = ""): ByteArray =
            java.io.ByteArrayOutputStream().also { create(MemorySource(source), MemorySource(target), it, Operation(), metadata) }.toByteArray()
    }

    /** The last place of every sequence of eight bytes, found by a hash. The bytes themselves are kept as well, because looking them up in a large file is slow. */
    private class Places {
        val positions = IntArray(1 shl TABLE_BITS) { -1 }
        val values = LongArray(1 shl TABLE_BITS)

        fun put(value: Long, position: Long) {
            val key = keyOf(value)
            positions[key] = position.toInt()
            values[key] = value
        }

        fun keyOf(value: Long): Int = ((value * -0x61C8864680B583EBL) ushr (64 - TABLE_BITS)).toInt()
    }

    private class Creator(private val sourceFile: RandomSource, private val targetFile: RandomSource, private val output: CheckedOutputStream, private val operation: Operation) {
        private val source = PagedBytes(sourceFile)
        private val target = PagedBytes(targetFile)

        fun write(metadata: String) {
            output.write("BPS1".toByteArray())
            writeNumber(source.size)
            writeNumber(target.size)
            val text = metadata.toByteArray()
            writeNumber(text.size.toLong())
            output.write(text)
            writeActions()
            val number = ByteArray(4)
            for (file in arrayOf(sourceFile, targetFile)) {
                number.putI32le(0, crcOf(file, file.size, operation).toInt())
                output.write(number)
            }
            number.putI32le(0, output.checksum.value.toInt())
            output.write(number)
        }

        private fun writeActions() {
            val inSource = Places()
            val inTarget = Places()
            for (i in 0..source.size - MIN_MATCH) {
                if (i and 0xFFFF == 0L) operation.throwIfCancelled()
                inSource.put(source.long(i), i)
            }

            var position = 0L
            var literal = 0L
            var hashed = 0L
            var reported = 0L
            var sourceOffset = 0L
            var targetOffset = 0L
            while (position < target.size) {
                if (position - reported >= 1 shl 16) {
                    operation.report(position, target.size)
                    reported = position
                }
                // Unchanged data at the same position needs no address, so it is taken first.
                var length = if (position < source.size) commonLength(position, source, position, 0) else 0L
                var kind = 0
                var from = 0L
                if (length < 32 && position + MIN_MATCH <= target.size) {
                    while (hashed < position) inTarget.put(target.long(hashed), hashed++)
                    val value = target.long(position)
                    val key = inSource.keyOf(value)
                    val best = match(value, inSource, key, source, position)
                    if (best > length + 4) {
                        length = best
                        kind = 2
                        from = inSource.positions[key].toLong()
                    }
                    val nearer = match(value, inTarget, key, target, position)
                    if (nearer > length + 4) {
                        length = nearer
                        kind = 3
                        from = inTarget.positions[key].toLong()
                    }
                }
                if (length < (if (kind == 0) 4 else MIN_MATCH) && !(kind == 0 && length > 0 && position + length == target.size)) {
                    position++
                    literal++
                    continue
                }

                flush(position, literal)
                literal = 0
                writeNumber((length - 1 shl 2) or kind.toLong())
                if (kind == 2) {
                    writeSigned(from - sourceOffset)
                    sourceOffset = from + length
                }
                if (kind == 3) {
                    writeSigned(from - targetOffset)
                    targetOffset = from + length
                }
                position += length
            }
            flush(position, literal)
        }

        /** Number of equal bytes at the place in the table. -1 when the table has none. */
        private fun match(value: Long, places: Places, key: Int, file: PagedBytes, position: Long): Long {
            val place = places.positions[key]
            if (place < 0) return -1
            val difference = value xor places.values[key]
            if (difference != 0L) return (java.lang.Long.numberOfTrailingZeros(difference) / 8).toLong()
            return commonLength(position, file, place.toLong(), MIN_MATCH.toLong())
        }

        /** Number of equal bytes from two places on. The first [known] ones were compared already. */
        private fun commonLength(position: Long, file: PagedBytes, place: Long, known: Long): Long {
            val most = minOf(target.size - position, file.size - place)
            var length = known
            while (length < most) {
                val difference = target.long(position + length) xor file.long(place + length)
                if (difference != 0L) return minOf(most, length + java.lang.Long.numberOfTrailingZeros(difference) / 8)
                length += 8
            }
            return most
        }

        /** Writes the bytes before a position that were found nowhere. */
        private fun flush(position: Long, literal: Long) {
            if (literal == 0L) return
            writeNumber((literal - 1 shl 2) or 1)
            target.forEachPiece(position - literal, literal, output::write)
        }

        private fun writeNumber(value: Long) {
            var left = value
            while (true) {
                val part = (left and 0x7F).toInt()
                left = left shr 7
                if (left == 0L) {
                    output.write(part or 0x80)
                    return
                }
                output.write(part)
                left--
            }
        }

        private fun writeSigned(value: Long) = writeNumber((Math.abs(value) shl 1) or (if (value < 0) 1L else 0L))
    }
}

/** Data in memory that grows while it is written. */
internal class MemoryTarget(start: Int = 1 shl 16) : RandomTarget {
    private var data = ByteArray(start)
    private var filled = 0
    override val size: Long get() = filled.toLong()

    override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
        if (position >= filled) return -1
        val part = minOf(count.toLong(), filled - position).toInt()
        System.arraycopy(data, position.toInt(), buffer, offset, part)
        return part
    }

    override fun write(position: Long, buffer: ByteArray, offset: Int, count: Int) {
        val end = Math.toIntExact(position + count)
        if (end > data.size) data = data.copyOf(maxOf(end, minOf(data.size * 2L, Int.MAX_VALUE - 16L).toInt()))
        System.arraycopy(buffer, offset, data, position.toInt(), count)
        filled = maxOf(filled, end)
    }

    override fun truncate(size: Long) {
        if (size > data.size) data = data.copyOf(Math.toIntExact(size))
        if (size < filled) data.fill(0, size.toInt(), filled)
        filled = size.toInt()
    }

    fun toByteArray(): ByteArray = data.copyOf(filled)
}
