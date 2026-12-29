// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
// The library names LibOrbisPkg as the source of this part, Copyright (c) 2018-2020 Maxton. License: LGPL-3.0
package com.psmultitools.core.builder

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.hmacSha256
import com.psmultitools.core.io.i32be
import com.psmultitools.core.io.parseHex
import com.psmultitools.core.io.readFully
import com.psmultitools.core.io.u16be
import com.psmultitools.core.io.u32be
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import java.security.MessageDigest

/** Checks and repairs files in sce_sys, and makes the keystone. */
internal object SystemFiles {
    private const val NPBIND_SIZE = 532
    private const val NPTITLE_SIZE = 160

    // Archives with the trophies and activities (UCP).
    private const val ARCHIVE_MAGIC = 0xB228C60A
    private const val ARCHIVE_HEADER = 0x60
    private const val ARCHIVE_HASH = 0x1C
    private const val ARCHIVE_HASH_SIZE = 20

    // The keys for both hashes in a keystone.
    private val passcodeKey = parseHex("FE2F86DC4C110C93B1F687D2DA21B87862FD16E31DC0F0A8321035FDDF6C56B7")!!
    private val keystoneKey = parseHex("4BAC100583DC7ED2178D0CE199FEE9A2D72C7B7B0A10B72FE4BE51D8BCA18828")!!

    /**
     * Makes sce_sys/keystone from the passcode. The console uses it for the saved data of an application: 32 bytes with a name and the version 3, the keyed hash of
     * the passcode, and the keyed hash of both.
     */
    fun createKeystone(passcode: String): ByteArray {
        val header = "keystone".toByteArray(Charsets.US_ASCII) + byteArrayOf(3, 0, 1) + ByteArray(21)
        val start = header + hmacSha256(passcodeKey, passcode.toByteArray(Charsets.US_ASCII))
        return start + hmacSha256(keystoneKey, start)
    }

    /**
     * Archives with trophies and activities have the SHA-1 of the complete file in them, and the console refuses edited ones with the old hash. Returns the file
     * with the right hash, or the same file when it is right or when it is something else.
     */
    fun repairArchive(file: SourceFile, operation: Operation): SourceFile {
        if (file.size < ARCHIVE_HEADER) return file
        val start = file.readStart(ARCHIVE_HEADER)
        if (start.u32be(0) != ARCHIVE_MAGIC) return file
        val stored = start.copyOfRange(ARCHIVE_HASH, ARCHIVE_HASH + ARCHIVE_HASH_SIZE)
        start.fill(0, ARCHIVE_HASH, ARCHIVE_HASH + ARCHIVE_HASH_SIZE)

        val digest = MessageDigest.getInstance("SHA-1")
        digest.update(start)
        file.open().use { source ->
            val buffer = ByteArray(1 shl 18)
            var position = ARCHIVE_HEADER.toLong()
            while (position < file.size) {
                operation.throwIfCancelled()
                val count = minOf(buffer.size.toLong(), file.size - position).toInt()
                source.readFully(position, buffer, 0, count)
                digest.update(buffer, 0, count)
                position += count
            }
        }
        val hash = digest.digest()
        if (hash.contentEquals(stored)) return file
        hash.copyInto(start, ARCHIVE_HASH)
        return SourceFile(file.path, file.size) { ChangedStart(file.open(), start) }
    }

    /** A file with other bytes at its start. */
    private class ChangedStart(private val source: RandomSource, private val start: ByteArray) : RandomSource by source {
        override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
            if (position >= start.size) return source.read(position, buffer, offset, count)
            val part = minOf(count, start.size - position.toInt())
            System.arraycopy(start, position.toInt(), buffer, offset, part)
            return part
        }
    }

    /**
     * Checks a file that only the server of the publisher can make. A package gets it as it is, so a damaged one is found before.
     * @param name The path below sce_sys in lower case.
     * @return The first problem, or null. All files without a check are right.
     */
    fun problemOf(name: String, file: SourceFile): String? = when (name) {
        "npbind.dat" -> if (file.size == NPBIND_SIZE.toLong()) problemOfNpbind(file.read()) else wrongSize(NPBIND_SIZE, file.size)
        "nptitle.dat" -> if (file.size == NPTITLE_SIZE.toLong()) problemOfNptitle(file.read()) else wrongSize(NPTITLE_SIZE, file.size)
        else -> null
    }

    private fun problemOfNpbind(data: ByteArray): String? {
        if (data.u32be(0) != 0xD294A018) return t(mark("LibProsperoPkg", "This is not an npbind.dat."))
        if (data.i32be(4) != 1) return t(mark("LibProsperoPkg", "The file has an unknown version."))
        val size = data.u32be(0x0C)
        if (size != NPBIND_SIZE.toLong()) return t(mark("LibProsperoPkg", "The file is damaged. Its header has the size {0}."), size)

        // Values have a number, a size and their data. The one with the number 0x10 is the communication ID. The signature starts at 0x200.
        var position = 0x80
        while (position + 4 <= 0x200) {
            val number = data.u16be(position)
            val length = data.u16be(position + 2)
            if (number == 0) break
            if (position + 4 + length > data.size) return t(mark("LibProsperoPkg", "The file is damaged. A value goes beyond its end."))
            if (number == 0x10) {
                if (String(data, position + 4, length, Charsets.US_ASCII).trimEnd('\u0000').isEmpty()) break
                return null
            }
            position += 4 + length
        }
        return t(mark("LibProsperoPkg", "The file has no communication ID."))
    }

    private fun problemOfNptitle(data: ByteArray): String? = when {
        !data.hasAt(0, "NPTD") -> t(mark("LibProsperoPkg", "This is not an nptitle.dat."))
        data.i32be(4) != 0x80 -> t(mark("LibProsperoPkg", "The file is damaged. Its signature is at the wrong place."))
        String(data, 0x10, 16, Charsets.US_ASCII).trimEnd('\u0000').isEmpty() -> t(mark("LibProsperoPkg", "The file has no title ID."))
        else -> null
    }

    private fun wrongSize(expected: Int, size: Long) = t(mark("LibProsperoPkg", "The file must have {0} bytes. It has {1}."), expected, size)
}
