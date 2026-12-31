package com.psmultitools.core.ps2

import com.psmultitools.core.discs.CachedSource
import com.psmultitools.core.discs.FolderIndex
import com.psmultitools.core.discs.isSpace
import com.psmultitools.core.discs.trimSpaces
import com.psmultitools.core.discs.wouldReplace
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.FolderWriter
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.TargetStream
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.crc32
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.i32le
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.putU16le
import com.psmultitools.core.io.quietly
import com.psmultitools.core.io.readAll
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.readFully
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.requireSpace
import com.psmultitools.core.io.u16le
import com.psmultitools.core.io.u32le
import com.psmultitools.core.io.u8
import com.psmultitools.core.io.writeZeros
import com.psmultitools.core.text.t
import java.io.Closeable
import java.io.OutputStream
import java.util.zip.CRC32

/**
 * A file in a PAK archive.
 * @property path Name as stored, with "/" or "\" between folders.
 * @property ident Four letters that name the kind of the file.
 * @property offset Position of the data in the archive.
 * @property size Size in bytes.
 * @property crc32 Checksum of the plain data.
 */
class PakEntry internal constructor(val path: String, val ident: String, val offset: Long, val size: Long, val crc32: Long, internal val flags: Int) {
    val isEncrypted: Boolean get() = (flags and PakArchive.FILE_ENCRYPTED) != 0

    val crc32Text: String get() = crc32.toString(16).uppercase().padStart(8, '0')
}

/** A line of a manifest: which file goes into an archive and with which letters. */
class PakSource(val path: String, val ident: String)

/** PAK archives of the PS2 utility discs and PSX update discs of Sony. The format is that of PAKerUtility 1.01. */
class PakArchive private constructor(private val file: StorageFile, private val data: RandomSource, val entries: List<PakEntry>, val blockSize: Int) : Closeable {
    /**
     * The folder inside of the target folder that the names of the archive refer to, "" for the target folder itself. Archives of Sony contain
     * names such as "../FONT/A.FNT". So that these files stay inside of the target folder, the other files go into a folder with the name of the archive.
     */
    val baseFolder: String
        get() {
            val levels = entries.maxOfOrNull { levelsUp(it.path) } ?: 0
            if (levels > MAX_LEVELS) throw UserException(t("{0} contains names that point outside of the target folder.", file.name))
            return List(levels) { FileNames.clean(FileNames.stem(file.name), "_") }.joinToString("/")
        }

    /** Paths of the extracted files below the target folder, in the order of the entries. Names that would leave the target folder are refused. */
    fun targets(): List<String> {
        // Without a name an entry has the path of a folder.
        if (entries.any { parts(it.path).lastOrNull() in listOf(null, "..") }) throw damagedList(file.name)
        val start = parts(baseFolder)
        return entries.map { FileNames.partsInside(resolve(start, it.path).joinToString("/")).joinToString("/") }
    }

    /** Writes the plain data of a file. Returns false when its checksum is wrong. */
    fun copyTo(entry: PakEntry, output: OutputStream, onBytes: (Int) -> Unit = {}): Boolean {
        val cipher = if (entry.isEncrypted) PakCipher.known.withKey(entry.size.toInt() + entry.flags) else null
        val crc = CRC32()
        val buffer = ByteArray(minOf(BUFFER_SIZE.toLong(), entry.size).toInt())
        var done = 0L
        while (done < entry.size) {
            val count = minOf(buffer.size.toLong(), entry.size - done).toInt()
            data.readFully(entry.offset + done, buffer, 0, count)
            cipher?.apply(buffer, 0, count)
            crc.update(buffer, 0, count)
            output.write(buffer, 0, count)
            done += count
            onBytes(count)
        }
        return crc.value == entry.crc32
    }

