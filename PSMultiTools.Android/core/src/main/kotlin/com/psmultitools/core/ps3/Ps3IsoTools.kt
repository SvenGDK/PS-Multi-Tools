package com.psmultitools.core.ps3

import com.psmultitools.core.discs.CachedSource
import com.psmultitools.core.discs.DiscEntry
import com.psmultitools.core.discs.two
import com.psmultitools.core.formats.SfoFile
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.FolderWriter
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.copyTo
import com.psmultitools.core.io.fileAt
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.i64be
import com.psmultitools.core.io.putI64be
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.requireSpace
import com.psmultitools.core.io.u16be
import com.psmultitools.core.io.u16le
import com.psmultitools.core.io.u32be
import com.psmultitools.core.io.u32le
import com.psmultitools.core.io.zeroTerminated
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import java.io.EOFException

/** What [Ps3IsoTools.patch] has changed. */
class Ps3PatchResult(val parametersChanged: Boolean, val programs: List<String>)

/** Extracts PS3 disc images and changes the firmware they ask for. */
object Ps3IsoTools {
    /** Firmware versions a disc can be changed to. */
    val patchVersions: List<String> = listOf("4.21", "4.25", "4.30", "4.31", "4.40", "4.41", "4.46", "4.50", "4.53", "4.55", "4.60")

    /** Programs up to this version can be changed. */
    private const val HIGHEST_VERSION = 49000L

    /** Smaller files are read together with their neighbours. */
    private const val SMALL_FILE = 1 shl 20

    /**
     * Extracts all files.
     * @param folder Folder for the content.
     * @param splitLargeFiles Writes files over 4 GB in parts (.66600, .66601 ...) for FAT32 drives. Backup managers read such games.
     * @return Number of files.
     */
    fun extract(iso: Ps3Iso, folder: StorageFolder, splitLargeFiles: Boolean, operation: Operation): Int {
        operation.begin(t("Reading the file list"))
        val entries = iso.allEntries()
        val total = entries.sumOf { it.size }
        folder.requireSpace(total)
        val oldParts = findOldParts(folder, entries, operation)
        val writer = FolderWriter(folder)
        for (entry in entries) if (entry.isFolder) {
            operation.throwIfCancelled()
            writer.folder(entry.path)
        }

        var done = 0L
        var count = 0
        val small = CachedSource(iso.data, SMALL_FILE, 2)
        // Reading in the order of the disc is faster than in the order of the names.
        for (entry in entries.filter { !it.isFolder }.sortedBy { it.firstSector }) {
            val source = if (entry.size < SMALL_FILE) entry.openIn(small) else iso.openFile(entry)
            var parts = 0
            if (splitLargeFiles && entry.size >= SplitFiles.GAME_FILE_LIMIT) {
                parts = extractInParts(source, writer, entry, operation, done, total)
                // An earlier extraction may have written the complete file.
                folder.fileAt(placeOf(entry))?.delete()
            } else {
                writer.write(entry.path) { source.copyTo(it, operation, 0, entry.size, done, maxOf(1, total), t("Extracting {0}", entry.name)) }
            }
            for (old in oldParts[placeOf(entry).lowercase()].orEmpty()) if (old.number >= parts) old.file.delete()
            operation.log(Texts.listOf(listOf(entry.path, ByteSize.format(entry.size))))
            done += entry.size
            count++
        }
        operation.report(1, 1)
        return count
    }

