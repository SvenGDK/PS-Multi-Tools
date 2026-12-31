package com.psmultitools.core.formats

import com.psmultitools.core.imaging.DdsImage
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.FolderWriter
import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.copyTo
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.u16be
import com.psmultitools.core.io.u16le
import com.psmultitools.core.io.u32le
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import java.io.ByteArrayOutputStream
import java.io.OutputStream

/** What a file in a resource container is. */
enum class RcoKind {
    Picture,
    Sound,
    Text,
    Other,
    ;

    /** Name of the group, for a filter. */
    val label: String
        get() = when (this) {
            Picture -> t("Pictures")
            Sound -> t("Sounds")
            Text -> t("Texts")
            Other -> t("Other files")
        }
}

/**
 * A file in a resource container.
 * @param path Table and name with extension, for example "texturetable/icon_ok.png".
 * @param offset Position in the file area.
 * @param storedSize Size in the container.
 * @param isDamaged True for a packed file that cannot be decompressed completely.
 */
data class RcoEntry(val path: String, val kind: RcoKind, val offset: Long, val storedSize: Long, val size: Long, val isPacked: Boolean, val isDamaged: Boolean = false) {
    val name: String get() = path.substringAfterLast('/')
    val folder: String get() = path.substringBeforeLast('/', "")

    /** Extension with point, such as ".png". */
    val extension: String get() = FileNames.extension(name)
}

/**
 * What is written besides the files themselves.
 * @param texturesAsPng DDS textures also as PNG.
 * @param textAsXml String tables and the list of all entries also as XML.
 */
data class RcoOptions(val texturesAsPng: Boolean = false, val textAsXml: Boolean = false)

/** Resource container (.rco) of PS Vita, PS4 and PS5 with pictures, sounds, string tables and layouts of system apps. */
class RcoFile private constructor(private val file: StorageFile, private val document: RcoDocument, val entries: List<RcoEntry>) {
    val name: String get() = file.name

    /** Entries of one kind, or of all kinds, whose path contains a text. */
    fun filter(kind: RcoKind?, search: String): List<RcoEntry> = search.trim().let { text -> entries.filter { (kind == null || it.kind == kind) && it.path.contains(text, ignoreCase = true) } }

    /** The decompressed content of a file. */
    fun read(entry: RcoEntry): ByteArray = file.open().use { read(it, entry) }

    /** The list of all entries with their values as XML. */
    fun toXml(): String {
        val names = HashMap<Long, String>()
        for (entry in entries) names.putIfAbsent(entry.offset, entry.path)
        return document.toXml { names[it.offset].orEmpty() }
    }

    /** Writes files into a folder and returns their number. Damaged files are left out. The log names them and those that cannot be converted. */
    fun extract(folder: StorageFolder, entries: List<RcoEntry>, options: RcoOptions, operation: Operation): Int = file.open().use { source ->
        val writer = FolderWriter(folder)
        entries.forEachIndexed { index, entry ->
            val part = operation.part(index.toDouble() / entries.size, (index + 1.0) / entries.size)
            part.report(0, 1, t("Extracting {0}", entry.name))
            if (entry.isDamaged) {
                operation.log(damageOf(entry.path))
                return@forEachIndexed
            }
            writer.write(entry.path) { output -> write(source, entry, output, part) }
            if (options.texturesAsPng && entry.extension == ".dds") {
                convert(entry, operation) { writer.write(entry.path + ".png", DdsImage.decode(read(source, entry)).toPng()) }
            }
            if (options.textAsXml && entry.extension == ".cxml") {
                convert(entry, operation) { writer.write(entry.path + ".xml", RcoDocument.parse(read(source, entry)).toXml().toByteArray()) }
            }
        }
        if (options.textAsXml) writer.write("entries.xml", toXml().toByteArray())
        entries.count { !it.isDamaged }
    }

