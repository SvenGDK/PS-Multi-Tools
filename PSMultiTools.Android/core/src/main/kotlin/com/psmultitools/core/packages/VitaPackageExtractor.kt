package com.psmultitools.core.packages

import com.psmultitools.core.formats.SfoFile
import com.psmultitools.core.io.AesEcb
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.FolderWriter
import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.TargetStream
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.at
import com.psmultitools.core.io.copyTo
import com.psmultitools.core.io.i64be
import com.psmultitools.core.io.parseHex
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.readFully
import com.psmultitools.core.io.requireSpace
import com.psmultitools.core.io.slice
import com.psmultitools.core.io.u32be
import com.psmultitools.core.io.u8
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import java.io.ByteArrayOutputStream
import java.io.Closeable
import java.io.EOFException

/** What a package for the PS Vita has inside. Games for PSP and PS1 run in the PSP emulator of the console. */
enum class VitaContent(private val text: String) {
    App(mark("Game")),
    Update(mark("Update")),
    AddOn(mark("Add-on")),
    Theme(mark("Theme")),
    Mobile(mark("PlayStation Mobile game")),
    PspGame(mark("PSP game")),
    PspTheme(mark("PSP theme")),
    Ps1Game(mark("PS1 classic")),
    ;

    val label: String get() = t(text)

    /** The content does not start without its license. */
    val needsLicense: Boolean get() = this == App || this == AddOn || this == Mobile

    /** The license becomes a file of the extracted content. */
    val usesLicense: Boolean get() = needsLicense || this == Theme || this == Ps1Game
}

/**
 * The files that an extraction has written.
 * @property folder The folder with them, below the target folder, for example "app/PCSE00001".
 */
class VitaExtraction internal constructor(val folder: String, val files: Int)

/**
 * Extracts packages for the PS Vita, also those with games for its PSP emulator. The folders are the ones of the memory card, so the user can copy
 * all of them to ux0: as they are. The layout of the files is the one of pkg2zip 2.6 (https://github.com/lusid1/pkg2zip, in the public domain).
 * [close] also closes the source.
 */
class VitaPackageExtractor private constructor(private val source: RandomSource, private val pack: NpPackage) : Closeable {
    /** A file or folder of a package for the PS Vita. */
    private class Item(val name: String, val offset: Long, val size: Long, val isFolder: Boolean)

    private val head = source.readAt(0, HEADER_SIZE)
    private val dataOffset = head.i64be(0x20)
    private val sfo: SfoFile? = pack.readSfo()

    val content: VitaContent = contentOf(sfo?.text("CATEGORY").orEmpty())

    val contentId: String = sfo?.text("CONTENT_ID")?.takeIf { it.length == CONTENT_ID_LENGTH && content != VitaContent.Mobile } ?: pack.contentId

    /** The name of the folder on the console, for example PCSE00001. For PSP and PS1 games it is the ID of the disc. */
    val titleId: String

    val title: String

    val size: Long get() = pack.size

    /** Size the header states. A smaller file is incomplete. */
    val expectedSize: Long get() = pack.expectedSize

    val isComplete: Boolean get() = pack.isComplete

    init {
        val program = if (content == VitaContent.PspGame || content == VitaContent.Ps1Game) readProgramSfo() else null
        titleId = program?.text("DISC_ID")?.replace("-", "")?.takeIf { it.isNotBlank() }?.take(TITLE_ID_LENGTH) ?: contentId.drop(7).take(TITLE_ID_LENGTH).takeIf { it.length == TITLE_ID_LENGTH }
            ?: throw damaged()
        title = listOf(sfo, program).firstNotNullOfOrNull { file -> listOf("STITLE", "TITLE").firstNotNullOfOrNull { key -> file?.text(key)?.replace('\n', ' ')?.trim()?.takeIf { it.isNotEmpty() } } }.orEmpty()
    }

