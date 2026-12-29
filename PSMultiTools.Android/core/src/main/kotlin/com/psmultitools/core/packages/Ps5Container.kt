// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.packages

import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.aesCbc
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.i64be
import com.psmultitools.core.io.i64le
import com.psmultitools.core.io.putI32be
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.u16le
import com.psmultitools.core.io.u32be
import com.psmultitools.core.io.u8
import com.psmultitools.core.io.zeroTerminated
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t

/** The first block of a complete PS5 package (FIH). Its numbers are little-endian. The image and the container are behind it. */
internal class Ps5FirstBlock(data: ByteArray) {
    /** 0x80 for packages of the store, 0 for all others. */
    val signedByte: Int = data.u8(5)

    val isOfficial: Boolean get() = signedByte == 0x80

    /** The console needs [REQUIRED_VERSION]. */
    val formatVersion: Int = data.u16le(6)

    val imageOffset: Long = data.i64le(0x10)
    val imageSize: Long = data.i64le(0x18)

    /** Place of the superblock of the image. It is behind the files. */
    val superblockOffset: Long = data.i64le(0x20)

    val containerOffset: Long = data.i64le(0x58)

    companion object {
        const val SIZE = 0x10000
        const val REQUIRED_VERSION = 3
    }
}

/** The header of the container (CNT). Its numbers are big-endian. */
internal class Ps5ContainerHeader(data: ByteArray) {
    val flags: Long = data.u32be(0x04)
    val entryCount: Long = data.u32be(0x10)
    val tableOffset: Long = data.u32be(0x18)
    val bodyOffset: Long = data.i64be(0x20)
    val bodySize: Long = data.i64be(0x28)
    val contentId: String = data.zeroTerminated(0x40, 0x30, Charsets.US_ASCII)
    val drmType: Long = data.u32be(0x70)
    val contentType: Long = data.u32be(0x74)
    val contentFlags: Long = data.u32be(0x78)

    /** Size of the package up to the end of the container, or 0. */
    val packageSize: Long = data.i64be(0x430)
}

/** A row in the table of the container. */
internal class Ps5ContainerEntry(row: ByteArray, offset: Int) {
    val id: Long = row.u32be(offset)
    val nameOffset: Long = row.u32be(offset + 4)
    val dataOffset: Long = row.u32be(offset + 16)
    val dataSize: Long = row.u32be(offset + 20)

    /** The first 24 bytes and eight zeros, which are a part of the key for this entry. */
    val row: ByteArray = row.copyOfRange(offset, offset + 24).copyOf(32)

    val isEncrypted: Boolean = row.u32be(offset + 8) and 0x80000000L != 0L

    /** Number of the key for an encrypted entry. */
    val keyIndex: Int = (row.u32be(offset + 12) and 0xF000).toInt() ushr 12

    /** The file name, or null when the container has none for this entry. */
    var name: String? = null

    /** Encrypted data is always a multiple of 16 bytes. */
    val storedSize: Long get() = if (isEncrypted) (dataSize + 15) and 15L.inv() else dataSize
}

/** What an update changes. */
enum class Ps5PatchKind {
    /** The package is not an update. */
    None,

    /** The first update of an application. */
    First,

    /** A later update. */
    Subsequent,

    /** An update with only the changed parts. */
    Delta,

    /** An update with all earlier ones. */
    Cumulative,
}

/**
 * The headers of a PS5 package and the table of its container.
 * @property first The first block of a complete package, or null when the file is only a container.
 * @property header The header of the container, or null when it is not in this file.
 * @property hasPlainImage True when the image is not encrypted and has the mark of fake-signed packages.
 * @property length Size of the file.
 */
