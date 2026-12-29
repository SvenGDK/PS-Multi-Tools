// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.builder

import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.asInputStream
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.i64be
import com.psmultitools.core.io.i64le
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.putI64be
import com.psmultitools.core.io.putI64le
import com.psmultitools.core.io.putU16le
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.readFully
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.u16le
import com.psmultitools.core.io.u32le
import com.psmultitools.core.io.u8
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import java.security.MessageDigest

/**
 * A fake-signed program (SELF) in the form of the publishing tools, which kstuff accepts too. It is put together while it is read, so a large program is never
 * complete in memory. All values are little-endian:
 *
 *     header     32 bytes  magic, version 16, mode 1, 1 = little-endian, attributes 0x12; type 0x10000101 (4 bytes);
 *                          size of everything up to the metadata (2), size of the metadata (2), size of the file
 *                          without the version data (8), number of entries (2), flags 0x32 (2), 0 (4)
 *     entries    32 each   flags, place, size and size in memory, 8 bytes each. Two for every segment: one for its
 *                          digests, one for its data
 *     ELF header 64 bytes  followed by the program headers, both as in the ELF file. Filled up to 16 bytes
 *     extended   64 bytes  authority id, program type (1 = fake-signed), versions of the application and the
 *                          firmware, SHA-256 of the ELF file
 *     control    48 bytes  3, then zeros
 *     metadata             96 bytes for each entry and 432 bytes more
 *     segments             32 bytes for the digest of every 16 KiB, then the data. Each one starts at a multiple of 16
 *     version              the version data of the ELF file, directly behind the last segment
 *
 * Metadata and digests are zero. kstuff copies the blocks of a program with the type 1 without checking them. It gives a program rights that depend on its ELF
 * header: the type 0xFE18 is a library, and an ABI version below 2 is a PS4 program. The metadata can hold other rights behind 80 bytes for each entry and 80
 * bytes more: the number 0x88 (8 bytes) and 0x88 bytes.
 *
 * Older tools wrote other forms: the magic 1D3D154F, the type 0x101 without the mark of a PS5 title, a shorter signature, or no version data. Such programs
 * start from a folder, but not from a package. [renew] brings them into the form above.
 */
internal class SignedProgram private constructor(private val pieces: List<Piece>, val size: Long) {
    /** A part of the signed program: bytes of the original one from [offset] on, or [data]. Everything between the pieces is zero. */
    private class Piece(val place: Long, val size: Long, val offset: Long, val data: ByteArray?)

    /** The content of a segment or of the version data, see [Piece]. */
    private class Content(val header: Int, val size: Long, val offset: Long, val data: ByteArray? = null)

    /** Values of the extended information. Without an authority id the program gets the usual one for its type. */
    private class Identity(val authorityId: Long?, val appVersion: Long, val firmwareVersion: Long, val digest: ByteArray)

    /** Opens the signed program. [program] is the original one, and it is closed together with it. */
    fun open(program: RandomSource): RandomSource = Reader(program)

    private inner class Reader(private val program: RandomSource) : RandomSource {
        override val size get() = this@SignedProgram.size

        override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
            if (position >= size) return -1
            val end = minOf(position + count, size)
            buffer.fill(0, offset, offset + (end - position).toInt())
            for (piece in pieces) {
                val from = maxOf(position, piece.place)
                val part = (minOf(end, piece.place + piece.size) - from).toInt()
                if (part <= 0) continue
                val at = offset + (from - position).toInt()
                val inside = (from - piece.place)
                if (piece.data != null) System.arraycopy(piece.data, inside.toInt(), buffer, at, part) else program.readFully(piece.offset + inside, buffer, at, part)
            }
            return (end - position).toInt()
        }