    /**
     * Extracts files. Files with a wrong checksum are written too and are named in the log.
     * @param folder Folder for the files.
     * @param selection Positions of the entries to extract. Null means all.
     * @return Number of files with a wrong checksum.
     */
    fun extract(folder: StorageFolder, operation: Operation, selection: Set<Int>? = null): Int {
        val targets = targets()
        val chosen = entries.indices.filter { selection == null || it in selection }
        val total = maxOf(1, chosen.sumOf { entries[it].size })
        var done = 0L
        if (chosen.any { '/' !in targets[it] && folder.wouldReplace(targets[it], listOf(file)) }) throw sameNames()
        folder.requireSpace(total)
        val writer = FolderWriter(folder)
        var errors = 0
        for (i in chosen) {
            operation.report(done, total, t("Extracting {0}", targets[i].substringAfterLast('/')))
            var isGood = false
            writer.write(targets[i]) { output ->
                isGood = copyTo(entries[i], output) {
                    done += it
                    operation.report(done, total)
                }
            }
            if (!isGood) errors++
            operation.log("${describe(entries[i], i)}  ${if (isGood) t("right checksum") else t("wrong checksum")}")
        }
        operation.report(1, 1)
        return errors
    }

    /** Text of a manifest: one line "path;IDNT" per file. It is needed to create the archive again. Save it in Latin-1, see [encodeManifest]. */
    fun createManifest(): String = entries.joinToString("") { "${it.path};${it.ident}\n" }

    override fun close() = data.close()

