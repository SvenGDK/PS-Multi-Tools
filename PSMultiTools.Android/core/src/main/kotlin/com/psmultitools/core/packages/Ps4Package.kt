// The layout of the header and of the table comes from LibOrbisPkg, a library for reading and writing PS4 packages.
// Copyright (C) maxton and contributors
// License: GNU Lesser General Public License, version 3
package com.psmultitools.core.packages

import com.psmultitools.core.formats.SfoFile
import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.i64be
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.slice
import com.psmultitools.core.io.toHex
import com.psmultitools.core.io.u32be
import com.psmultitools.core.io.zeroTerminated
import com.psmultitools.core.text.t
import java.io.Closeable
import java.time.DateTimeException
import java.time.LocalDate

/** A metadata file of a PS4 package. */
class Ps4Entry internal constructor(val name: String, val id: Long, val size: Long, val isEncrypted: Boolean, internal val offset: Long) {
    override fun toString(): String = name
}

/**
 * PS4 package (CNT). Reads the header and the metadata files. The encrypted image with the program files is not touched.
 * All methods can be used from several threads. The source is closed with this object.
 */
class Ps4Package private constructor(private val source: RandomSource, val name: String) : Closeable {
    private val byName = HashMap<String, Ps4Entry>()

    val contentId: String

    val titleId: String get() = NpPackage.titleIdOf(contentId)

    /** Size of the file. */
    val size: Long = source.size

    /** Size the header states. A smaller file is incomplete. */
    val expectedSize: Long

    val isComplete: Boolean get() = size >= expectedSize

    val flags: Long

    /** True for packages that were not finalized by Sony: fake packages and homebrew. */
    val isFake: Boolean get() = flags and FINALIZED == 0L

    val contentType: Long

    val drmType: Long

    val contentFlags: Long

    /** True for themes of the system and of SHAREfactory, which are stored as add-ons. */
    val isTheme: Boolean

    /** True for a patch that only contains the difference to an older one. */
    val isDeltaPatch: Boolean get() = contentType == DELTA_PATCH

    /** The name that the installation service of the console uses for the content type: GD, AC, AL, DP or "". */
    val contentTypeName: String get() = CONTENT_TYPES[contentType].orEmpty()

    /** Themes have a kind of their own here. */
    val kind: PackageKind
        get() = when {
            isTheme -> PackageKind.Theme
            contentType == DELTA_PATCH -> PackageKind.Update
            contentType == GAME_DATA -> if (contentFlags and (FIRST_PATCH or SUBSEQUENT_PATCH) != 0L) PackageKind.Update else PackageKind.Game
            contentType == ADD_ON || contentType == ADD_ON_LICENSE -> PackageKind.AddOn
            else -> PackageKind.Other
        }

    /** Date of the packaging tool, or null. */
    val toolDate: LocalDate?

    /** Size of the encrypted image with the program files. */
    val imageSize: Long

    /** The SHA-256 of the header. The installation service of the console asks for it. */
    val headerDigest: ByteArray

    val entries: List<Ps4Entry>

    init {
        val head = source.readUpTo(0, HEADER_SIZE)
        if (head.size < HEADER_SIZE || !head.hasAt(0, "\u007FCNT")) throw UserException(t("{0} is not a PS4 package.", name))
        contentType = head.u32be(0x74)
        // The PS5 uses the same container for its metadata packages, with other content types.
        if (contentType >= 0x20) throw UserException(t("{0} is a PS5 package.", name))
        flags = head.u32be(0x04)
        contentId = head.zeroTerminated(0x40, 0x30, Charsets.US_ASCII)
        drmType = head.u32be(0x70)
        contentFlags = head.u32be(0x78)
        toolDate = dateOf(head.toHex(0x80, 4))
        isTheme = head.u32be(0x98) != 0L
        imageSize = head.i64be(0x418)
        expectedSize = head.i64be(0x430)
        headerDigest = head.copyOfRange(0xFE0, HEADER_SIZE)
        entries = readEntries(head.u32be(0x10), head.u32be(0x18))
        for (entry in entries) entry.name.lowercase().let { if (it !in byName) byName[it] = entry }
    }

