package com.psmultitools.core.packages

import com.psmultitools.core.formats.SfoFile
import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.copyTo
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.i32le
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.requireSpace
import com.psmultitools.core.io.u32le
import com.psmultitools.core.io.write
import com.psmultitools.core.io.zeroTerminated
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import java.io.Closeable

/** One of the eight parts of a PBP file. Missing parts have the size 0. */
data class PbpSection(val name: String, val offset: Long, val size: Long) {
    val isEmpty: Boolean get() = size == 0L
}

/** What the last part (DATA.PSAR) of a PBP file holds. */
enum class PbpContent(private val text: String) {
    /** No data, as in most homebrew. */
    None(mark("Program without disc data")),

    /** A PSP disc image from the PlayStation Store or from an ISO converter. */
    PspDisc(mark("PSP disc image")),

    /** One PS1 disc. */
    Ps1Disc(mark("PS1 disc")),

    /** Several PS1 discs. */
    Ps1Discs(mark("PS1 game with several discs")),

    /** System software of the PSP. */
    Firmware(mark("PSP system software")),

    Other(mark("Other data")),
    ;

    val label: String get() = t(text)
}

/** PBP file of the PSP (EBOOT.PBP): a header with eight offsets, then the parts one after the other without gaps. The source is closed with this object. */
class PbpFile private constructor(private val source: RandomSource, name: String) : Closeable {
    val version: Long

    val size: Long = source.size

    /** The eight parts in the order of [names]. */
    val sections: List<PbpSection>

    init {
        val head = source.readUpTo(0, HEADER_SIZE)
        if (head.size < HEADER_SIZE || head.i32le(0) != MAGIC) throw UserException(t("{0} is not a PBP file.", name))
        version = head.u32le(4)
        sections = names.mapIndexed { i, part ->
            val start = head.u32le(8 + i * 4)
            val end = if (i + 1 < names.size) head.u32le(12 + i * 4) else size
            if (start < HEADER_SIZE || end < start || end > size) throw FormatException(t("{0} is damaged or incomplete: {1} lies outside of the file.", name, part))
            PbpSection(part, start, end - start)
        }
    }

    /** Tells the kind of game by the first bytes of DATA.PSAR. */
    val content: PbpContent
        get() {
            val section = this["DATA.PSAR"]
            if (section.isEmpty) return PbpContent.None
            val head = source.readUpTo(section.offset, minOf(16, section.size).toInt())
            return when {
                head.hasAt(0, "NPUMDIMG") -> PbpContent.PspDisc
                head.hasAt(0, "PSISOIMG") -> PbpContent.Ps1Disc
                head.hasAt(0, "PSTITLEIMG") -> PbpContent.Ps1Discs
                head.hasAt(0, "PSAR") -> PbpContent.Firmware
                else -> PbpContent.Other
            }
        }

    /** A part by its name, for example "ICON0.PNG". */
    operator fun get(name: String): PbpSection = sections.first { it.name.equals(name, ignoreCase = true) }

    /** A part in memory, or null when it is empty or larger than [maxSize]. */
    fun read(name: String, maxSize: Int = 16 shl 20): ByteArray? = this[name].takeIf { !it.isEmpty && it.size <= maxSize }?.let { source.readAt(it.offset, it.size.toInt()) }

    /** The first bytes of a part. */
    fun readStart(name: String, count: Int): ByteArray = this[name].let { source.readUpTo(it.offset, minOf(count.toLong(), it.size).toInt()) }

    /** The parameters of the game, or null when they are missing or damaged. */
    fun readSfo(): SfoFile? = read("PARAM.SFO", 1 shl 20)?.let { SfoFile.tryParse(it) }

    /** Id of the disc inside: from the image header of PSP games, else from the parameters. */
    val discId: String
        get() {
            // The image header starts with "NPUMDIMG", two numbers and the content ID, for example UP0000-ULUS10001_00-0000000000000000.
            if (content == PbpContent.PspDisc) {
                val contentId = readStart("DATA.PSAR", 0x40).zeroTerminated(0x10, 0x30, Charsets.US_ASCII)
                if (contentId.length >= 16) return NpPackage.titleIdOf(contentId)
            }
            return readSfo()?.text("DISC_ID").orEmpty().replace("-", "")
        }