    /**
     * Writes the content into a folder and replaces files with the same name.
     * @param license The zRIF of the game, "" for none. Only some contents use it, see [VitaContent.usesLicense].
     */
    fun extract(target: StorageFolder, license: String, operation: Operation): VitaExtraction {
        if (!isComplete) throw UserException(t("The package is incomplete: {0} of {1}.", ByteSize.format(size), ByteSize.format(expectedSize)))
        val key = if (license.isBlank() || !content.usesLicense) null else VitaLicense.parse(license)
        if (key != null && content != VitaContent.Ps1Game) {
            if (key.contentId != contentId || (key.data.size == VitaLicense.MOBILE_SIZE) != (content == VitaContent.Mobile)) {
                throw UserException(t("The zRIF key belongs to another game. Use the key of this package."))
            }
        }
        return when (content) {
            VitaContent.PspGame -> extractPspGame(target, operation)
            VitaContent.PspTheme -> extractPspTheme(target, operation)
            VitaContent.Ps1Game -> extractPs1Game(target, key, operation)
            VitaContent.Mobile -> extractMobileGame(target, key, operation)
            else -> extractApp(target, key, operation)
        }
    }

    /** What an extraction into this folder would replace: the folder of the content or the image of its disc. Null when nothing is there. */
    fun existing(target: StorageFolder): StorageEntry? = when (content) {
        // Every theme gets a new folder.
        VitaContent.Theme -> null
        VitaContent.PspTheme -> themeFiles().firstNotNullOfOrNull { target.at(PSP_THEMES + it.name) }
        VitaContent.PspGame -> target.at(imagePath()) ?: target.at(PSP_GAMES + titleId)
        VitaContent.Ps1Game -> target.at(PSP_GAMES + titleId)
        VitaContent.Mobile -> target.at(MOBILE_GAMES + titleId)
        else -> target.at(appFolder())
    }

    /** True when another app owns the files of an earlier extraction, so nothing can replace them. Android hides them in lists of files, but finds them by their name. */
    fun isLocked(target: StorageFolder): Boolean = paths().any { (target.at(it) as? StorageFile)?.isLocked == true }

    /** Some of the files that an extraction writes. */
    private fun paths(): Sequence<String> = when (content) {
        VitaContent.Theme -> emptySequence()
        VitaContent.PspTheme -> themeFiles().asSequence().map { PSP_THEMES + it.name }
        VitaContent.PspGame -> sequenceOf(imagePath()) + programFiles().asSequence().map { "$PSP_GAMES$titleId/${it.first}" }
        VitaContent.Ps1Game -> programFiles().asSequence().map { "$PSP_GAMES$titleId/${it.first}" }
        VitaContent.Mobile -> sequenceOf("$MOBILE_GAMES$titleId/RW/System/content_id")
        else -> readItems().asSequence().filter { !it.isFolder }.map { "${appFolder()}/${it.name}" }
    }.take(MOST_CHECKS)

    override fun close() = pack.close()

    // ---- PS Vita ----

    private fun appFolder(): String = when (content) {
        VitaContent.Update -> "patch/$titleId"
        VitaContent.AddOn -> "addcont/$titleId/" + contentId.substring(20)
        else -> "app/$titleId"
    }

    private fun extractApp(target: StorageFolder, license: VitaLicense?, operation: Operation): VitaExtraction {
        val task = if (content == VitaContent.Theme) freeTask(target) else ""
        val root = if (content == VitaContent.Theme) "$task/$titleId" else appFolder()
        val table = pack.data(TABLE) ?: throw damaged()
        if (table.size < 8) throw damaged()
        val headSize = dataOffset + table.u32be(4)
        val tailStart = dataOffset + pack.dataSize
        val end = expectedSize.takeIf { it > 0 } ?: size
        if (headSize > size || tailStart > end) throw damaged()

        val items = readItems()
        val output = Output(target, operation, items.sumOf { it.size } + headSize + (end - tailStart))
        for (item in items) {
            // The console checks its own files in here, so one of them stays encrypted and gets the name that the console uses.
            val isBody = item.name == PACKAGE_FILES + "digs.bin" || item.name == PACKAGE_FILES + "cert.bin"
            when {
                item.isFolder -> output.folder("$root/${item.name}")
                isBody -> output.copy("$root/${PACKAGE_FILES}body.bin", source.slice(dataOffset + item.offset, item.size))
                else -> output.copy("$root/${item.name}", ItemSource(item))
            }
        }
        output.copy("$root/${PACKAGE_FILES}head.bin", source.slice(0, headSize))
        output.copy("$root/${PACKAGE_FILES}tail.bin", source.slice(tailStart, end - tailStart))
        output.write("$root/${PACKAGE_FILES}stat.bin", ByteArray(0x300))
        if (license != null) output.write("$root/${PACKAGE_FILES}work.bin", license.data)
        if (content == VitaContent.Theme) {
            output.write("$task/d0.pdb", taskFile(2))
            output.write("$task/d1.pdb", taskFile(0))
            output.write("$task/f0.pdb", ByteArray(0))
        }
        return output.finish(task.ifEmpty { root })
    }