        override fun close() = program.close()
    }

    companion object {
        /** The first bytes that always have the header with the program headers. */
        const val HEADER_WINDOW = 0x10000
        const val ELF_HEADER_SIZE = 0x40

        private const val MAGIC = 0xEEF51454L

        /** The magic of the older form. Everything behind it is the same. Many fake-signed programs have it, and a console starts them too. */
        private const val OLDER_MAGIC = 0x1D3D154FL
        private const val PROGRAM_TYPE = 0x10000101L

        /** The type in the extended information of a fake-signed program. */
        private const val FAKE_PROGRAM = 1L

        private const val HEADER_SIZE = 0x20
        private const val ENTRY_SIZE = 0x20
        private const val PROGRAM_HEADER_SIZE = 0x38
        private const val EXTENDED_SIZE = 0x40
        private const val CONTROL_SIZE = 0x30
        private const val META_ENTRY_SIZE = 0x60
        private const val META_BASE_SIZE = 0x1B0
        private const val RIGHTS_SIZE = 0x88
        private const val DIGEST_SIZE = 0x20L
        private const val BLOCK_SIZE = 0x4000L

        private const val PROGRAM_AUTHORITY = 0x4100000000000001
        private const val LIBRARY_AUTHORITY = 0x4100000000000002

        /** The usual ids of other tools and of this one. They are replaced. Others were chosen for a reason. */
        private val usualAuthorities = longArrayOf(0x3100000000000001, 0x3100000000000002, PROGRAM_AUTHORITY, LIBRARY_AUTHORITY)

        // A program header becomes a segment of a signed program when it has content and one of these types.
        private const val LOAD = 0x00000001L
        private const val MODULE_DATA = 0x61000000L
        private const val RELRO = 0x61000010L
        private const val COMMENT = 0x6FFFFF00L
        private const val VERSION = 0x6FFFFF01L

        // Flags of the entries.
        private const val ENCRYPTED = 0x2L
        private const val PACKED = 0x8L
        private const val IN_BLOCKS = 0x800L

        // Types of ELF files.
        private const val EXECUTABLE = 2
        private val libraries = intArrayOf(3, 0xFE0C, 0xFE18)

        // An ELF file with a program for the graphics processor is data of the application.
        private const val GRAPHICS_PROCESSOR = 0xE0

        // One record of the version data for each library that is a part of the program: 0 (2 bytes), size of the rest (2), 8 (1), the name with a colon behind it,
        // and twice the version of the SDK (8 bytes, big-endian).
        private const val RECORD_HEADER = 5
        private const val SDK_VERSION_SIZE = 8

        fun isElf(start: ByteArray, offset: Int = 0) = start.size - offset >= ELF_HEADER_SIZE && start.hasAt(offset, "\u007FELF")

        /** True for a signed program in the newer or the older form. */
        fun isSigned(start: ByteArray) = start.size >= HEADER_SIZE && start.u32le(0).let { it == MAGIC || it == OLDER_MAGIC }

        /** True for a file that is stored as it is in the image. The console reads the blocks of signed programs directly. */
        fun isModule(start: ByteArray) = start.size >= 4 && start.u32le(0) == MAGIC

        /** True for an ELF file with a program for the graphics processor. It is never signed. */
        fun isGraphicsProgram(start: ByteArray) = isElf(start) && start.u16le(0x10) == EXECUTABLE && start.u16le(0x12) == GRAPHICS_PROCESSOR

        /** True for a fake-signed program for the PS5 with the form of the publishing tools. [start] has its first [HEADER_WINDOW] bytes. */
        fun hasPackageForm(start: ByteArray): Boolean {
            if (start.size < HEADER_SIZE || start.u32le(0) != MAGIC || start.u8(4) != 0x10 || start.u32le(8) != PROGRAM_TYPE) return false
            val entries = start.u16le(0x18)
            val elf = HEADER_SIZE + entries * ENTRY_SIZE
            // kstuff gives a program the rights of a PS4 program when its ABI version is below 2.
            return start.u16le(0x0E) == metaSize(entries) && elf + ELF_HEADER_SIZE <= start.size && start.u8(elf + 8) >= 2
        }

        /**
         * Signs a decrypted program.
         * @param versionData Version data for a program that has none, see [createVersion].
         */
        fun sign(program: RandomSource, versionData: ByteArray?, operation: Operation): SignedProgram {
            val start = program.readUpTo(0, ELF_HEADER_SIZE)
            if (!isElf(start)) throw FormatException(t(mark("LibProsperoPkg", "This is not an ELF file.")))
            if (start.u8(4) != 2 || start.u8(5) != 1) {
                throw FormatException(t(mark("LibProsperoPkg", "This ELF file is not for the PS5. Its programs have 64 bits and are little-endian.")))
            }
            correctHeader(start)
            val size = start.u16le(0x36)
            if (size != PROGRAM_HEADER_SIZE) {
                throw FormatException(t(mark("LibProsperoPkg", "The ELF file is damaged. Its program headers have {0} instead of {1} bytes."), size, PROGRAM_HEADER_SIZE))
            }
            val table = start.i64le(0x20)
            if (table != ELF_HEADER_SIZE.toLong()) {
                throw FormatException(
                    t(mark("LibProsperoPkg", "The program headers of the ELF file have to be at 0x{0}. They are at 0x{1}."), "40", java.lang.Long.toHexString(table).uppercase()),
                )
            }
            val headers = ELF_HEADER_SIZE + start.u16le(0x38) * PROGRAM_HEADER_SIZE
            if (headers > program.size) throw FormatException(t(mark("LibProsperoPkg", "The ELF file is not complete.")))
            val elf = program.readAt(0, headers)
            start.copyInto(elf)

            val segments = ArrayList<Content>()
            var version: Content? = null
            for (i in 0 until start.u16le(0x38)) {
                val header = ELF_HEADER_SIZE + i * PROGRAM_HEADER_SIZE
                val type = elf.u32le(header)
                val offset = elf.i64le(header + 0x08)
                val length = elf.i64le(header + 0x20)
                if (length == 0L || (type != LOAD && type != MODULE_DATA && type != RELRO && type != COMMENT && type != VERSION)) continue
                if (!isInside(offset, length, program.size)) {
                    // Programs from the memory of a console often end in front of their version. They start without it.
                    if (type == VERSION || type == COMMENT) continue
                    throw FormatException(t(mark("LibProsperoPkg", "The ELF file is damaged. Segment {0} goes beyond its end."), i))
                }
                if (type == VERSION) version = Content(i, length, offset) else segments += Content(i, length, offset)
            }
            return create(elf, segments, version ?: contentOf(versionData), null) { Identity(null, 0, 0, digestOf(program, elf, operation)) }
        }

        /**
         * Brings a program that another tool has fake-signed into the form of this app. Its code, version and rights stay the same.
         * @param versionData Version data for a program that has none, see [createVersion].
         * @return Null when the program is not fake-signed or already has this form.
         */
        fun renew(program: RandomSource, versionData: ByteArray?, operation: Operation): SignedProgram? {
            // The sizes of the header and of the metadata have 16 bits.
            val start = program.readUpTo(0, 2 * HEADER_WINDOW)
            if (!isSigned(start)) return null
            val entries = start.u16le(0x18)
            val headerSize = start.u16le(0x0C)
            val elfStart = HEADER_SIZE + entries * ENTRY_SIZE
            if (elfStart > program.size) throw FormatException(t(mark("LibProsperoPkg", "The table of the segments is damaged.")))
            if (headerSize > program.size) throw FormatException(t(mark("LibProsperoPkg", "The program is not complete.")))
            if (elfStart + ELF_HEADER_SIZE > headerSize || !isElf(start, elfStart)) return null
            val count = start.u16le(elfStart + 0x38)
            val elfEnd = elfStart + ELF_HEADER_SIZE + count * PROGRAM_HEADER_SIZE
            val extended = align(elfEnd.toLong()).toInt()
            if (extended + EXTENDED_SIZE > headerSize || start.i64le(extended + 0x08) != FAKE_PROGRAM) return null
            val flags = LongArray(entries) { start.i64le(HEADER_SIZE + it * ENTRY_SIZE) }
            if (flags.any { it and (ENCRYPTED or PACKED) != 0L }) return null

            val segments = ArrayList<Content>()
            var end = 0L
            for (i in 0 until entries) {
                if (flags[i] and IN_BLOCKS == 0L) continue
                val number = (flags[i] ushr 20).toInt() and 0xFFFF
                val offset = start.i64le(HEADER_SIZE + i * ENTRY_SIZE + 0x08)
                val size = start.i64le(HEADER_SIZE + i * ENTRY_SIZE + 0x10)
                if (!isInside(offset, size, program.size)) {
                    if (number < count && start.u32le(elfStart + ELF_HEADER_SIZE + number * PROGRAM_HEADER_SIZE) == COMMENT) continue
                    throw FormatException(t(mark("LibProsperoPkg", "The signed program is damaged. Segment {0} goes beyond its end."), number))
                }
                segments += Content(number, size, offset)
                end = maxOf(end, offset + size)
            }
            if (segments.isEmpty()) return null

            val version = findVersion(program, end)?.let { Content(0, program.size - it, it) }
            val rights = headerSize + placeOfRights(entries)
            val metaEnd = headerSize + start.u16le(0x0E)
            val hasRights = rights + 8 + RIGHTS_SIZE <= minOf(start.size, metaEnd) && start.i64le(rights) == RIGHTS_SIZE.toLong()

            val authority = start.i64le(extended)
            val identity = Identity(
                authority.takeUnless { it in usualAuthorities }, start.i64le(extended + 0x10), start.i64le(extended + 0x18), start.copyOfRange(extended + 0x20, extended + 0x40),
            )
            val elf = start.copyOfRange(elfStart, elfEnd)
            correctHeader(elf)
            val result = create(elf, segments, version ?: contentOf(versionData), if (hasRights) start.copyOfRange(rights + 8, rights + 8 + RIGHTS_SIZE) else null) { identity }
            return if (result.isSameAs(program, operation)) null else result
        }

        /**
         * Corrects an ELF header for a console: a header without a processor gets x86-64, the system becomes FreeBSD, an ABI version below 2 becomes 2, and a missing
         * type becomes a program. Without it kstuff treats the program as one for the PS4. Other values are kept.
         */
        private fun correctHeader(elf: ByteArray) {
            if (elf.u8(4) != 2) throw FormatException(t(mark("LibProsperoPkg", "This ELF file is not for the PS5. Its programs have 64 bits.")))
            if (elf.u8(5) != 1) throw FormatException(t(mark("LibProsperoPkg", "This ELF file is not for the PS5. Its programs are little-endian.")))
            val machine = elf.u16le(0x12)
            if (machine != 0 && machine != 0x3E) {
                throw FormatException(
                    t(mark("LibProsperoPkg", "The program is for another processor (machine 0x{0}). A console needs x86-64."), machine.toString(16).uppercase().padStart(4, '0')),
                )
            }
            elf.putU16le(0x12, 0x3E)
            if (elf.u8(7) == 0 || elf.u8(7) == 3) elf[7] = 9
            if (elf.u8(8) < 2) elf[8] = 2
            if (elf.u16le(0x10) == 0) elf.putU16le(0x10, EXECUTABLE)
        }

        private fun contentOf(data: ByteArray?) = data?.let { Content(0, it.size.toLong(), 0, it) }

        private fun isInside(offset: Long, size: Long, end: Long) = offset >= 0 && size >= 0 && offset <= end && size <= end - offset

        private inline fun create(elf: ByteArray, segments: List<Content>, version: Content?, rights: ByteArray?, identify: () -> Identity): SignedProgram {
            if (segments.isEmpty()) throw FormatException(t(mark("LibProsperoPkg", "The program has no segments with content.")))
            val entries = segments.size * 2
            val elfStart = HEADER_SIZE + entries * ENTRY_SIZE
            val extended = align(elfStart.toLong() + elf.size).toInt()
            val headerSize = extended + EXTENDED_SIZE + CONTROL_SIZE
            val metaSize = metaSize(entries)
            if (headerSize > 0xFFFF || metaSize > 0xFFFF) throw FormatException(t(mark("LibProsperoPkg", "The program has too many segments ({0})."), segments.size))

            val header = ByteArray(headerSize + metaSize)
            val pieces = ArrayList<Piece>()
            pieces += Piece(0, header.size.toLong(), 0, header)
            var end = header.size.toLong()
            segments.forEachIndexed { i, segment ->
                // The digests have the number of the entry with the data, the data has the one of its program header.
                val digests = align(end)
                val digestsSize = (segment.size + BLOCK_SIZE - 1) / BLOCK_SIZE * DIGEST_SIZE
                val data = digests + digestsSize
                putEntry(header, i * 2, ((i * 2 + 1).toLong() shl 20) or 0x10004, digests, digestsSize)
                putEntry(header, i * 2 + 1, (segment.header.toLong() shl 20) or 0x2804, data, segment.size)
                pieces += Piece(data, segment.size, segment.offset, null)
                end = data + segment.size
                if (end > Int.MAX_VALUE) throw FormatException(t(mark("LibProsperoPkg", "The program is too large.")))
            }
            if (version != null) pieces += Piece(end, version.size, version.offset, version.data)
            val size = end + (version?.size ?: 0)
            if (size > Int.MAX_VALUE) throw FormatException(t(mark("LibProsperoPkg", "The program is too large.")))

            header.putI32le(0x00, MAGIC.toInt())
            header[0x04] = 0x10
            header[0x05] = 1
            header[0x06] = 1
            header[0x07] = 0x12
            header.putI32le(0x08, PROGRAM_TYPE.toInt())
            header.putU16le(0x0C, headerSize)
            header.putU16le(0x0E, metaSize)
            header.putI64le(0x10, end)
            header.putU16le(0x18, entries)
            header.putU16le(0x1A, 0x32)
            elf.copyInto(header, elfStart)
            val identity = identify()
            header.putI64le(extended, identity.authorityId ?: if (elf.u16le(0x10) in libraries) LIBRARY_AUTHORITY else PROGRAM_AUTHORITY)
            header.putI64le(extended + 0x08, FAKE_PROGRAM)
            header.putI64le(extended + 0x10, identity.appVersion)
            header.putI64le(extended + 0x18, identity.firmwareVersion)
            identity.digest.copyInto(header, extended + 0x20)
            header.putI64le(extended + EXTENDED_SIZE, 3)
            if (rights != null) {
                val place = headerSize + placeOfRights(entries)
                header.putI64le(place, RIGHTS_SIZE.toLong())
                rights.copyInto(header, place + 8)
            }
            return SignedProgram(pieces, size)
        }

        private fun putEntry(header: ByteArray, number: Int, flags: Long, place: Long, size: Long) {
            val at = HEADER_SIZE + number * ENTRY_SIZE
            header.putI64le(at, flags)
            header.putI64le(at + 0x08, place)
            header.putI64le(at + 0x10, size)
            header.putI64le(at + 0x18, size)
        }

        private fun metaSize(entries: Int) = entries * META_ENTRY_SIZE + META_BASE_SIZE

        /** The place in the metadata where kstuff looks for rights. */
        private fun placeOfRights(entries: Int) = (entries + 1) * 0x50

        private fun align(value: Long) = value + 15 and 15L.inv()

        /** SHA-256 of the ELF file with its corrected header. */
        private fun digestOf(program: RandomSource, elf: ByteArray, operation: Operation): ByteArray {
            val digest = MessageDigest.getInstance("SHA-256")
            digest.update(elf)
            forEachPart(program, elf.size.toLong(), operation) { buffer, count -> digest.update(buffer, 0, count) }
            return digest.digest()
        }

        private inline fun forEachPart(source: RandomSource, start: Long, operation: Operation, use: (ByteArray, Int) -> Unit) {
            val buffer = ByteArray(minOf(1L shl 20, maxOf(1, source.size - start)).toInt())
            var position = start
            while (position < source.size) {
                operation.throwIfCancelled()
                val count = minOf(buffer.size.toLong(), source.size - position).toInt()
                source.readFully(position, buffer, 0, count)
                use(buffer, count)
                position += count
            }
        }

        // ---- Version data ----

        /** Reads the version of the SDK that a program was made with. Returns null when the program does not have it. */
        fun findSdkVersion(program: RandomSource): Long? {
            val start = program.readUpTo(0, ELF_HEADER_SIZE)
            if (isElf(start)) {
                val table = start.u16le(0x38) * PROGRAM_HEADER_SIZE
                if (start.u8(4) != 2 || start.i64le(0x20) != ELF_HEADER_SIZE.toLong() || ELF_HEADER_SIZE + table > program.size) return null
                val headers = program.readAt(ELF_HEADER_SIZE.toLong(), table)
                for (header in headers.indices step PROGRAM_HEADER_SIZE) {
                    val offset = headers.i64le(header + 0x08)
                    val size = headers.i64le(header + 0x20)
                    if (headers.u32le(header) == VERSION && isInside(offset, size, program.size)) return readVersion(program, offset, offset + size)
                }
                return null
            }
            val table = if (isSigned(start)) start.u16le(0x18) * ENTRY_SIZE else return null
            if (HEADER_SIZE + table > program.size || start.u16le(0x0C) > program.size) return null
            val entries = program.readAt(HEADER_SIZE.toLong(), table)
            var end = 0L
            for (entry in entries.indices step ENTRY_SIZE) {
                if (entries.i64le(entry) and IN_BLOCKS == 0L) continue
                val last = entries.i64le(entry + 0x08) + entries.i64le(entry + 0x10)
                // Damaged values can be larger than any file.
                if (last < 0 || last > program.size) return null
                end = maxOf(end, last)
            }
            return if (end == 0L) null else findVersion(program, end)?.let { readVersion(program, it, program.size) }
        }

        /** The place of the version data behind the segments. Some tools fill the last segment up to 16 bytes in the header, but write the version directly behind it. */
        private fun findVersion(program: RandomSource, end: Long) = longArrayOf(end, align(end)).firstOrNull { readVersion(program, it, program.size) != null }

        /** Returns the highest version of the SDK in version data, or null when it is something else. */
        private fun readVersion(source: RandomSource, start: Long, end: Long): Long? {
            if (start >= end) return null
            var highest: ULong? = null
            var position = start
            source.asInputStream(start).buffered().use { input ->
                val header = ByteArray(RECORD_HEADER)
                while (position < end) {
                    if (end - position < RECORD_HEADER || input.readNBytesInto(header) < RECORD_HEADER) return null
                    if (header[0] != 0.toByte() || header[1] != 0.toByte() || header[4] != 8.toByte()) return null
                    val rest = ByteArray(maxOf(0, header.u16le(2) - 1))
                    val name = rest.size - 2 * SDK_VERSION_SIZE
                    if (name < 1 || rest.size > end - position - RECORD_HEADER || input.readNBytesInto(rest) < rest.size || rest[name - 1] != ':'.code.toByte()) return null
                    val version = rest.i64be(name)
                    if (version != rest.i64be(name + SDK_VERSION_SIZE)) return null
                    highest = maxOf(highest ?: 0u, version.toULong())
                    position += RECORD_HEADER + rest.size
                }
            }
            return highest?.toLong()
        }

        private fun java.io.InputStream.readNBytesInto(target: ByteArray): Int {
            var done = 0
            while (done < target.size) {
                val read = read(target, done, target.size - done)
                if (read <= 0) break
                done += read
            }
            return done
        }

        /** Makes version data for a program without its own. [name] is the name of the program without its ending. */
        fun createVersion(name: String, sdkVersion: Long): ByteArray {
            val text = "$name:".toByteArray(Charsets.US_ASCII)
            val data = ByteArray(RECORD_HEADER + text.size + 2 * SDK_VERSION_SIZE)
            data.putU16le(2, data.size - 4)
            data[4] = 8
            text.copyInto(data, RECORD_HEADER)
            data.putI64be(RECORD_HEADER + text.size, sdkVersion)
            data.putI64be(RECORD_HEADER + text.size + SDK_VERSION_SIZE, sdkVersion)
            return data
        }
    }

    /** True when the program already is as this one. */
    private fun isSameAs(program: RandomSource, operation: Operation): Boolean {
        if (size != program.size) return false
        val own = open(program)
        val mine = ByteArray(minOf(1L shl 20, size).toInt())
        val other = ByteArray(mine.size)
        for (position in 0 until size step mine.size.toLong()) {
            operation.throwIfCancelled()
            val count = minOf(mine.size.toLong(), size - position).toInt()
            own.readFully(position, mine, 0, count)
            program.readFully(position, other, 0, count)
            for (i in 0 until count) if (mine[i] != other[i]) return false
        }
        return true
    }
}
