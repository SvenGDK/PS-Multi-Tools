package com.psmultitools.core.packages

import com.psmultitools.core.formats.SfoFile
import com.psmultitools.core.io.FolderWriter
import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.copyTo
import com.psmultitools.core.io.i64be
import com.psmultitools.core.io.parseHex
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.readFully
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.requireSpace
import com.psmultitools.core.io.u16be
import com.psmultitools.core.io.u32be
import com.psmultitools.core.io.u8
import com.psmultitools.core.io.zeroTerminated
import com.psmultitools.core.text.t
import java.io.Closeable
import java.io.EOFException
import java.security.MessageDigest

/** The consoles of the packages that start with PKG. */
enum class NpPlatform { Ps3, Psp, Vita, Unknown }

/**
 * A file or folder of a package.
 * @property kind 1 = NPDRM file, 3 = plain file, 4 = folder, others for special files.
 * @property offset Position relative to the start of the data area.
 * @property isPspData True for files that use the PSP key.
 */
class NpEntry internal constructor(val name: String, val size: Long, val isFolder: Boolean, val kind: Int, internal val offset: Long, internal val isPspData: Boolean) {
    override fun toString(): String = name
}

/** A value of the metadata table in the header. */
class NpMetadata internal constructor(val id: Long, val data: ByteArray)

/**
 * PKG of PS3, PSP and PS Vita. The header is read for all packages, the files only for packages of PS3 and PSP.
 * All methods can be used from several threads. The source is closed with this object.
 */
class NpPackage private constructor(private val source: RandomSource, val name: String) : Closeable {
    private val dataOffset: Long
    private val ps3: NpCipher
    private val psp: NpCipher
    private val byName = HashMap<String, NpEntry>()

    /** For example EP0001-NPEB00001_00-0000000000000000. */
    val contentId: String

    val titleId: String get() = titleIdOf(contentId)

    val platform: NpPlatform

    val contentType: Long

    val drmType: Long

    val packageFlags: Long

    /** True for packages that were not finalized, which includes most homebrew. */
    val isDebug: Boolean

    /** Size of the file. */
    val size: Long = source.size

    /** Size the header states. A smaller file is incomplete. */
    val expectedSize: Long

    val isComplete: Boolean get() = size >= expectedSize

    val dataSize: Long

    val metadata: List<NpMetadata>

    var entries: List<NpEntry> = emptyList()
        private set

    /** Says why the files cannot be read, or null when they can. */
    var filesProblem: String? = null
        private set

    init {
        val head = source.readUpTo(0, 0x100)
        if (head.size < 0x80 || head.u32be(0) != MAGIC) throw UserException(t("{0} is not a PS3, PSP or PS Vita package.", name))

        isDebug = head.u16be(4) and 0x8000 == 0
        val type = head.u16be(6)
        val items = head.u32be(0x14)
        expectedSize = position(head.i64be(0x18))
        dataOffset = position(head.i64be(0x20))
        dataSize = position(head.i64be(0x28))
        contentId = head.zeroTerminated(0x30, 0x30, Charsets.US_ASCII)
        if (isDebug) {
            // Debug packages have no key of a console.
            ps3 = NpDebugCipher(head.copyOfRange(0x60, 0x70))
            psp = ps3
        } else {
            val counter = head.copyOfRange(0x70, 0x80)
            ps3 = NpAesCipher(PS3_KEY, counter)
            psp = NpAesCipher(PSP_KEY, counter)
        }
        metadata = readMetadata(head.u32be(8), head.u32be(12))
        drmType = number(1)
        contentType = number(2)
        packageFlags = number(3)

        // Packages of type 2 name their key in the extended header. Key 1 is the PSP key, the others belong to the PS Vita.
        val key = if (type == 2 && head.size >= 0xE8 && head.u32be(0xC0) == EXTENDED_MAGIC) head.u32be(0xE4) and 7 else 1
        platform = when {
            type == 1 -> NpPlatform.Ps3
            type == 2 && (contentType in 0x15..0x1F || key != 1L) -> NpPlatform.Vita
            type == 2 -> NpPlatform.Psp
            else -> NpPlatform.Unknown
        }
        filesProblem = when (platform) {
            NpPlatform.Vita -> t("The files of a PS Vita package cannot be read without its license.")
            NpPlatform.Unknown -> t("The package type {0} is unknown.", type)
            else -> readItems(items)
        }
    }

    /** The package changes an installed game: an update. */
    val isUpdate: Boolean get() = packageFlags and 0x10 != 0L

