package com.psmultitools.core.ps3

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.i64be
import com.psmultitools.core.io.u32be
import com.psmultitools.core.text.Texts
import java.io.IOException

/** The header of a SELF file as text, in the layout of the program readself. The part that needs keys is not there. */
object SelfReport {
    /** Stands between the reports of several files. */
    const val SEPARATOR = "\n\n\n"

    /**
     * Reports of several files.
     * @property text The reports one below the other, each with the place of its file as title.
     * @property errors One text for each file that cannot be read.
     */
    class Result(val text: String, val errors: List<String>)

    fun of(files: List<StorageFile>, operation: Operation = Operation()): Result {
        val texts = ArrayList<String>()
        val errors = ArrayList<String>()
        for (file in files) {
            operation.throwIfCancelled()
            try {
                texts += "${file.location}\n\n${create(SelfFile.read(file))}"
            } catch (error: Exception) {
                if (error !is UserException && error !is IOException && error !is SecurityException) throw error
                errors += Texts.titled(file.name, describe(error))
            }
        }
        return Result(texts.joinToString(SEPARATOR), errors)
    }

    fun create(self: SelfFile): String {
        val text = Lines()
        addSelfHeader(text, self)
        addControlInfo(text, self)
        addSegments(text, self)
        addElfHeader(text, self.elf)
        addProgramHeaders(text, self)
        addSectionHeaders(text, self)
        return text.toString()
    }

    fun programTypeName(type: Long): String = when (type) {
        1L -> "level 0"
        2L -> "level 1"
        3L -> "level 2"
        4L -> "application"
        5L -> "isolated SPU module"
        6L -> "secure loader"
        8L -> "NP-DRM application"
        else -> "unknown"
    }

    fun keyRevisionName(revision: Int): String = when {
        revision == 0 -> "Retail (Type 0)"
        revision == 1 -> "Retail"
        revision == 2 -> "Retail (Type 1)"
        revision >= 0x8000 -> "Devkit"
        else -> "Retail (key ${hex(revision.toLong(), 2).uppercase()})"
    }

    fun elfTypeName(type: Int): String = when (type) {
        0 -> "None"
        1 -> "Relocatable file"
        2 -> "Executable file"
        3 -> "Shared object file"
        4 -> "Core file"
        0xFFA4 -> "PRX module"
        else -> "unknown"
    }

    fun machineName(machine: Int): String = when (machine) {
        20 -> "PowerPC"
        21 -> "PowerPC64"
        23 -> "SPE"
        else -> "unknown"
    }

    private fun addSelfHeader(text: Lines, self: SelfFile) {
        val version = self.programVersion
        text.add("SELF header")
            .add("  elf #1 offset:  ${long(self.elfOffset)}")
            .add("  header len:     ${long(self.headerLength)}")
            .add("  meta offset:    ${long(self.metadataOffset)}")
            .add("  phdr offset:    ${long(self.programHeaderOffset - self.elfOffset)}")
            .add("  shdr offset:    ${long(self.sectionHeaderOffset - self.elfOffset)}")
            .add("  file size:      ${long(self.fileSize)}")
            .add("  auth id:        ${long(self.authorityId)}")
            .add("  vendor id:      ${hex(self.vendorId)}")
            .add("  info offset:    ${long(self.infoOffset)}")
            .add("  sinfo offset:   ${long(self.segmentInfoOffset)}")
            .add("  version offset: ${long(self.versionOffset)}")
            .add("  control info:   ${long(self.controlOffset)} (${long(self.controlSize)} bytes)")
            .add("  app version:    ${hex(version ushr 48, 1)}.${hex(version ushr 32 and 0xFFFF, 1)}.${hex(version and 0xFFFFFFFF, 1)}")
            .add("  SDK type:       ${keyRevisionName(self.keyRevision)}")
            .add("  app type:       ${programTypeName(self.programType)}")
            .add()
    }

    private fun addControlInfo(text: Lines, self: SelfFile) {
        text.add("Control info")
        for (info in self.controlInfos) {
            val data = info.data
            if (info.type == 1L && data.size == 0x30) {
                text.add("  control flags:").add("    ${hash(data, 0x10, 0x10)}")
            } else if (info.type == 2L && (data.size == 0x30 || data.size == 0x40)) {
                text.add("  file digest:").add("    ${hash(data, 0x10, 0x14)}")
                if (data.size == 0x40) {
                    val firmware = self.firmwareText.ifEmpty { java.lang.Long.toUnsignedString(data.i64be(0x38)) }
                    text.add("    ${hash(data, 0x24, 0x14)}").add("  required firmware: $firmware")
                }
            } else if (info.type == 3L && data.size == 0x90) {
                text.add("  NPDRM info:")
                    .add("    magic: ${hex(data.u32be(0x10))}")
                    .add("    version: ${hex(data.u32be(0x14))}")
                    .add("    license type: ${hex(data.u32be(0x18))} (${licenseName(data.u32be(0x18))})")
                    .add("    app type: ${hex(data.u32be(0x1C))}")
                    .add("    content_id: ${self.contentId}")
                    .add("    digest:    ${hash(data, 0x50, 0x10)}")
                    .add("    invdigest: ${hash(data, 0x60, 0x10)}")
                    .add("    xordigest: ${hash(data, 0x70, 0x10)}")
            } else {
                text.add("  type ${info.type}:")
                for (i in data.indices step 16) text.add("    ${hash(data, i, minOf(16, data.size - i))}")
            }
        }
        text.add()
    }

    private fun licenseName(type: Long): String = when (type) {
        1L -> "network"
        2L -> "local"
        3L -> "free"
        else -> "unknown"
    }