    /** Writes all parts that are not empty into a folder and returns them. */
    fun extract(target: StorageFolder, operation: Operation): List<PbpSection> {
        val chosen = sections.filter { !it.isEmpty }
        val total = maxOf(1, chosen.sumOf { it.size })
        target.requireSpace(total)
        var done = 0L
        for (section in chosen) {
            target.write(section.name) { source.copyTo(it, operation, section.offset, section.size, done, total, t("Writing {0}", section.name)) }
            done += section.size
        }
        operation.report(1, 1)
        return chosen
    }

    override fun close() = source.close()

    companion object {
        private const val MAGIC = 0x50425000
        private const val USUAL_VERSION = 0x00010000
        private const val HEADER_SIZE = 0x28

        /** Names of the parts in the order of the file. */
        val names: List<String> = listOf("PARAM.SFO", "ICON0.PNG", "ICON1.PMF", "PIC0.PNG", "PIC1.PNG", "SND0.AT3", "DATA.PSP", "DATA.PSAR")

        fun open(file: StorageFile): PbpFile = open(file.open(), file.name)

        /** Reads a PBP file inside of another file, for example of a package. The source is also closed when this fails. */
        fun open(source: RandomSource, name: String): PbpFile = source.closeOnError { PbpFile(it, name) }

        /** The parts that are not empty, for a PBP file inside of a package. An empty list when the data is no PBP file. The source stays open. */
        internal fun partsOf(source: RandomSource): List<PbpSection> = try {
            PbpFile(source, "EBOOT.PBP").sections.filter { !it.isEmpty }
        } catch (_: UserException) {
            emptyList()
        }

        /**
         * Builds a PBP file with the name [name] in the folder [target].
         * @param files The eight parts in the order of [names]. Null for an empty part.
         */
        fun pack(files: List<StorageFile?>, target: StorageFolder, name: String, operation: Operation): StorageFile {
            require(files.size == names.size) { "${names.size} files are needed." }
            val sizes = files.map { it?.size ?: 0 }
            val total = HEADER_SIZE + sizes.sum()
            // The offsets are 32-bit numbers. Only the end of the last part may lie behind this border.
            if (total - sizes.last() > 0xFFFFFFFFL) throw UserException(t("The files are too large for a PBP file. All parts before DATA.PSAR together must be smaller than 4 GB."))

            val header = ByteArray(HEADER_SIZE)
            header.putI32le(0, MAGIC)
            header.putI32le(4, USUAL_VERSION)
            var offset = HEADER_SIZE.toLong()
            sizes.forEachIndexed { i, size ->
                header.putI32le(8 + i * 4, offset.toInt())
                offset += size
            }

            target.requireSpace(total)
            val written = target.write(name) { output ->
                output.write(header)
                var done = HEADER_SIZE.toLong()
                files.forEachIndexed { i, file ->
                    if (file == null || sizes[i] == 0L) return@forEachIndexed
                    file.open().use { it.copyTo(output, operation, 0, sizes[i], done, total, t("Adding {0}", names[i])) }
                    done += sizes[i]
                }
            }
            operation.report(1, 1)
            return written
        }

        /** Checks that a file fits to its part, so a wrong choice is found before packing. Null when it fits. */
        fun checkPart(name: String, file: StorageFile): String? {
            val head = file.open().use { it.readUpTo(0, 16) }
            if (head.isEmpty()) return t("This file is empty.")
            return when (name.uppercase()) {
                "PARAM.SFO" -> if (head.hasAt(0, "\u0000PSF")) null else t("This is not a PARAM.SFO file.")
                "ICON0.PNG", "PIC0.PNG", "PIC1.PNG" -> if (head.hasAt(0, "\u0089PNG")) null else t("This is not a PNG picture.")
                "ICON1.PMF" -> if (head.hasAt(0, "PSMF")) null else t("This is not a PMF video.")
                "SND0.AT3" -> if (head.hasAt(0, "RIFF")) null else t("This is not an ATRAC3 sound file.")
                "DATA.PSP" -> if (listOf("~PSP", "~SCE", "\u007FELF").any { head.hasAt(0, it) }) null else t("This is not a PSP program. It has to start with ~PSP or ELF.")
                else -> null
            }
        }
    }
}