    /** Lowest system version from the header as "4.60", or "". */
    val systemVersion: String
        get() {
            val vita = data(0x0E)
            if (vita != null && vita.size >= 16 && vita[12] != 0.toByte()) return version(vita.u8(12), vita.u8(13))
            val other = data(0x08)
            return if (other != null && other.size >= 4 && other[1] != 0.toByte()) version(other.u8(1), other.u8(2)) else ""
        }

    /** The PARAM.SFO of the package, or null when there is none or it cannot be read. */
    fun readSfo(): SfoFile? {
        // PS Vita packages keep a readable copy outside of the encrypted area.
        val info = data(0x0E)
        if (info != null && info.size >= 8) {
            val offset = info.u32be(0)
            val length = info.u32be(4)
            if (length in 1 until (1L shl 20) && offset + length <= size) SfoFile.tryParse(source.readAt(offset, length.toInt()))?.let { return it }
        }
        return try {
            readFile("PARAM.SFO")?.let { SfoFile.tryParse(it) }
        } catch (_: EOFException) {
            // The header of an incomplete download still has something to tell.
            null
        }
    }

    fun find(name: String): NpEntry? = byName[name.replace('\\', '/').lowercase()]

    /** A file of the package, or null when it is missing or larger than [maxSize]. */
    fun readFile(name: String, maxSize: Int = 16 shl 20): ByteArray? {
        val entry = find(name)?.takeIf { !it.isFolder && it.size <= maxSize } ?: return null
        return EntrySource(entry).readAt(0, entry.size.toInt())
    }

    /** A file of the package that is decrypted while reading, or null when it is missing. */
    fun openFile(name: String): RandomSource? = find(name)?.takeIf { !it.isFolder }?.let { EntrySource(it) }

    /** Writes the files into a folder. Existing files are replaced. [filter] chooses the entries, null stands for all. */
    fun extract(target: StorageFolder, operation: Operation, filter: ((NpEntry) -> Boolean)? = null) {
        filesProblem?.let { throw UserException(it) }
        val chosen = if (filter == null) entries else entries.filter(filter)
        val total = chosen.sumOf { it.size }
        target.requireSpace(total)
        val writer = FolderWriter(target)
        var done = 0L
        for (entry in chosen) {
            operation.throwIfCancelled()
            if (entry.isFolder) {
                writer.folder(entry.name)
                continue
            }
            writer.writeInside(entry.name) { EntrySource(entry).copyTo(it, operation, doneBefore = done, total = maxOf(1, total), status = t("Extracting {0}", entry.name)) }
            done += entry.size
        }
        operation.report(1, 1)
    }

    /** Compares the SHA-1 at the end of the file with its content. Null when the package has none. */
    fun verify(operation: Operation): Boolean? {
        if (size < 0x100) return null
        val end = size - TRAILER
        val expected = source.readAt(end, TRAILER)
        if ((0 until 20).all { expected[it] == 0.toByte() } || (20 until TRAILER).any { expected[it] != 0.toByte() }) return null

        val sha1 = MessageDigest.getInstance("SHA-1")
        val buffer = ByteArray(1 shl 20)
        operation.report(0, end, t("Checking the package"))
        var position = 0L
        while (position < end) {
            val count = minOf(buffer.size.toLong(), end - position).toInt()
            source.readFully(position, buffer, 0, count)
            sha1.update(buffer, 0, count)
            position += count
            operation.report(position, end)
        }
        return sha1.digest().contentEquals(expected.copyOf(20))
    }

    /** A value of the metadata table, or null. */
    fun data(id: Long): ByteArray? = metadata.firstOrNull { it.id == id }?.data

    override fun close() = source.close()

    private fun number(id: Long): Long = data(id)?.takeIf { it.size >= 4 }?.u32be(0) ?: 0

    private fun readMetadata(start: Long, count: Long): List<NpMetadata> {
        val list = mutableListOf<NpMetadata>()
        var offset = start
        for (i in 0 until minOf(count, 256)) {
            if (offset + 8 > size) break
            val head = source.readAt(offset, 8)
            val length = head.u32be(4)
            if (length > 1 shl 16 || offset + 8 + length > size) break
            list += NpMetadata(head.u32be(0), source.readAt(offset + 8, length.toInt()))
            offset += 8 + length
        }
        return list
    }