    /** Games of PlayStation Mobile have a folder that never changes and one for their data. */
    private fun extractMobileGame(target: StorageFolder, license: VitaLicense?, operation: Operation): VitaExtraction {
        val root = MOBILE_GAMES + titleId
        val items = readItems()
        val output = Output(target, operation, items.sumOf { it.size })
        for (item in items) {
            // All names start with "contents/".
            val name = item.name.substringAfter('/', "").ifEmpty { continue }
            val path = if ("runtime" in item.name) "$root/$name" else "$root/RO/$name"
            if (item.isFolder) output.folder(path) else output.copy(path, ItemSource(item))
        }
        if (license != null) output.write("$root/RO/License/FAKE.rif", license.data)
        for (folder in listOf("Documents", "Temp", "System")) output.folder("$root/RW/$folder")
        output.write("$root/RW/System/content_id", head.copyOfRange(0x30, 0x60))
        output.write("$root/RW/System/pm.dat", ByteArray(0x10000))
        return output.finish(root)
    }

    /** The console installs a theme like a finished download. This is the first number without a download. */
    private fun freeTask(target: StorageFolder): String {
        val downloads = (target.at("bgdl/t") as? StorageFolder)?.list().orEmpty().mapTo(HashSet()) { it.name.lowercase() }
        return "bgdl/t/" + generateSequence(1) { it + 1 }.map { it.toString(16).padStart(8, '0') }.first { it !in downloads }
    }

    /** Describes the finished download to the console. Each value has a number, its size twice and its content. */
    private fun taskFile(state: Int): ByteArray {
        val data = ByteArrayOutputStream()
        data.write(ByteArray(4))
        fun add(id: Int, value: ByteArray) {
            val start = ByteArray(12)
            start.putI32le(0, id)
            start.putI32le(4, value.size)
            start.putI32le(8, value.size)
            data.write(start)
            data.write(value)
        }
        fun number(id: Int, value: Int) = add(id, ByteArray(4).also { it.putI32le(0, value) })
        fun flag(id: Int, value: Int) = add(id, byteArrayOf(value.toByte()))
        fun text(id: Int, value: String, most: Int, size: Int) = add(id, value.toByteArray().copyOf(most).copyOf(size))
        number(0x64, 0)
        number(0x65, state)
        flag(0x66, 0)
        number(0x68, 0)
        number(0x6B, 12)
        number(0x6C, 1)
        number(0x6D, 4)
        flag(0x6E, 0)
        number(0x6F, 0)
        flag(0x70, 1)
        flag(0x71, 1)
        number(0x72, 0)
        flag(0x73, 0)
        flag(0x74, 0)
        text(0x69, fileTitle(), 0x40, 0x44)
        text(0xD9, contentId.drop(7), 0x24, 0x25)
        flag(0xDA, 1)
        text(0xDC, titleId, 9, 10)
        return data.toByteArray().copyOf(0x200)
    }

    private val cipher: NpCipher by lazy {
        val counter = head.copyOfRange(0x70, 0x80)
        val key = keys[head.u8(0xE7) and 7] ?: throw damaged()
        NpAesCipher(AesEcb(key, decrypt = false).process(counter), counter)
    }

    private fun readItems(): List<Item> {
        val count = head.u32be(0x14)
        val start = pack.data(TABLE)?.takeIf { it.size >= 8 }?.u32be(0) ?: 0
        if (count > MOST_ITEMS || start + count * ITEM_SIZE > pack.dataSize) throw damaged()
        val table = source.readAt(dataOffset + start, (count * ITEM_SIZE).toInt())
        cipher.process(start, table, 0, table.size)
        return (0 until count.toInt()).map { it * ITEM_SIZE }.map { row ->
            val nameOffset = table.u32be(row)
            val nameSize = table.u32be(row + 4)
            val offset = table.i64be(row + 8)
            val size = table.i64be(row + 16)
            val kind = table.u8(row + 27)
            if (nameSize !in 1..MOST_NAME || nameOffset + nameSize > pack.dataSize || offset < 0 || size < 0 || offset > pack.dataSize || size > pack.dataSize - offset) throw damaged()
            val name = source.readAt(dataOffset + nameOffset, nameSize.toInt())
            cipher.process(nameOffset, name, 0, name.size)
            Item(String(name, Charsets.UTF_8).trimEnd('\u0000').replace('\\', '/').trim('/'), offset, size, kind == 4 || kind == 18)
        }
    }