    private fun addSegments(text: Lines, self: SelfFile) {
        text.add("Section header").add("    offset             size              compressed unk1     unk2     encrypted")
        for (segment in self.segments) {
            val compressed = when (segment.compression) {
                1L -> "[NO ]"
                2L -> "[YES]"
                else -> "[???]"
            }
            val encrypted = when (segment.encryption) {
                0L -> "[N/A]"
                1L -> "[YES]"
                2L -> "[NO ]"
                else -> "[???]"
            }
            text.add("    ${long(segment.offset)}  ${long(segment.size)} $compressed      ${hex(segment.unknown1)} ${hex(segment.unknown2)} $encrypted")
        }
        text.add()
    }

    private fun addElfHeader(text: Lines, elf: ElfHeader) {
        fun address(value: Long): String = if (elf.is64Bit) long(value) else hex(value)
        text.add("ELF header")
            .add("  type:                                 ${elfTypeName(elf.type)}")
            .add("  machine:                              ${machineName(elf.machine)}")
            .add("  version:                              ${elf.version}")
            .add("  phdr offset:                          ${address(elf.programHeaders)}")
            .add("  shdr offset:                          ${address(elf.sectionHeaders)}")
            .add("  entry:                                ${address(elf.entry)}")
            .add("  flags:                                ${hex(elf.flags)}")
            .add("  header size:                          ${hex(elf.headerSize.toLong())}")
            .add("  program header size:                  ${hex(elf.programHeaderSize.toLong())}")
            .add("  program headers:                      ${elf.programHeaderCount}")
            .add("  section header size:                  ${hex(elf.sectionHeaderSize.toLong())}")
            .add("  section headers:                      ${elf.sectionHeaderCount}")
            .add("  section header string table index:    ${elf.nameSection}")
            .add()
    }

    private fun addProgramHeaders(text: Lines, self: SelfFile) {
        text.add("Program headers")
        if (self.programHeaders.isEmpty()) {
            text.add("No program headers in this file.").add()
            return
        }
        val wide = self.elf.is64Bit
        if (wide) text.add("    type  offset            vaddr             paddr").add("          memsize           filesize          PPU  SPE  RSX  align")
        else text.add("    type  offset   vaddr    paddr    memsize  filesize  PPU  SPE  RSX  align")
        val types = listOf("NULL", "LOAD", "DYN", "INTPR", "NOTE", "SHLIB", "PHDR", "TLS")
        for (part in self.programHeaders) {
            val type = nameOf(part.type, types, "?????").padStart(5)
            val rights = "${rights(part.flags)}  ${rights(part.flags ushr 20)}  ${rights(part.flags ushr 24)}"
            if (wide) {
                text.add("    $type ${long(part.offset)} ${long(part.virtualAddress)} ${long(part.physicalAddress)}")
                    .add("          ${long(part.memorySize)} ${long(part.fileSize)} $rights  ${long(part.alignment)}")
            } else {
                text.add(
                    "    $type ${hex(part.offset)} ${hex(part.virtualAddress)} ${hex(part.physicalAddress)} ${hex(part.memorySize)} ${hex(part.fileSize)}  $rights  ${hex(part.alignment)}",
                )
            }
        }
        text.add()
    }

    private fun addSectionHeaders(text: Lines, self: SelfFile) {
        text.add("Section headers")
        val sections = self.sectionHeaders
        if (sections == null) {
            text.add("The section headers are not part of the readable file.")
            return
        }
        if (sections.isEmpty()) {
            text.add("No section headers in this file.")
            return
        }
        val wide = self.elf.is64Bit
        text.add(if (wide) "  [Nr] Type      Addr              Off               Size              ES Flg Lk  Inf Al" else "  [Nr] Type      Addr     Off      Size     ES Flg Lk  Inf Al")
        val types = listOf("NULL", "PROGBITS", "SYMTAB", "STRTAB", "RELA", "HASH", "DYNAMIC", "NOTE", "NOBITS", "REL", "SHLIB", "DYNSYM")
        sections.forEachIndexed { i, section ->
            val type = nameOf(section.type, types, "????").padEnd(9)
            val flags = "${if (section.flags and 1 != 0L) 'w' else ' '}${if (section.flags and 2 != 0L) 'a' else ' '}${if (section.flags and 4 != 0L) 'e' else ' '}"
            val places = if (wide) "${long(section.address)} ${long(section.offset)} ${long(section.size)}" else "${hex(section.address)} ${hex(section.offset)} ${hex(section.size)}"
            text.add("  [${number(i.toLong(), 2)}] $type $places ${number(section.entrySize, 2)} $flags ${number(section.link, 2)}  ${number(section.info, 3)} ${number(section.alignment, 2)}")
        }
    }

    private fun nameOf(type: Long, names: List<String>, unknown: String): String = if (type < names.size) names[type.toInt()] else unknown

    private fun rights(flags: Long): String = "${if (flags and 4 != 0L) 'r' else '-'}${if (flags and 2 != 0L) 'w' else '-'}${if (flags and 1 != 0L) 'x' else '-'}"

    private fun number(value: Long, digits: Int): String = java.lang.Long.toUnsignedString(value).padStart(digits, '0')

    private fun hex(value: Long, digits: Int = 8): String = value.toString(16).padStart(digits, '0')

    private fun long(value: Long): String = "${hex(value ushr 32)}_${hex(value and 0xFFFFFFFF)}"

    private fun hash(data: ByteArray, offset: Int, count: Int): String = (offset until offset + count).joinToString(" ") { hex(data[it].toLong() and 0xFF, 2) }

    private class Lines {
        private val text = StringBuilder()

        fun add(line: String = ""): Lines {
            text.append(line).append('\n')
            return this
        }

        override fun toString(): String = text.toString().trimEnd('\n')
    }
}