    private fun convert(entry: RcoEntry, operation: Operation, write: () -> Unit) {
        try {
            write()
        } catch (error: UserException) {
            operation.log(Texts.titled(entry.path, error.message.orEmpty()))
        }
    }

    private fun read(source: RandomSource, entry: RcoEntry): ByteArray {
        if (entry.isDamaged) throw UserException(damageOf(entry.name))
        if (entry.size > MAX_IN_MEMORY) throw UserException(t("The file is too large."))
        return ByteArrayOutputStream(entry.size.toInt()).also { write(source, entry, it, Operation()) }.toByteArray()
    }

    private fun write(source: RandomSource, entry: RcoEntry, output: OutputStream, operation: Operation) {
        val position = document.filesStart + entry.offset
        if (!entry.isPacked) {
            source.copyTo(output, operation, position, entry.storedSize)
            return
        }
        var written = 0L
        ZlibReader.read(source, position, entry.storedSize) { buffer, count ->
            output.write(buffer, 0, count)
            written += count
            operation.report(written, entry.size)
        }
    }

    companion object {
        private const val MAX_SIZE = 1L shl 30
        private const val MAX_ENTRY = 1L shl 29
        private const val MAX_IN_MEMORY = 1L shl 27

        /** The kind of a file is in its first bytes. */
        private const val START_SIZE = 2048

        fun open(file: StorageFile, operation: Operation = Operation()): RcoFile {
            if (file.size > MAX_SIZE) throw UserException(t("{0} is too large for a resource file.", file.name))
            return file.open().use { source ->
                val start = source.readUpTo(0, 4)
                if (start.hasAt(0, "\u0000PRF")) throw UserException(t("{0} is a PSP or PS3 resource file. Open it with the tool \"PS3 and PSP resource files\".", file.name))
                if (!start.hasAt(0, "RCOF")) throw UserException(t("{0} is not a PS Vita, PS4 or PS5 resource file.", file.name))
                val document = RcoDocument.parse(source)
                RcoFile(file, document, EntryReader(source, document, operation).entries)
            }
        }

        /** Without the header of a packed file nobody can tell a damage from another way to pack it. */
        internal fun damageOf(name: String): String = t("{0} is damaged or uses an unknown compression method.", name)

        /** Kind and extension of a file by its first bytes. */
        internal fun recognize(start: ByteArray, size: Long): Pair<RcoKind, String> {
            when {
                start.hasAt(0, "\u0089PNG\r\n\u001A\n") && size > 8 -> return RcoKind.Picture to ".png"
                DdsImage.isDds(start) -> return RcoKind.Picture to ".dds"
                start.hasAt(0, "GXT\u0000") -> return RcoKind.Picture to ".gxt"
                start.hasAt(0, "MIG.00.1PSP") -> return RcoKind.Picture to ".gim"
                start.hasAt(0, "\u00FF\u00D8\u00FF") -> return RcoKind.Picture to ".jpg"
                start.hasAt(0, "\u0002\u0002\u0000\u00FF") -> return RcoKind.Picture to ".gtf"
                start.hasAt(0, "VAGp") -> return RcoKind.Sound to ".vag"
                start.hasAt(0, "RIFF") -> {
                    val isAtrac9 = start.size > 0x30 && start.u16le(0x14) == 0xFFFE && start.u32le(0x2C) == 0x47E142D2L
                    return RcoKind.Sound to if (isAtrac9) ".at9" else ".wav"
                }
                RcoDocument.isDocument(start) -> return RcoKind.Text to ".cxml"
                start.hasAt(0, "UIBL") -> return RcoKind.Other to ".uibl"
                size > 12 && start.hasAt(4, "ftyp") -> return RcoKind.Other to ".mp4"
            }
            val text = String(start, Charsets.UTF_8).trimStart('\uFEFF', ' ', '\t', '\r', '\n')
            return when {
                text.startsWith('<') -> if (text.contains("<svg", ignoreCase = true)) RcoKind.Picture to ".svg" else RcoKind.Text to ".xml"
                text.startsWith('{') || text.startsWith('[') -> RcoKind.Text to ".json"
                else -> RcoKind.Other to ".bin"
            }
        }
    }