    /** One file of the package. Reading decrypts it. */
    private inner class ItemSource(private val item: Item) : RandomSource {
        override val size: Long get() = item.size

        override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
            if (position >= item.size) return -1
            val part = minOf(count.toLong(), item.size - position).toInt()
            source.readFully(dataOffset + item.offset + position, buffer, offset, part)
            cipher.process(item.offset + position, buffer, offset, part)
            return part
        }
    }

    // ---- PSP and PS1 ----

    private fun imagePath(): String = "pspemu/ISO/" + FileNames.clean("${fileTitle()} [$titleId]".trim()) + ".iso"

    private fun themeFiles(): List<NpEntry> = pack.entries.filter { !it.isFolder && it.name != "PARAM.SFO" }

    private fun extractPspGame(target: StorageFolder, operation: Operation): VitaExtraction {
        val files = programFiles()
        // The parts of a program without a disc image stay as they are.
        val program = pack.openFile(PROGRAM)
        val image = program?.let { source -> partOf(source, "DATA.PSAR")?.let { PspDiscImage.open(it) } }
        val skipped = if (image == null) emptySet() else setOf("EBOOT.PBP", "DOCUMENT.DAT", "DOCINFO.EDAT")
        val chosen = files.filter { it.first !in skipped }
        val output = Output(target, operation, chosen.sumOf { it.second.size } + (image?.size ?: 0))
        if (image != null) output.write(imagePath()) { image.write(it, operation, output.done, output.total) }
        for ((name, entry) in chosen) {
            val file = pack.openFile(entry.name) ?: continue
            val content = if (name.endsWith(".edat", ignoreCase = true)) PspProtection.openEdat(file) else file
            if (content == null) operation.log(t("{0} is encrypted. It is saved as it is.", name))
            output.copy("$PSP_GAMES$titleId/$name", content ?: file)
        }
        if (output.files == 0) throw UserException(t("The package has no files for the PS Vita."))
        return output.finish("pspemu")
    }

    private fun extractPspTheme(target: StorageFolder, operation: Operation): VitaExtraction {
        val files = themeFiles()
        val output = Output(target, operation, files.sumOf { it.size })
        for (entry in files) {
            val file = pack.openFile(entry.name) ?: continue
            output.copy(PSP_THEMES + entry.name, PspProtection.openEdat(file) ?: file)
        }
        if (output.files == 0) throw UserException(t("The package has no files for the PS Vita."))
        return output.finish("pspemu")
    }

    private fun extractPs1Game(target: StorageFolder, license: VitaLicense?, operation: Operation): VitaExtraction {
        val files = programFiles().filter { it.first in setOf("EBOOT.PBP", "DOCUMENT.DAT", "texture.enc") }
        if (files.none { it.first == "EBOOT.PBP" }) throw UserException(t("The package has no files for the PS Vita."))
        val output = Output(target, operation, files.sumOf { it.second.size })
        for ((name, entry) in files) {
            val file = pack.openFile(entry.name) ?: continue
            output.copy(if (name == "texture.enc") "ps1emu/$titleId/$name" else "$PSP_GAMES$titleId/$name", file)
            if (name == "EBOOT.PBP") partOf(file, "DATA.PSAR")?.let { PspProtection.keysOf(it) }?.let { output.write("$PSP_GAMES$titleId/KEYS.BIN", it) }
        }
        // Only games for the PocketStation have one.
        if (license != null) output.write("pspemu/PSP/LICENSE/${license.contentId}.rif", license.data)
        return output.finish("pspemu")
    }

    /** The files that belong to the game folder, with their path there. */
    private fun programFiles(): List<Pair<String, NpEntry>> {
        pack.filesProblem?.let { throw UserException(it) }
        return pack.entries.filter { !it.isFolder && it.name.startsWith(CONTENT, ignoreCase = true) && it.name.length > CONTENT.length }.map { it.name.substring(CONTENT.length) to it }
    }

    /** The parameters of the program. Updates and add-ons have files with other names for it. */
    private fun readProgramSfo(): SfoFile? {
        val entry = pack.entries.firstOrNull { it.name in programNames } ?: return null
        val part = pack.openFile(entry.name)?.let { partOf(it, "PARAM.SFO") } ?: return null
        return if (part.size > MOST_SFO) null else SfoFile.tryParse(part.readAt(0, part.size.toInt()))
    }

    private fun partOf(program: RandomSource, name: String): RandomSource? = try {
        PbpFile.partsOf(program).firstOrNull { it.name == name }?.let { program.slice(it.offset, it.size) }
    } catch (_: EOFException) {
        null
    }

    // ---- Both ----

    /** The title without the characters that file names cannot have. */
    private fun fileTitle(): String = title.replace(":", " -").filterNot { it < ' ' || it in "<>\"/\\|?*" }

    private fun contentOf(category: String): VitaContent {
        if (pack.platform == NpPlatform.Ps3) throw UserException(t("This package is for the PS3. Use the tool \"PS3 and PSP package extractor\"."))
        return when (pack.contentType) {
            0x06L -> VitaContent.Ps1Game
            0x07L, 0x0EL, 0x0FL, 0x10L -> VitaContent.PspGame
            0x09L -> VitaContent.PspTheme
            0x15L -> if (category == "gp") VitaContent.Update else VitaContent.App
            0x16L -> VitaContent.AddOn
            0x18L, 0x1DL -> VitaContent.Mobile
            0x1FL -> VitaContent.Theme
            else -> throw UserException(t("The package type {0} is unknown.", pack.contentType))
        }
    }

    /** Writes the files and counts them for the progress. */
    private class Output(target: StorageFolder, private val operation: Operation, size: Long) {
        private val writer = FolderWriter(target)
        val total = maxOf(1, size)
        var done = 0L
            private set
        var files = 0
            private set

        init {
            target.requireSpace(size)
        }

        fun folder(path: String) {
            writer.folder(path)
        }

        fun copy(path: String, content: RandomSource) = write(path) { content.copyTo(it, operation, 0, content.size, done, total) }

        fun write(path: String, data: ByteArray) = copy(path, MemorySource(data))

        fun write(path: String, block: (TargetStream) -> Unit) {
            operation.throwIfCancelled()
            operation.report(done, total, t("Extracting {0}", path.substringAfterLast('/')))
            writer.writeInside(path) { output ->
                block(output)
                done += output.position
            }
            files++
        }

        fun finish(folder: String): VitaExtraction {
            operation.report(1, 1)
            return VitaExtraction(folder, files)
        }
    }

    companion object {
        private const val HEADER_SIZE = 0x100
        private const val CONTENT_ID_LENGTH = 36
        private const val TITLE_ID_LENGTH = 9

        /** Number of the value with place and size of the file table. */
        private const val TABLE = 0x0DL
        private const val ITEM_SIZE = 32
        private const val MOST_ITEMS = 1 shl 20
        private const val MOST_NAME = 4096
        private const val MOST_SFO = 1 shl 20

        /** The files of one extraction have the same owner, so a few of them are enough for a check. */
        private const val MOST_CHECKS = 50
        private const val PACKAGE_FILES = "sce_sys/package/"
        private const val CONTENT = "USRDIR/CONTENT/"
        private const val PROGRAM = "USRDIR/CONTENT/EBOOT.PBP"
        private const val PSP_GAMES = "pspemu/PSP/GAME/"
        private const val PSP_THEMES = "pspemu/PSP/THEME/"
        private const val MOBILE_GAMES = "psm/"
        private val programNames = setOf(PROGRAM, "USRDIR/CONTENT/PBOOT.PBP", "USRDIR/CONTENT/PARAM.PBP")

        /** The keys of the console by their number in the header. Together with the counter they give the key of a package. */
        private val keys = mapOf(
            2 to parseHex("E31A70C9CE1DD72BF3C0622963F2ECCB")!!,
            3 to parseHex("423ACA3A2BD5649F9686ABAD6FD8801F")!!,
            4 to parseHex("AF07FD59652527BAF13389668B17D9EA")!!,
        )

        fun open(file: StorageFile): VitaPackageExtractor = open(file.open(), file.name)

        /** Also closes the source when this fails. */
        internal fun open(source: RandomSource, name: String): VitaPackageExtractor = source.closeOnError { opened ->
            val file = ReadAheadSource.of(opened)
            VitaPackageExtractor(file, NpPackage.open(file, name))
        }

        private fun damaged() = FormatException(t("The file table of the package is damaged."))
    }
}
