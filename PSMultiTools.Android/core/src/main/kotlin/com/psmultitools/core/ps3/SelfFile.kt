package com.psmultitools.core.ps3

import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.i64be
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.u16be
import com.psmultitools.core.io.u32be
import com.psmultitools.core.io.zeroTerminated
import com.psmultitools.core.text.t
import java.io.EOFException

/** One part of the program in a SELF file. */
data class SelfSegment(val offset: Long, val size: Long, val compression: Long, val encryption: Long, val unknown1: Long, val unknown2: Long) {
    val isCompressed: Boolean get() = compression == 2L

    val isEncrypted: Boolean get() = encryption == 1L
}

/** A block of additional data: 1 = control flags, 2 = digests and required firmware, 3 = NP-DRM data. */
class SelfControlInfo(val type: Long, val position: Long, val data: ByteArray)

data class ElfProgramHeader(
    val type: Long, val flags: Long, val offset: Long, val virtualAddress: Long, val physicalAddress: Long, val fileSize: Long, val memorySize: Long, val alignment: Long,
)

data class ElfSectionHeader(
    val name: Long, val type: Long, val flags: Long, val address: Long, val offset: Long, val size: Long, val link: Long, val info: Long, val alignment: Long, val entrySize: Long,
)

/** Header of an ELF file. */
data class ElfHeader(
    val is64Bit: Boolean, val type: Int, val machine: Int, val version: Long, val entry: Long, val programHeaders: Long, val sectionHeaders: Long, val flags: Long,
    val headerSize: Int, val programHeaderSize: Int, val programHeaderCount: Int, val sectionHeaderSize: Int, val sectionHeaderCount: Int, val nameSection: Int,
)

/** The readable header of a signed PS3 program (SELF, SPRX, EBOOT.BIN). Encrypted parts are not touched. Numbers with 64 bits have no sign. */
class SelfFile private constructor(private val file: RandomSource) {
    private val head = file.readAt(0, 0x70)

    /** Number of the key pair. 0x8000 marks programs for debug consoles, which are not encrypted. */
    val keyRevision: Int = head.u16be(8)
    val isDebug: Boolean get() = keyRevision and 0x8000 != 0
    val category: Int = head.u16be(0x0A)

    init {
        if (head.u32be(0) != MAGIC) throw UserException(t("This is not a signed PS3 program. It has no SCE header."))
        when (category) {
            1 -> {}
            2 -> throw UserException(t("This is a revoke list, not a program."))
            3 -> throw UserException(t("This is a system package, not a program."))
            else -> throw UserException(t("The file type {0} is unknown. Only SELF and SPRX files can be read.", category))
        }
        if (head.u32be(4) != 2L) throw UserException(t("This program is not for the PS3."))
    }

    val metadataOffset: Long = head.u32be(0x0C)
    val headerLength: Long = head.i64be(0x10)

    /** Size of the program without the header. */
    val fileSize: Long = head.i64be(0x18)
    val infoOffset: Long = head.i64be(0x28)
    val elfOffset: Long = head.i64be(0x30)
    val programHeaderOffset: Long = head.i64be(0x38)
    val sectionHeaderOffset: Long = head.i64be(0x40)
    val segmentInfoOffset: Long = head.i64be(0x48)
    val versionOffset: Long = head.i64be(0x50)
    val controlOffset: Long = head.i64be(0x58)
    val controlSize: Long = head.i64be(0x60)

    private val info = file.readAt(infoOffset, 0x18)
    val authorityId: Long = info.i64be(0)
    val vendorId: Long = info.u32be(8)

    /** 4 = application, 8 = NP-DRM application, others belong to the system. */
    val programType: Long = info.u32be(0x0C)
    val programVersion: Long = info.i64be(0x10)

    val elf: ElfHeader = readElf(file.readAt(elfOffset, 0x40))
    val controlInfos: List<SelfControlInfo> = readControlInfos()
    val segments: List<SelfSegment> = readSegments()
    val programHeaders: List<ElfProgramHeader> = readProgramHeaders()

    /** Null when they are outside of the readable file, which is normal for games. */
    val sectionHeaders: List<ElfSectionHeader>? = readSectionHeaders()

    private val digest: SelfControlInfo? get() = controlInfos.firstOrNull { it.type == 2L && it.data.size >= 0x40 }

    /** Position of the 8 bytes with the required firmware from the start of the file, or null when the program does not state one. */
    val firmwarePosition: Long? get() = digest?.let { it.position + 0x38 }

    /** Required firmware as decimal number: 42100 for 4.21. Null when the program does not state one. */
    val firmware: Long? get() = digest?.data?.i64be(0x38)?.takeIf { it != 0L }

    /** "4.21", or "" when the program does not state a firmware. */
    val firmwareText: String get() = firmware?.takeIf { it in 10_000 until 100_000 }?.let { "${it / 10_000}.${(it % 10_000 / 100).toString().padStart(2, '0')}" }.orEmpty()