    /**
     * Changes the required firmware in PARAM.SFO and in the plain header of all programs when it is higher than [version].
     * Nothing is written when one of the programs cannot be changed.
     * @param iso An image that was opened for writing.
     * @param version One of [patchVersions], for example "4.21".
     */
    fun patch(iso: Ps3Iso, version: String, operation: Operation): Ps3PatchResult {
        if (iso.isEncrypted == true) throw UserException(t("The image is encrypted. Decrypt it first, then change the firmware version."))
        val (major, minor) = version.split('.').map { it.toInt() }
        val firmware = major * 10000L + minor * 100
        val text = "${two(major)}.${two(minor)}00"

        operation.begin(t("Reading the programs"))
        val changes = mutableListOf<Change>()
        val programs = mutableListOf<String>()
        var parameters = false
        val entries = iso.allEntries().filter { !it.isFolder }
        entries.forEachIndexed { i, entry ->
            operation.report(i.toLong(), entries.size.toLong(), entry.path)
            if (entry.name.equals("PARAM.SFO", ignoreCase = true)) {
                val field = findVersionField(iso, entry, text) ?: return@forEachIndexed
                changes += Change(field.position, text.toByteArray(), t("{0}: {1} becomes {2}", entry.path, field.old, text))
                parameters = true
            } else if (isProgram(entry.name)) {
                val program = readFirmware(iso, entry)?.takeIf { it.firmware > firmware } ?: return@forEachIndexed
                if (program.firmware > HIGHEST_VERSION) throw UserException(t("{0} needs firmware {1}. Programs for firmware above 4.90 cannot be changed.", entry.path, program.firmwareText))
                changes += Change(positionOf(entry, program.position), ByteArray(8).also { it.putI64be(0, firmware) }, t("{0}: {1} becomes {2}", entry.path, program.firmwareText, version))
                programs += entry.path
            }
        }

        operation.throwIfCancelled()
        for (change in changes) {
            iso.write(change.position, change.data)
            operation.log(change.message)
        }
        operation.report(1, 1)
        return Ps3PatchResult(parameters, programs)
    }

    private class Change(val position: Long, val data: ByteArray, val message: String)

    private class VersionField(val position: Long, val old: String)

    private fun isProgram(name: String): Boolean = name.equals("EBOOT.BIN", ignoreCase = true) || FileNames.extension(name) in setOf(".self", ".sprx")

    /** The position of PS3_SYSTEM_VER in the image when its value is higher than the wanted one. */
    private fun findVersionField(iso: Ps3Iso, entry: DiscEntry, wanted: String): VersionField? {
        if (entry.size > 1 shl 20) return null
        val data = entry.readFrom(iso.data, entry.size.toInt())
        val field = SfoFile.tryParse(data)?.find("PS3_SYSTEM_VER")?.takeIf { !it.isNumber } ?: return null
        if (field.text <= wanted || field.maxLength < wanted.length) return null
        // The value table is searched, so everything else in the file stays as it is.
        return VersionField(positionOf(entry, offsetOf(data, "PS3_SYSTEM_VER")), field.text)
    }

    /** Position of a value in PARAM.SFO. The file was read before, so its tables are not damaged. */
    private fun offsetOf(sfo: ByteArray, key: String): Long {
        val keys = sfo.u32le(8).toInt()
        for (i in 0 until sfo.u32le(16).toInt()) {
            val index = 20 + i * 16
            if (sfo.zeroTerminated(keys + sfo.u16le(index), 64) == key) return sfo.u32le(12) + sfo.u32le(index + 12)
        }
        throw UserException(t("The PARAM.SFO file is damaged."))
    }

    private fun readFirmware(iso: Ps3Iso, entry: DiscEntry): ProgramFirmware? {
        val source = iso.openFile(entry)
        // Unsigned programs and other files with these names have nothing to change.
        if (entry.size < 0x70 || !source.readAt(0, 4).hasAt(0, "SCE\u0000")) return null
        return ProgramFirmware.read(CachedSource(source))
    }

    private fun positionOf(entry: DiscEntry, offset: Long): Long {
        var left = offset
        for (part in entry.parts) {
            if (left < part.length) return part.offset + left
            left -= part.length
        }
        throw EOFException()
    }

    /** @return Number of parts. */
    private fun extractInParts(source: RandomSource, writer: FolderWriter, entry: DiscEntry, operation: Operation, done: Long, total: Long): Int {
        val positions = 0 until entry.size step SplitFiles.GAME_FILE_PART_SIZE
        for ((part, position) in positions.withIndex()) {
            val length = minOf(SplitFiles.GAME_FILE_PART_SIZE, entry.size - position)
            writer.write("${entry.path}.666${two(part)}") { source.copyTo(it, operation, position, length, done + position, total, t("Extracting {0}, part {1}", entry.name, part + 1)) }
        }
        return positions.count()
    }

    private class OldPart(val number: Int, val file: StorageFile)