    companion object {
        internal const val FILE_ENCRYPTED = 1 shl 31
        private const val HEADER_ENCRYPTED = 0x200
        private const val HEADER_SIZE = 16
        private const val ENTRY_SIZE = 0x120
        private const val NAME_SIZE = 255
        private const val NEW_BLOCK_SIZE = 2048
        private const val MAX_ENTRIES = 100_000
        private const val MAX_LEVELS = 8
        private const val MAX_MANIFEST_SIZE = 32 shl 20

        /** Folders that are looked through for the start of the names in a manifest. */
        private const val MAX_SEARCHED_FOLDERS = 1000

        /** A multiple of four bytes, as the cipher needs it. */
        private const val BUFFER_SIZE = 1 shl 18

        fun open(file: StorageFile): PakArchive {
            val data = file.open()
            try {
                val header = data.readUpTo(0, HEADER_SIZE)
                val cipher = (if (header.size < HEADER_SIZE) null else PakCipher.forArchive(header.i32le(0))) ?: throw UserException(t("{0} is not a PAK archive of a PS2 utility disc.", file.name))
                val isEncrypted = (header.u16le(4) and HEADER_ENCRYPTED) != 0
                if (isEncrypted) applyToHeader(cipher, header)
                val blockSize = header.u32le(8)
                val count = header.u32le(12)
                if (blockSize !in 1..(1L shl 20) || count > MAX_ENTRIES || HEADER_SIZE + count * ENTRY_SIZE > data.size) throw damagedList(file.name)

                val table = data.readAt(HEADER_SIZE.toLong(), count.toInt() * ENTRY_SIZE)
                if (isEncrypted) cipher.withKey(count.toInt() + FILE_ENCRYPTED).apply(table)
                val entries = List(count.toInt()) { i ->
                    val start = i * ENTRY_SIZE
                    val path = String(table, start + 0x21, table.u8(start + 0x20), Charsets.ISO_8859_1).trimEnd('\u0000')
                    val ident = String(table, start + 12, 4, Charsets.ISO_8859_1)
                    val entry = PakEntry(path, ident, table.u32le(start + 4) * blockSize, table.u32le(start + 8), table.u32le(start + 0x14), table.i32le(start))
                    if (entry.offset + entry.size > data.size) throw UserException(t("{0} is incomplete. The file {1} is missing at the end.", file.name, path))
                    entry
                }
                return PakArchive(file, CachedSource(data), entries, blockSize.toInt())
            } catch (error: Exception) {
                quietly { data.close() }
                throw error
            }
        }

        /** One line for the list: number, letters, size, checksum and name. */
        fun describe(entry: PakEntry, index: Int): String =
            "${(index + 1).toString().padStart(4)}  ${entry.ident.padEnd(4)}  ${entry.size.toString().padStart(10)}  ${entry.crc32Text}  ${entry.path}"

        /** The bytes of a manifest file. Names are stored in Latin-1. */
        fun encodeManifest(text: String): ByteArray = text.toByteArray(Charsets.ISO_8859_1)

        /** Reads a manifest. */
        fun readManifest(file: StorageFile): List<PakSource> {
            val data = file.open().use { it.readAll(MAX_MANIFEST_SIZE) }
            val text = when {
                data.hasAt(0, "\u00EF\u00BB\u00BF") -> String(data, 3, data.size - 3, Charsets.UTF_8)
                data.hasAt(0, "\u00FF\u00FE") -> String(data, 2, data.size - 2, Charsets.UTF_16LE)
                data.hasAt(0, "\u00FE\u00FF") -> String(data, 2, data.size - 2, Charsets.UTF_16BE)
                else -> String(data, Charsets.ISO_8859_1)
            }
            val sources = ArrayList<PakSource>()
            text.lineSequence().forEachIndexed { i, line ->
                if (line.all(::isSpace)) return@forEachIndexed
                val cut = line.indexOf(';')
                val name = (if (cut < 0) line else line.substring(0, cut)).trimSpaces()
                val ident = if (cut < 0) "" else line.substring(cut + 1)
                val place = t("{0}, line {1}", file.name, i + 1)
                if (name.isEmpty() || ident.length != 4) throw UserException(t("{0}: a line has to look like \"folder/file.bin;ABCD\" with four letters at the end.", place))
                if (name.length > NAME_SIZE) throw UserException(t("{0}: the name is longer than {1} characters.", place, NAME_SIZE))
                if (sources.size == MAX_ENTRIES) throw UserException(t("{0} is too large for a PAK archive.", file.name))
                sources += PakSource(name, ident)
            }
            return sources.ifEmpty { throw UserException(t("{0} lists no files.", file.name)) }
        }

        /**
         * Creates an archive.
         * @param sources Files with their stored names, which are also their paths.
         * @param root Folder where the names start. When some names begin with "..", choose the folder that contains all files:
         * the folder below it where the names start is found by itself.
         * @param name Name of the new PAK file. An existing file is replaced.
         */
        fun create(sources: List<PakSource>, root: StorageFolder, folder: StorageFolder, name: String, operation: Operation): StorageFile {
            sources.firstOrNull { ':' in it.path || it.path[0] == '/' || it.path[0] == '\\' }?.let { wrong ->
                throw UserException(t("The manifest contains the full path {0}. Names have to be paths below {1}.", wrong.path, root.location))
            }
            operation.begin(t("Reading the file list"))
            val files = SourceTree(root, operation).find(sources, name)
            val sizes = files.map { it.size }
            sizes.indexOfFirst { it > Int.MAX_VALUE }.let { if (it >= 0) throw UserException(t("{0} is too large for a PAK archive.", sources[it].path)) }
            val firstBlock = blocks(HEADER_SIZE + sources.size.toLong() * ENTRY_SIZE)
            if (firstBlock + sizes.sumOf { blocks(it) } > 0xFFFFFFFFL) throw UserException(t("{0} is too large for a PAK archive.", name))
            val total = maxOf(1, sizes.sum())
            folder.requireSpace(total)
            return folder.create(name).use { output ->
                val table = ByteArray(sources.size * ENTRY_SIZE)
                TargetStream(output.target).use { stream ->
                    // Header and table are known at the end. Their space and the space between the files stay zero.
                    stream.writeZeros((HEADER_SIZE + table.size).toLong())
                    var block = firstBlock
                    var done = 0L
                    for (i in sources.indices) {
                        operation.report(done, total, t("Adding {0}", files[i].name))
                        stream.writeZeros(block * NEW_BLOCK_SIZE - stream.position)
                        val crc = encrypt(files[i], sizes[i].toInt(), stream) {
                            done += it
                            operation.report(done, total)
                        }
                        writeEntry(table, i * ENTRY_SIZE, sources[i], block, sizes[i].toInt(), crc)
                        operation.log(describe(PakEntry(sources[i].path, sources[i].ident, block * NEW_BLOCK_SIZE, sizes[i], crc, FILE_ENCRYPTED), i))
                        block += blocks(sizes[i])
                    }
                }
                output.target.write(0, encryptTables(table, sources.size))
                output.commit()
            }
        }

        /** Copies a file in its encrypted form and returns the checksum of the plain data. */
        private fun encrypt(file: StorageFile, size: Int, output: OutputStream, onBytes: (Int) -> Unit): Long = file.open().use { input ->
            val cipher = PakCipher.known.withKey(size + FILE_ENCRYPTED)
            val crc = CRC32()
            val buffer = ByteArray(minOf(BUFFER_SIZE, size))
            var done = 0
            while (done < size) {
                val count = minOf(buffer.size, size - done)
                input.readFully(done.toLong(), buffer, 0, count)
                crc.update(buffer, 0, count)
                cipher.apply(buffer, 0, count)
                output.write(buffer, 0, count)
                done += count
                onBytes(count)
            }
            crc.value
        }

        private fun writeEntry(table: ByteArray, start: Int, source: PakSource, block: Long, size: Int, crc: Long) {
            table.putI32le(start, FILE_ENCRYPTED)
            table.putI32le(start + 4, block.toInt())
            table.putI32le(start + 8, size)
            source.ident.toByteArray(Charsets.ISO_8859_1).copyInto(table, start + 12)
            table.putI32le(start + 0x14, crc.toInt())
            table[start + 0x20] = source.path.length.toByte()
            source.path.toByteArray(Charsets.ISO_8859_1).copyInto(table, start + 0x21)
        }

        private fun encryptTables(table: ByteArray, count: Int): ByteArray {
            val header = ByteArray(HEADER_SIZE)
            "fpkr".toByteArray().copyInto(header)
            header.putU16le(4, HEADER_ENCRYPTED)
            header.putI32le(8, NEW_BLOCK_SIZE)
            header.putI32le(12, count)
            val cipher = PakCipher.known.withKey(PakCipher.known.key)
            applyToHeader(cipher, header)
            cipher.withKey(count + FILE_ENCRYPTED).apply(table)
            return header + table
        }

        private fun applyToHeader(cipher: PakCipher, header: ByteArray) {
            cipher.apply(header, 6, 2)
            cipher.apply(header, 8, 4)
            cipher.apply(header, 12, 4)
        }

        /** How far a name leaves the folder it starts in: "../A" is 1, "A/../B" is 0. */
        private fun levelsUp(name: String): Int {
            var depth = 0
            var lowest = 0
            for (part in parts(name)) {
                depth += if (part == "..") -1 else 1
                lowest = minOf(lowest, depth)
            }
            return -lowest
        }

        /** Joins a folder and a name and removes all "..". */
        private fun resolve(start: List<String>, name: String): List<String> {
            val path = start.toMutableList()
            for (part in parts(name)) if (part == "..") path.removeAt(path.size - 1) else path += part
            return path
        }

        private fun parts(name: String): List<String> = name.split('/', '\\').filter { it.isNotEmpty() && it != "." }

        private fun blocks(size: Long): Long = (size + NEW_BLOCK_SIZE - 1) / NEW_BLOCK_SIZE

        private fun damagedList(name: String) = UserException(t("The list of files in {0} is damaged.", name))

        internal fun sameNames() = UserException(t("The new files would have the same names as the source files. Choose another name or folder."))
    }