    /** Content ID of NP-DRM programs, or "". */
    val contentId: String get() = controlInfos.firstOrNull { it.type == 3L && it.data.size >= 0x50 }?.data?.zeroTerminated(0x20, 0x30, Charsets.US_ASCII).orEmpty().replace('\uFFFD', '?')

    private fun readElf(data: ByteArray): ElfHeader {
        if (data.u32be(0) != 0x7F454C46L) throw UserException(t("The program is damaged: it has no ELF header."))
        return if (data[4].toInt() == 2) {
            ElfHeader(
                true, data.u16be(16), data.u16be(18), data.u32be(20), data.i64be(24), data.i64be(32), data.i64be(40), data.u32be(48),
                data.u16be(52), data.u16be(54), data.u16be(56), data.u16be(58), data.u16be(60), data.u16be(62),
            )
        } else {
            ElfHeader(
                false, data.u16be(16), data.u16be(18), data.u32be(20), data.u32be(24), data.u32be(28), data.u32be(32), data.u32be(36),
                data.u16be(40), data.u16be(42), data.u16be(44), data.u16be(46), data.u16be(48), data.u16be(50),
            )
        }
    }

    private fun readControlInfos(): List<SelfControlInfo> {
        val list = ArrayList<SelfControlInfo>()
        var position = 0L
        while (position.toULong() + 16u <= controlSize.toULong() && list.size < 32) {
            val start = file.readAt(controlOffset + position, 8)
            val size = start.u32be(4)
            if (size < 16 || (position + size).toULong() > controlSize.toULong() || size > 1 shl 16) break
            list += SelfControlInfo(start.u32be(0), controlOffset + position, file.readAt(controlOffset + position, size.toInt()))
            position += size
        }
        return list
    }

    private fun readSegments(): List<SelfSegment> {
        if (segmentInfoOffset == 0L) return emptyList()
        return readTable(segmentInfoOffset, elf.programHeaderCount, 0x20) { data, i ->
            SelfSegment(data.i64be(i), data.i64be(i + 8), data.u32be(i + 0x10), data.u32be(i + 0x1C), data.u32be(i + 0x14), data.u32be(i + 0x18))
        }
    }

    private fun readProgramHeaders(): List<ElfProgramHeader> =
        readTable(programHeaderOffset, elf.programHeaderCount, maxOf(if (elf.is64Bit) 0x38 else 0x20, elf.programHeaderSize)) { data, i ->
            if (elf.is64Bit) {
                ElfProgramHeader(data.u32be(i), data.u32be(i + 4), data.i64be(i + 8), data.i64be(i + 16), data.i64be(i + 24), data.i64be(i + 32), data.i64be(i + 40), data.i64be(i + 48))
            } else {
                ElfProgramHeader(data.u32be(i), data.u32be(i + 24), data.u32be(i + 4), data.u32be(i + 8), data.u32be(i + 12), data.u32be(i + 16), data.u32be(i + 20), data.u32be(i + 28))
            }
        }

    private fun readSectionHeaders(): List<ElfSectionHeader>? {
        if (elf.sectionHeaderCount == 0) return emptyList()
        val step = maxOf(if (elf.is64Bit) 0x40 else 0x28, elf.sectionHeaderSize)
        val size = minOf(elf.sectionHeaderCount, MAX_HEADERS).toLong() * step
        if (sectionHeaderOffset <= 0 || sectionHeaderOffset > file.size - size) return null
        return readTable(sectionHeaderOffset, elf.sectionHeaderCount, step) { data, i ->
            if (elf.is64Bit) {
                ElfSectionHeader(
                    data.u32be(i), data.u32be(i + 4), data.i64be(i + 8), data.i64be(i + 16), data.i64be(i + 24), data.i64be(i + 32), data.u32be(i + 40), data.u32be(i + 44),
                    data.i64be(i + 48), data.i64be(i + 56),
                )
            } else {
                ElfSectionHeader(
                    data.u32be(i), data.u32be(i + 4), data.u32be(i + 8), data.u32be(i + 12), data.u32be(i + 16), data.u32be(i + 20), data.u32be(i + 24), data.u32be(i + 28),
                    data.u32be(i + 32), data.u32be(i + 36),
                )
            }
        }
    }

    /** Reads the entries of a table. [entry] gets the data and the place of its entry. */
    private inline fun <T> readTable(position: Long, count: Int, step: Int, entry: (ByteArray, Int) -> T): List<T> {
        val used = minOf(count, MAX_HEADERS)
        val data = file.readAt(position, used * step)
        return (0 until used).map { entry(data, it * step) }
    }

    companion object {
        /** The "SCE" signature. */
        const val MAGIC = 0x53434500L
        private const val MAX_HEADERS = 512

        /** Reads the header of a program. The positions in it count from the start of the source. */
        fun read(source: RandomSource): SelfFile = try {
            SelfFile(source)
        } catch (error: EOFException) {
            throw UserException(t("The program is damaged or incomplete: its header points outside of the file."), error)
        }

        fun read(file: StorageFile): SelfFile = file.open().use { read(it) }
    }
}