internal class Ps5Container private constructor(
    val type: Ps5PackageType,
    val first: Ps5FirstBlock?,
    val header: Ps5ContainerHeader?,
    val entries: List<Ps5ContainerEntry>,
    val hasPlainImage: Boolean,
    val length: Long,
) {
    /** Place of the container in the file. */
    val offset: Long get() = first?.containerOffset ?: 0

    /** The place behind the container. A smaller file is not complete. Packages for debugging have installation data there. */
    val end: Long get() = offset + if (header == null) 0 else header.bodyOffset + header.bodySize

    val isComplete: Boolean get() = header != null && end in 1..length

    val patchKind: Ps5PatchKind
        get() {
            val flags = header?.contentFlags ?: 0
            return when {
                flags and CUMULATIVE_PATCH == CUMULATIVE_PATCH -> Ps5PatchKind.Cumulative
                flags and DELTA_PATCH == DELTA_PATCH -> Ps5PatchKind.Delta
                flags and SUBSEQUENT_PATCH != 0L -> Ps5PatchKind.Subsequent
                flags and FIRST_PATCH != 0L -> Ps5PatchKind.First
                else -> Ps5PatchKind.None
            }
        }

    fun find(id: Long): Ps5ContainerEntry? = entries.firstOrNull { it.id == id }

    /** Content of an entry, or null when it is encrypted and the passcode is missing or wrong. */
    fun read(source: RandomSource, entry: Ps5ContainerEntry, passcode: String? = null): ByteArray? {
        val data = source.part(offset + entry.dataOffset, entry.storedSize)
        if (!entry.isEncrypted) return data
        val contentId = header?.contentId.orEmpty()
        if (passcode == null || passcode.length != 32 || contentId.length != 36 || !isPasscode(source, contentId, passcode)) return null
        val hash = Sha3.hash(entry.row, keyOf(contentId, passcode, entry.keyIndex))
        return aesCbc(hash.copyOfRange(16, 32), hash.copyOf(16), data, decrypt = true).copyOf(entry.dataSize.toInt())
    }

    /**
     * Checks the passcode. The image of a fake-signed package can be read without it, so a wrong one would only be noticed in the content of the
     * encrypted files. The container has a digest for each of its seven keys.
     */
    private fun isPasscode(source: RandomSource, contentId: String, passcode: String): Boolean {
        val keys = find(EntryNames.ENTRY_KEYS)?.takeIf { it.dataSize >= (CHECKED_KEY + 2) * Sha3.SIZE } ?: return false
        val key = keyOf(contentId, passcode, CHECKED_KEY)
        val digest = Sha3.hash(key)
        for (i in digest.indices) digest[i] = (digest[i].toInt() xor key[i].toInt()).toByte()
        return source.part(offset + keys.dataOffset + (CHECKED_KEY + 1) * Sha3.SIZE, Sha3.SIZE.toLong()).contentEquals(digest)
    }

    companion object {
        const val HEADER_SIZE = 0x5A0

        /** The mark of a fake-signed package. It is in the place of the seed in the superblock and tells kstuff that the image is not encrypted. */
        private const val PLAIN_IMAGE = "PPRPLAIN-NOAUTH!"
        private const val SEED_FIELD = 0x370
        private const val ROW_SIZE = 0x20
        private const val MOST_ENTRIES = 0x10000
        private const val MOST_NAMES = 16 shl 20
        private const val CHECKED_KEY = 3

        private const val FIRST_PATCH = 0x00100000L
        private const val SUBSEQUENT_PATCH = 0x40000000L
        private const val DELTA_PATCH = 0x41000000L
        private const val CUMULATIVE_PATCH = 0x60000000L

        /** The kind of a package, or null when the file is not a PS5 package. */
        fun detectType(source: RandomSource): Ps5PackageType? {
            val head = source.readUpTo(0, 6)
            return when {
                head.size < 6 -> null
                head.hasAt(0, "\u007FCNT") -> Ps5PackageType.Metadata
                !head.hasAt(0, "\u007FFIH") -> null
                head.u8(5) == 0x80 -> Ps5PackageType.Retail
                head.u8(5) == 0 -> Ps5PackageType.Debug
                else -> null
            }
        }

        /** Reads the headers and the table of the container. The data of the entries is not read. */
        fun read(source: RandomSource): Ps5Container {
            val type = detectType(source) ?: throw FormatException(t(mark("LibProsperoPkg", "This is not a PS5 package.")))
            val first = if (type == Ps5PackageType.Metadata) null else Ps5FirstBlock(source.part(0, 0x100))
            val hasPlainImage = first != null && hasPlainImage(source, first)

            // The container is at the start of the file, or behind the image of a complete package.
            val offset = first?.containerOffset ?: 0
            if (first != null && (offset <= 0 || offset > source.size - HEADER_SIZE)) return Ps5Container(type, first, null, emptyList(), hasPlainImage, source.size)
            val header = Ps5ContainerHeader(source.part(offset, HEADER_SIZE.toLong()))
            if (header.entryCount > MOST_ENTRIES) throw FormatException(t(mark("LibProsperoPkg", "The container of the package is damaged. It has too many entries.")))
            val table = source.part(offset + header.tableOffset, header.entryCount * ROW_SIZE)
            val entries = List(header.entryCount.toInt()) { Ps5ContainerEntry(table, it * ROW_SIZE) }
            readNames(source, entries, offset)
            return Ps5Container(type, first, header, entries, hasPlainImage, source.size)
        }

        private fun hasPlainImage(source: RandomSource, first: Ps5FirstBlock): Boolean {
            val place = first.superblockOffset + SEED_FIELD
            return place in 1..source.size - PLAIN_IMAGE.length && source.readAt(place, PLAIN_IMAGE.length).hasAt(0, PLAIN_IMAGE)
        }

        /** The names are in an entry of their own. Each one ends with a zero byte. */
        private fun readNames(source: RandomSource, entries: List<Ps5ContainerEntry>, offset: Long) {
            val list = entries.firstOrNull { it.id == EntryNames.NAMES } ?: return
            if (list.dataSize > MOST_NAMES) throw incomplete()
            val names = source.part(offset + list.dataOffset, list.dataSize)
            for (entry in entries) if (entry.nameOffset in 1 until names.size) entry.name = names.zeroTerminated(entry.nameOffset.toInt(), names.size, Charsets.US_ASCII)
        }

        /**
         * One of the seven keys of a package: the hash of three parts, which are the hash of the number, the hash of the content ID with 48 bytes,
         * and the passcode with 32 characters.
         */
        private fun keyOf(contentId: String, passcode: String, index: Int): ByteArray = Sha3.hash(
            Sha3.hash(ByteArray(4).also { it.putI32be(0, index) }), Sha3.hash(contentId.toByteArray(Charsets.US_ASCII).copyOf(48)), passcode.toByteArray(Charsets.US_ASCII),
        )
    }
}

/** A piece of a package in memory. Fails with a readable message when the package ends before. */
internal fun RandomSource.part(position: Long, count: Long): ByteArray {
    if (position < 0 || count < 0 || position > size || count > size - position) throw incomplete()
    if (count > MOST_IN_MEMORY) throw FormatException(t("The file is too large."))
    return readAt(position, count.toInt())
}

/** More than this is never needed at once. The parts of a damaged package can have any size. */
private const val MOST_IN_MEMORY = 256 shl 20

internal fun incomplete() = FormatException(t(mark("LibProsperoPkg", "The package is damaged or not complete.")))