    /** Finds the files of a manifest. */
    private class SourceTree(private val root: StorageFolder, operation: Operation) {
        private val index = FolderIndex(root, operation)

        /** The files in the order of the manifest. Names with ".." start in a folder below the chosen one, because the app cannot look at the folders above it. */
        fun find(sources: List<PakSource>, archive: String): List<StorageFile> {
            val levels = sources.maxOf { levelsUp(it.path) }
            if (levels > MAX_LEVELS) throw UserException(t("{0} contains names that point outside of the target folder.", archive))
            if (levels == 0) {
                return sources.map { fileAt(emptyList(), it) ?: throw UserException(t("{0} does not exist. The names in the manifest are paths below {1}.", it.path, root.location)) }
            }
            // Extracting an archive creates folders with its name for such files, so this place is the most probable one.
            val starts = sequenceOf(List(levels) { FileNames.stem(archive) }) + foldersAt(emptyList(), levels).take(MAX_SEARCHED_FOLDERS)
            return starts.firstNotNullOfOrNull { filesFrom(it, sources) } ?: throw UserException(t("Some names in the manifest begin with \"..\". Choose the folder that contains all files."))
        }

        private fun filesFrom(start: List<String>, sources: List<PakSource>): List<StorageFile>? = sources.map { fileAt(start, it) ?: return null }