    /**
     * The parts of split files that an earlier extraction has left in a folder, by the place of the complete file in small letters. Backup managers would read them together
     * with the new files. Files of the image itself can have such a name, too, and are no old parts.
     */
    private fun findOldParts(folder: StorageFolder, entries: List<DiscEntry>, operation: Operation): Map<String, List<OldPart>> {
        val own = entries.mapTo(HashSet()) { placeOf(it).lowercase() }
        val parts = HashMap<String, MutableList<OldPart>>()
        fun search(folder: StorageFolder, prefix: String) {
            operation.throwIfCancelled()
            for (entry in folder.list()) {
                val place = prefix + entry.name.lowercase()
                // Nothing is written into other folders, so they do not matter.
                if (entry is StorageFolder && place in own) search(entry, "$place/")
                if (entry is StorageFile && place !in own) SplitFiles.gamePartOf(place)?.let { parts.getOrPut(it.whole) { ArrayList() } += OldPart(it.number, entry) }
            }
        }
        search(folder, "")
        return parts
    }

    /** The path of a file below the target folder. Names that a drive cannot store look different there. */
    private fun placeOf(entry: DiscEntry): String = FileNames.partsInside(entry.path).joinToString("/")
}

/**
 * The firmware that a signed PS3 program (SELF, SPRX, EBOOT.BIN) asks for. It is in the readable header, encrypted parts are not touched.
 * @property firmware Required firmware as decimal number: 42100 for 4.21.
 * @property position Position of its 8 bytes in the program.
 */
private class ProgramFirmware(val firmware: Long, val position: Long) {
    val firmwareText: String get() = if (firmware in 10000 until 100000) "${firmware / 10000}.${two((firmware % 10000 / 100).toInt())}" else ""

    companion object {
        private const val MAX_HEADERS = 512

        /** Null when the program states no firmware. Fails for damaged programs, because nothing may be changed in them. */
        fun read(file: RandomSource): ProgramFirmware? = try {
            check(file)
            find(file)
        } catch (error: EOFException) {
            throw UserException(t("The program is damaged or incomplete: its header points outside of the file."), error)
        }

        private fun check(file: RandomSource) {
            val head = file.readAt(0, 0x70)
            when (val category = head.u16be(0x0A)) {
                1 -> {}
                2 -> throw UserException(t("This is a revoke list, not a program."))
                3 -> throw UserException(t("This is a system package, not a program."))
                else -> throw UserException(t("The file type {0} is unknown. Only SELF and SPRX files can be read.", category))
            }
            if (head.u32be(4) != 2L) throw UserException(t("This program is not for the PS3."))
            file.readAt(head.i64be(0x28), 0x18)
            val elf = file.readAt(head.i64be(0x30), 0x40)
            if (!elf.hasAt(0, "\u007FELF")) throw UserException(t("The program is damaged: it has no ELF header."))
            val is64Bit = elf[4] == 2.toByte()
            val count = minOf(elf.u16be(if (is64Bit) 56 else 44), MAX_HEADERS)
            val size = maxOf(if (is64Bit) 0x38 else 0x20, elf.u16be(if (is64Bit) 54 else 42))
            requireInside(file, head.i64be(0x38), count * size.toLong())
            if (head.i64be(0x48) != 0L) requireInside(file, head.i64be(0x48), count * 0x20L)
        }

        /** Looks through the additional data. The block with the number 2 has digests and the required firmware. */
        private fun find(file: RandomSource): ProgramFirmware? {
            val head = file.readAt(0, 0x70)
            val start = head.i64be(0x58)
            val end = head.i64be(0x60)
            var position = 0L
            var found: ProgramFirmware? = null
            repeat(32) {
                if (end - position < 16) return found
                val block = file.readAt(start + position, 8)
                val size = block.u32be(4)
                if (size < 16 || size > end - position || size > 1 shl 16) return found
                requireInside(file, start + position, size)
                if (found == null && block.u32be(0) == 2L && size >= 0x40) {
                    val value = file.readAt(start + position + 0x38, 8).i64be(0)
                    if (value == 0L) return null
                    found = ProgramFirmware(value, start + position + 0x38)
                }
                position += size
            }
            return found
        }

        private fun requireInside(file: RandomSource, offset: Long, count: Long) {
            if (offset < 0 || offset > file.size - count) throw EOFException()
        }
    }
}