    /** The param.sfo of the package, or null when there is none. */
    fun readSfo(): SfoFile? = readFile("param.sfo")?.let { SfoFile.tryParse(it) }

    fun find(name: String): Ps4Entry? = byName[name.replace('\\', '/').lowercase()]

    /** A metadata file, for example "icon0.png" or "changeinfo/changeinfo.xml". Null when it is missing, encrypted, larger than [maxSize] or cut off. */
    fun readFile(name: String, maxSize: Int = 64 shl 20): ByteArray? {
        val entry = find(name)?.takeIf { !it.isEncrypted && it.size <= maxSize && it.offset + it.size <= size } ?: return null
        return source.readAt(entry.offset, entry.size.toInt())
    }

    /** The bytes of a metadata file. Encrypted files are returned as they are stored. Closing the result leaves the package open. */
    fun openFile(entry: Ps4Entry): RandomSource = source.slice(entry.offset, entry.size)

    override fun close() = source.close()

    private fun readEntries(count: Long, offset: Long): List<Ps4Entry> {
        if (count > MAX_ENTRIES || offset + count * ROW_SIZE > size) throw FormatException(t("{0} is damaged or incomplete.", name))
        val table = source.readAt(offset, (count * ROW_SIZE).toInt())
        val rows = table.indices step ROW_SIZE
        val nameTable = rows.firstOrNull { table.u32be(it) == EntryNames.NAMES }
        val names = if (nameTable == null) ByteArray(0) else {
            val start = table.u32be(nameTable + 16)
            val length = table.u32be(nameTable + 20)
            if (length < MAX_NAMES && start + length <= size) source.readAt(start, length.toInt()) else ByteArray(0)
        }
        return rows.map { row ->
            val id = table.u32be(row)
            Ps4Entry(nameOf(id, table.u32be(row + 4), names), id, table.u32be(row + 20), table.u32be(row + 8) and ENCRYPTED != 0L, table.u32be(row + 16))
        }
    }

    companion object {
        private const val HEADER_SIZE = 0x1000
        private const val ROW_SIZE = 32
        private const val MAX_ENTRIES = 1 shl 14
        private const val MAX_NAMES = 1 shl 20

        private const val FINALIZED = 0x80000000L
        private const val ENCRYPTED = 0x80000000L
        private const val FIRST_PATCH = 0x00100000L
        private const val SUBSEQUENT_PATCH = 0x40000000L

        private const val GAME_DATA = 0x1AL
        private const val ADD_ON = 0x1BL
        private const val ADD_ON_LICENSE = 0x1CL
        private const val DELTA_PATCH = 0x1EL
        private val CONTENT_TYPES = mapOf(GAME_DATA to "GD", ADD_ON to "AC", ADD_ON_LICENSE to "AL", DELTA_PATCH to "DP")

        fun open(file: StorageFile): Ps4Package = open(file.open(), file.name)

        /** Opens a package from any source, for example a web server. Only the first part of it is read. The source is also closed when this fails. */
        fun open(source: RandomSource, name: String): Ps4Package = source.closeOnError { Ps4Package(ReadAheadSource.of(it), name) }

        private fun nameOf(id: Long, nameOffset: Long, names: ByteArray): String {
            // Offset 0 is the first name of the table, but also the value of all entries without a name.
            val stored = if (nameOffset > 0 || id == EntryNames.PARAM_SFO) names.zeroTerminated(minOf(nameOffset, MAX_NAMES.toLong()).toInt(), 256, Charsets.US_ASCII) else ""
            return if (stored.isNotEmpty() && stored.none { it.isISOControl() }) stored else EntryNames.ofPs4(id) ?: "entry_${id.toString(16).padStart(4, '0')}.bin"
        }

        /** The date is stored as decimal digits: 0x20190801. */
        private fun dateOf(digits: String): LocalDate? {
            if (!digits.all { it in '0'..'9' } || digits.startsWith("0000")) return null
            return try {
                LocalDate.of(digits.substring(0, 4).toInt(), digits.substring(4, 6).toInt(), digits.substring(6).toInt())
            } catch (_: DateTimeException) {
                null
            }
        }
    }
}