        private fun fileAt(start: List<String>, source: PakSource): StorageFile? = index.find(resolve(start, source.path)) as? StorageFile

        private fun foldersAt(path: List<String>, depth: Int): Sequence<List<String>> =
            if (depth == 0) sequenceOf(path) else index.list(path).asSequence().filter { it is StorageFolder }.flatMap { foldersAt(path + it.name, depth - 1) }
    }
}

/** The simple cipher of PAK archives. It works in both directions. */
private class PakCipher(private val table1: IntArray, private val table2: IntArray, val key: Int, private var counter: Int) {
    /** The same tables with another key, from the start. */
    fun withKey(key: Int): PakCipher = PakCipher(table1, table2, key, 1)

    /** Encrypts or decrypts. A call for a part of the data has to end at a multiple of four bytes, except for the last one. */
    fun apply(data: ByteArray, offset: Int = 0, count: Int = data.size - offset) {
        val end = offset + count
        for (start in offset until end step 4) {
            val word = next(counter++)
            for (i in 0 until minOf(4, end - start)) data[start + i] = (data[start + i].toInt() xor (word ushr (3 - i))).toByte()
        }
    }

    private fun next(number: Int): Int {
        var current = -key
        var value = number
        for (i in 0 until 4) {
            val before = value
            var mixed = value xor table1[i]
            val high = mixed ushr 16
            val low = mixed and 0xFFFF
            mixed = Integer.rotateLeft(low * low + (high * high).inv(), 16)
            value = ((mixed xor table2[i]) + low * high) xor current
            current = before
        }
        return value
    }

    companion object {
        /** First four bytes of every known archive: "fpkr". */
        private const val KNOWN_START = 0x726B7066

        /** The cipher of all known archives. Use [withKey] before the first use. */
        val known: PakCipher by lazy { forArchive(KNOWN_START)!! }

        /** Derives the tables from the start of an archive. Null when the archive has another format. */
        fun forArchive(start: Int): PakCipher? {
            val key = bytes(0x3605BFCE)
            val first = bytes(0xF8965441, 0xC704B841, 0x7C5DBE07, 0x6B6254C1)
            val second = bytes(0x15A03825, 0x351CAD5B, 0x6D527A36, 0xA8171D20)
            val setup = PakCipher(
                numbers(0x64461FBC, 0x34829909, 0xE54F25C0, 0x2526DBB7),
                numbers(0x25B8E035, 0x1D0E4D9D, 0xBBBC31DC, 0xA75EB678),
                0x6C69746E,
                start,
            )
            setup.apply(key)
            setup.apply(first)
            setup.apply(second)
            if (crc32(first) != 0x5CBE2D0FL || crc32(second) != 0x7BA1A34FL) return null
            return PakCipher(IntArray(4) { first.i32le(it * 4) }, IntArray(4) { second.i32le(it * 4) }, key.i32le(0), 1)
        }

        private fun numbers(vararg values: Long) = IntArray(values.size) { values[it].toInt() }

        /** The bytes in the order in which they stand in the source text. */
        private fun bytes(vararg values: Long) = ByteArray(values.size * 4) { (values[it / 4] ushr (24 - it % 4 * 8)).toByte() }
    }
}
