// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.ps5

import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.asInputStream
import com.psmultitools.core.io.copyTo
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.i64le
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.putI64le
import com.psmultitools.core.io.putU16le
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.u16le
import com.psmultitools.core.io.u32le
import com.psmultitools.core.io.u8
import com.psmultitools.core.io.write
import com.psmultitools.core.io.writeZeros
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import java.io.OutputStream
import java.security.MessageDigest

/**
 * Makes fake-signed programs (SELF) from decrypted ELF files. They have the form of the publishing tools, which kstuff accepts too. All values are little-endian:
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
 * Metadata and digests are zero. kstuff copies the blocks of a program with the type 1 without checking them.
 */
object FakeSigner {
    private const val MAGIC = 0xEEF51454.toInt()
    private const val PROGRAM_TYPE = 0x10000101
    private const val HEADER_SIZE = 0x20
    private const val ENTRY_SIZE = 0x20
    private const val EXTENDED_SIZE = 0x40
    private const val CONTROL_SIZE = 0x30
    private const val META_ENTRY_SIZE = 0x60
    private const val META_BASE_SIZE = 0x1B0
    private const val DIGEST_SIZE = 0x20L
    private const val BLOCK_SIZE = 0x4000L
    private const val PROGRAM_AUTHORITY = 0x4100000000000001
    private const val LIBRARY_AUTHORITY = 0x4100000000000002

    private const val ELF_HEADER_SIZE = 0x40
    private const val PROGRAM_HEADER_SIZE = 0x38

    // A program header becomes a segment of a signed program when it has content and one of these types.
    private const val LOAD = 0x00000001L
    private const val MODULE_DATA = 0x61000000L
    private const val RELRO = 0x61000010L
    private const val COMMENT = 0x6FFFFF00L
    private const val VERSION = 0x6FFFFF01L

    // Types of ELF files.
    private const val NO_TYPE = 0
    private const val EXECUTABLE = 2
    private val libraries = setOf(3, 0xFE0C, 0xFE18)

    /** A part of the ELF file. [header] is the number of its program header. */
    private class Segment(val header: Int, val offset: Long, val size: Long) {
        /** One digest for every 16 KiB. */
        val digests: Long get() = (size + BLOCK_SIZE - 1) / BLOCK_SIZE * DIGEST_SIZE
    }

    /** Signs a decrypted program into a new file. An existing file is only replaced by a complete one. */
    fun sign(program: StorageFile, folder: StorageFolder, name: String, operation: Operation): StorageFile =
        program.open().use { source -> folder.write(name) { output -> sign(source, output, operation) } }

    /** Writes the signed form of a decrypted program. */
    fun sign(program: RandomSource, output: OutputStream, operation: Operation) {
        val elf = readHeaders(program)
        val count = elf.u16le(0x38)
        val segments = ArrayList<Segment>()
        var version: Segment? = null
        for (i in 0 until count) {
            val at = ELF_HEADER_SIZE + i * PROGRAM_HEADER_SIZE
            val type = elf.u32le(at)
            val offset = elf.i64le(at + 0x08)
            val size = elf.i64le(at + 0x20)
            if (size == 0L || (type != LOAD && type != MODULE_DATA && type != RELRO && type != COMMENT && type != VERSION)) continue
            if (offset < 0 || size < 0 || offset > program.size || size > program.size - offset) {
                // Programs from the memory of a console often end in front of their version. They start without it.
                if (type == VERSION || type == COMMENT) continue
                throw FormatException(t(mark("LibProsperoPkg", "The ELF file is damaged. Segment {0} goes beyond its end."), i))
            }
            if (type == VERSION) version = Segment(i, offset, size) else segments += Segment(i, offset, size)
        }
        write(program, elf, segments, version, output, operation)
    }