    /** Finds all files in the tree of nodes and gives them names. */
    private class EntryReader(private val source: RandomSource, private val document: RcoDocument, private val operation: Operation) {
        val entries = mutableListOf<RcoEntry>()
        private val used = HashSet<String>()
        private val counters = HashMap<String, Int>()

        init {
            read(document.root, "")
        }

        private fun read(node: RcoNode, folder: String) {
            for (file in node.attributes) if (file.type == RcoValue.File && file.size > 0) add(node, file, folder)
            for (child in node.children) read(child, if (child.children.isEmpty()) folder else folder + FileNames.clean(child.name) + "/")
        }

        private fun add(node: RcoNode, file: RcoAttribute, folder: String) {
            operation.throwIfCancelled()
            // "origsize" is the decompressed size of "src". When it is the stored size, the file is not packed.
            val size = if (file.name == "src") node["origsize"].trim().toLongOrNull() else null
            val position = document.filesStart + file.offset
            val stored = source.readUpTo(position, minOf(file.size, START_SIZE.toLong()).toInt())
            val plain = if (size == file.size) null else decompress(position, file.size, size, stored)
            val (kind, extension) = if (plain == null || plain.size == 0L) recognize(stored, file.size) else recognize(plain.start, plain.size)

            var name = node["id"]
            if (name.isEmpty()) {
                val number = (counters[node.name] ?: 0) + 1
                counters[node.name] = number
                name = node.name + number
            }
            // More sizes of the same picture: src_4k, src_lv1 ...
            if (file.name.startsWith("src_")) name += file.name.substring(3)
            val stem = folder + FileNames.clean(name)
            var path = stem + extension
            var number = 2
            while (!used.add(path.lowercase())) path = "$stem (${number++})$extension"
            val isDamaged = plain?.isComplete == false
            // The size of a damaged file can be damaged, too.
            val shown = if (isDamaged) size?.takeIf { it in 0..MAX_ENTRY } else plain?.size
            entries += RcoEntry(path, kind, file.offset, file.size, shown ?: file.size, plain != null, isDamaged)
        }

        /**
         * PS Vita packs files with zlib. Null when the content is not packed.
         * @param plainSize The size that the file has to get, or null when it is not known.
         * @param stored The first bytes in the container.
         */
        private fun decompress(position: Long, size: Long, plainSize: Long?, stored: ByteArray): PlainFile? {
            val isZlib = size >= 7 && stored[0].toInt() and 0x0F == 8 && stored.u16be(0) % 31 == 0
            // With another size than the stored one a file has to be packed. All others only are when they start like zlib data of the usual kind.
            val isPacked = plainSize != null || isZlib && stored[0].toInt() == 0x78
            if (!isZlib) return if (isPacked) PlainFile(ByteArray(0), 0, isComplete = false) else null
            val start = ByteArrayOutputStream()
            var total = 0L
            val result = ZlibReader.read(source, position, size, START_SIZE) { buffer, count ->
                operation.throwIfCancelled()
                if (start.size() < START_SIZE) start.write(buffer, 0, minOf(count, START_SIZE - start.size()))
                total += count
                if (total > MAX_ENTRY) throw FormatException(t("The resource file is damaged. An entry is larger than allowed."))
            }
            val isComplete = result >= 0 || result == ZlibReader.INCOMPLETE && total == plainSize
            return if (isComplete || isPacked) PlainFile(start.toByteArray(), total, isComplete) else null
        }

        /** The first bytes and the size of a file that was packed. For a damaged one only what comes before the damage. */
        private class PlainFile(val start: ByteArray, val size: Long, val isComplete: Boolean)
    }
}