    /** Reads the file table and returns what is wrong with it. A damaged table leaves the header usable. */
    private fun readItems(count: Long): String? {
        if (count == 0L) return null
        if (count > MAX_ITEMS || count * ITEM_SIZE > dataSize) return t("The file table of the package is damaged.")
        if (dataOffset > size - count * ITEM_SIZE) return t("The package is incomplete: the file table is missing.")

        val table = source.readAt(dataOffset, (count * ITEM_SIZE).toInt())
        (if (platform == NpPlatform.Psp) psp else ps3).process(0, table, 0, table.size)
        var namesEnd = 0L
        for (item in table.indices step ITEM_SIZE) namesEnd = maxOf(namesEnd, table.u32be(item) + table.u32be(item + 4))
        if (namesEnd > dataSize || namesEnd > MAX_NAMES || dataOffset > size - namesEnd) return t("The file table of the package is damaged.")

        // The key of a name is the one of its file, so there are up to two readable versions of the same area.
        val stored = source.readAt(dataOffset, namesEnd.toInt())
        val ps3Names by lazy(LazyThreadSafetyMode.NONE) { stored.copyOf().also { ps3.process(0, it, 0, it.size) } }
        val pspNames by lazy(LazyThreadSafetyMode.NONE) { stored.copyOf().also { psp.process(0, it, 0, it.size) } }
        val list = ArrayList<NpEntry>(count.toInt())
        for (i in 0 until count.toInt()) {
            val item = i * ITEM_SIZE
            val offset = table.i64be(item + 8)
            val length = table.i64be(item + 16)
            val isPspData = table.u8(item + 24) == 0x90
            val kind = table.u8(item + 27)
            if (offset < 0 || length < 0 || offset > dataSize || length > dataSize - offset) return t("The file table of the package is damaged.")

            val name = nameAt(if (isPspData) pspNames else ps3Names, table.u32be(item).toInt(), table.u32be(item + 4).toInt()) ?: "unnamed_$i.raw"
            val entry = NpEntry(name, length, (kind == 4 || kind == 18) && length == 0L, kind, offset, isPspData)
            list += entry
            val key = name.lowercase()
            if (key !in byName) byName[key] = entry
        }
        entries = list
        return null
    }

    /** Null for an empty name and for one that a wrong key has made unreadable. */
    private fun nameAt(names: ByteArray, offset: Int, length: Int): String? {
        var end = offset + length
        while (end > offset && names[end - 1] == 0.toByte()) end--
        return String(names, offset, end - offset, Charsets.UTF_8).replace('\\', '/').trim('/').takeIf { name -> name.isNotEmpty() && name.none { it.isISOControl() } }
    }

    /** One file of the package, decrypted while reading. */
    private inner class EntrySource(private val entry: NpEntry) : RandomSource {
        override val size: Long get() = entry.size

        override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
            if (position >= entry.size) return -1
            val part = minOf(count.toLong(), entry.size - position).toInt()
            source.readFully(dataOffset + entry.offset + position, buffer, offset, part)
            (if (entry.isPspData) psp else ps3).process(entry.offset + position, buffer, offset, part)
            return part
        }
    }

    companion object {
        private const val MAGIC = 0x7F504B47L
        private const val EXTENDED_MAGIC = 0x7F657874L
        private const val ITEM_SIZE = 32
        private const val MAX_ITEMS = 1 shl 20
        private const val MAX_NAMES = 64 shl 20
        private const val TRAILER = 0x20
        private val PS3_KEY = parseHex("2E7B71D7C9C9A14EA3221F188828B8F8")!!
        private val PSP_KEY = parseHex("07F2C68290B50D2C33818D709B60E62B")!!

        fun open(file: StorageFile): NpPackage = open(file.open(), file.name)

        /** Opens a package from any source, for example a web server. The source is also closed when this fails. */
        fun open(source: RandomSource, name: String): NpPackage = source.closeOnError { NpPackage(ReadAheadSource.of(it), name) }

        /** Title ID inside of a content ID: "NPEB00001" in "EP0001-NPEB00001_00-...". */
        fun titleIdOf(contentId: String): String {
            val end = contentId.indexOf('_')
            if (end < 0) return ""
            val start = contentId.lastIndexOf('-', end) + 1
            return if (end - start in 7..10) contentId.substring(start, end) else ""
        }

        private fun version(major: Int, minor: Int): String = major.toString(16).uppercase() + "." + minor.toString(16).uppercase().padStart(2, '0')

        /** Numbers above the largest possible position are negative here. */
        private fun position(value: Long): Long = if (value >= 0) value else throw FormatException(t("The package is damaged: its header points outside of the file."))
    }
}