    /** The ELF header with small corrections and the program headers. */
    private fun readHeaders(program: RandomSource): ByteArray {
        val start = program.readUpTo(0, ELF_HEADER_SIZE)
        if (start.size < ELF_HEADER_SIZE || !start.hasAt(0, "\u007FELF")) throw UserException(t(mark("LibProsperoPkg", "This is not an ELF file.")))
        if (start.u8(4) != 2 || start.u8(5) != 1) throw UserException(t(mark("LibProsperoPkg", "This ELF file is not for the PS5. Its programs have 64 bits and are little-endian.")))
        val machine = start.u16le(0x12)
        if (machine != 0 && machine != 0x3E) {
            throw UserException(t(mark("LibProsperoPkg", "The program is for another processor (machine 0x{0}). A console needs x86-64."), machine.toString(16).uppercase().padStart(4, '0')))
        }
        val size = start.u16le(0x36)
        if (size != PROGRAM_HEADER_SIZE) {
            throw FormatException(t(mark("LibProsperoPkg", "The ELF file is damaged. Its program headers have {0} instead of {1} bytes."), size, PROGRAM_HEADER_SIZE))
        }
        val table = start.i64le(0x20)
        if (table != ELF_HEADER_SIZE.toLong()) {
            throw FormatException(t(mark("LibProsperoPkg", "The program headers of the ELF file have to be at 0x{0}. They are at 0x{1}."), "40", java.lang.Long.toHexString(table).uppercase()))
        }
        val all = ELF_HEADER_SIZE + start.u16le(0x38) * PROGRAM_HEADER_SIZE
        if (all > program.size) throw FormatException(t(mark("LibProsperoPkg", "The ELF file is not complete.")))

        val elf = program.readAt(0, all)
        elf.putU16le(0x12, 0x3E)
        // The system is FreeBSD. With an ABI version below 2 kstuff takes the program for one of the PS4.
        if (elf.u8(7) == 0 || elf.u8(7) == 3) elf[7] = 9
        if (elf.u8(8) < 2) elf[8] = 2
        if (elf.u16le(0x10) == NO_TYPE) elf.putU16le(0x10, EXECUTABLE)
        return elf
    }

    private fun write(program: RandomSource, elf: ByteArray, segments: List<Segment>, version: Segment?, output: OutputStream, operation: Operation) {
        if (segments.isEmpty()) throw UserException(t(mark("LibProsperoPkg", "The program has no segments with content.")))
        val entries = segments.size * 2
        val elfStart = HEADER_SIZE + entries * ENTRY_SIZE
        val extended = align((elfStart + elf.size).toLong()).toInt()
        val headerSize = extended + EXTENDED_SIZE + CONTROL_SIZE
        val metaSize = entries * META_ENTRY_SIZE + META_BASE_SIZE
        if (headerSize > 0xFFFF || metaSize > 0xFFFF) throw UserException(t(mark("LibProsperoPkg", "The program has too many segments ({0})."), segments.size))

        val header = ByteArray(headerSize + metaSize)
        var end = header.size.toLong()
        segments.forEachIndexed { i, segment ->
            // The digests have the number of the entry with the data, the data has the one of its program header.
            val digests = align(end)
            val data = digests + segment.digests
            putEntry(header, i * 2, ((i * 2 + 1).toLong() shl 20) or 0x10004, digests, segment.digests)
            putEntry(header, i * 2 + 1, (segment.header.toLong() shl 20) or 0x2804, data, segment.size)
            end = data + segment.size
        }
        if (end + (version?.size ?: 0) > Int.MAX_VALUE) throw UserException(t(mark("LibProsperoPkg", "The program is too large.")))

        header.putI32le(0x00, MAGIC)
        header[0x04] = 0x10
        header[0x05] = 1
        header[0x06] = 1
        header[0x07] = 0x12
        header.putI32le(0x08, PROGRAM_TYPE)
        header.putU16le(0x0C, headerSize)
        header.putU16le(0x0E, metaSize)
        header.putI64le(0x10, end)
        header.putU16le(0x18, entries)
        header.putU16le(0x1A, 0x32)
        System.arraycopy(elf, 0, header, elfStart, elf.size)
        header.putI64le(extended, if (elf.u16le(0x10) in libraries) LIBRARY_AUTHORITY else PROGRAM_AUTHORITY)
        header.putI64le(extended + 0x08, 1)
        System.arraycopy(digestOf(program, elf, operation), 0, header, extended + 0x20, 32)
        header.putI64le(extended + EXTENDED_SIZE, 3)
        output.write(header)

        var written = header.size.toLong()
        for (segment in segments) {
            output.writeZeros(align(written) - written + segment.digests)
            program.copyTo(output, operation, segment.offset, segment.size, written, end)
            written = align(written) + segment.digests + segment.size
        }
        if (version != null) program.copyTo(output, operation, version.offset, version.size)
    }

    /** SHA-256 of the ELF file with its corrected header. */
    private fun digestOf(program: RandomSource, elf: ByteArray, operation: Operation): ByteArray {
        val digest = MessageDigest.getInstance("SHA-256")
        digest.update(elf)
        val buffer = ByteArray(1 shl 18)
        program.asInputStream(elf.size.toLong()).use { input ->
            while (true) {
                operation.throwIfCancelled()
                val read = input.read(buffer)
                if (read < 0) break
                digest.update(buffer, 0, read)
            }
        }
        return digest.digest()
    }

    private fun putEntry(header: ByteArray, number: Int, flags: Long, place: Long, size: Long) {
        val at = HEADER_SIZE + number * ENTRY_SIZE
        header.putI64le(at, flags)
        header.putI64le(at + 0x08, place)
        header.putI64le(at + 0x10, size)
        header.putI64le(at + 0x18, size)
    }

    private fun align(value: Long): Long = (value + 15) and 15L.inv()
}
