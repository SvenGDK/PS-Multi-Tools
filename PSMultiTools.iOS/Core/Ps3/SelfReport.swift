import Foundation

/// The header of a SELF file as text, in the layout of the program readself. The part that needs keys is not there.
enum SelfReport {
    /// Stands between the reports of several files.
    static let separator = "\n\n\n"

    /// Reports of several files.
    struct Result {
        /// The reports one below the other, each with the place of its file as title.
        let text: String
        /// One text for each file that cannot be read.
        let errors: [String]
    }

    static func of(_ files: [StorageFile], operation: Operation = Operation()) throws -> Result {
        var texts: [String] = []
        var errors: [String] = []
        for file in files {
            try operation.throwIfCancelled()
            do {
                texts.append("\(file.location)\n\n\(create(try SelfFile.read(file)))")
            } catch let error where error is UserException || error is IOException {
                errors.append(Texts.titled(file.name, describe(error)))
            }
        }
        return Result(text: texts.joined(separator: separator), errors: errors)
    }

    static func create(_ file: SelfFile) -> String {
        let lines = selfHeader(file) + controlInfo(file) + segments(file) + elfHeader(file.elf) + programHeaders(file) + sectionHeaders(file)
        return lines.joined(separator: "\n").trimEnd("\n")
    }

    static func programTypeName(_ type: Int) -> String {
        switch type {
        case 1: "level 0"
        case 2: "level 1"
        case 3: "level 2"
        case 4: "application"
        case 5: "isolated SPU module"
        case 6: "secure loader"
        case 8: "NP-DRM application"
        default: "unknown"
        }
    }

    static func keyRevisionName(_ revision: Int) -> String {
        switch revision {
        case 0: "Retail (Type 0)"
        case 1: "Retail"
        case 2: "Retail (Type 1)"
        case 0x8000...: "Devkit"
        default: "Retail (key \(hex(revision, digits: 2)))"
        }
    }

    static func elfTypeName(_ type: Int) -> String {
        switch type {
        case 0: "None"
        case 1: "Relocatable file"
        case 2: "Executable file"
        case 3: "Shared object file"
        case 4: "Core file"
        case 0xFFA4: "PRX module"
        default: "unknown"
        }
    }

    static func machineName(_ machine: Int) -> String {
        switch machine {
        case 20: "PowerPC"
        case 21: "PowerPC64"
        case 23: "SPE"
        default: "unknown"
        }
    }

    private static func selfHeader(_ file: SelfFile) -> [String] {
        let version = UInt(bitPattern: file.programVersion)
        let versionText = [version >> 48, version >> 32 & 0xFFFF, version & 0xFFFF_FFFF].map { String($0, radix: 16) }.joined(separator: ".")
        return [
            "SELF header",
            "  elf #1 offset:  \(long(file.elfOffset))",
            "  header len:     \(long(file.headerLength))",
            "  meta offset:    \(long(file.metadataOffset))",
            "  phdr offset:    \(long(file.programHeaderOffset &- file.elfOffset))",
            "  shdr offset:    \(long(file.sectionHeaderOffset &- file.elfOffset))",
            "  file size:      \(long(file.fileSize))",
            "  auth id:        \(long(file.authorityId))",
            "  vendor id:      \(short(file.vendorId))",
            "  info offset:    \(long(file.infoOffset))",
            "  sinfo offset:   \(long(file.segmentInfoOffset))",
            "  version offset: \(long(file.versionOffset))",
            "  control info:   \(long(file.controlOffset)) (\(long(file.controlSize)) bytes)",
            "  app version:    \(versionText)",
            "  SDK type:       \(keyRevisionName(file.keyRevision))",
            "  app type:       \(programTypeName(file.programType))",
            "",
        ]
    }

    private static func controlInfo(_ file: SelfFile) -> [String] {
        var lines = ["Control info"]
        for info in file.controlInfos {
            let data = info.data
            switch (info.type, data.count) {
            case (1, 0x30): lines += ["  control flags:", "    \(hash(data, 0x10, 0x10))"]
            case (2, 0x30): lines += ["  file digest:", "    \(hash(data, 0x10, 0x14))"]
            case (2, 0x40):
                let firmware = file.firmwareText.nilIfEmpty ?? String(UInt(bitPattern: data.i64be(0x38)))
                lines += ["  file digest:", "    \(hash(data, 0x10, 0x14))", "    \(hash(data, 0x24, 0x14))", "  required firmware: \(firmware)"]
            case (3, 0x90):
                lines += [
                    "  NPDRM info:",
                    "    magic: \(short(data.u32be(0x10)))",
                    "    version: \(short(data.u32be(0x14)))",
                    "    license type: \(short(data.u32be(0x18))) (\(licenseName(data.u32be(0x18))))",
                    "    app type: \(short(data.u32be(0x1C)))",
                    "    content_id: \(file.contentId)",
                    "    digest:    \(hash(data, 0x50, 0x10))",
                    "    invdigest: \(hash(data, 0x60, 0x10))",
                    "    xordigest: \(hash(data, 0x70, 0x10))",
                ]
            default:
                lines.append("  type \(info.type):")
                for i in stride(from: 0, to: data.count, by: 16) { lines.append("    \(hash(data, i, min(16, data.count - i)))") }
            }
        }
        return lines + [""]
    }

    private static func licenseName(_ type: Int) -> String {
        switch type {
        case 1: "network"
        case 2: "local"
        case 3: "free"
        default: "unknown"
        }
    }

    private static func segments(_ file: SelfFile) -> [String] {
        let lines = file.segments.map { segment in
            let compressed = ["[NO ]", "[YES]"].at(segment.compression - 1) ?? "[???]"
            let encrypted = ["[N/A]", "[YES]", "[NO ]"].at(segment.encryption) ?? "[???]"
            return "    \(long(segment.offset))  \(long(segment.size)) \(compressed)      \(short(segment.unknown1)) \(short(segment.unknown2)) \(encrypted)"
        }
        return ["Section header", "    offset             size              compressed unk1     unk2     encrypted"] + lines + [""]
    }

    private static func elfHeader(_ elf: ElfHeader) -> [String] {
        func address(_ value: Int) -> String { elf.is64Bit ? long(value) : short(value) }
        return [
            "ELF header",
            "  type:                                 \(elfTypeName(elf.type))",
            "  machine:                              \(machineName(elf.machine))",
            "  version:                              \(elf.version)",
            "  phdr offset:                          \(address(elf.programHeaders))",
            "  shdr offset:                          \(address(elf.sectionHeaders))",
            "  entry:                                \(address(elf.entry))",
            "  flags:                                \(short(elf.flags))",
            "  header size:                          \(short(elf.headerSize))",
            "  program header size:                  \(short(elf.programHeaderSize))",
            "  program headers:                      \(elf.programHeaderCount)",
            "  section header size:                  \(short(elf.sectionHeaderSize))",
            "  section headers:                      \(elf.sectionHeaderCount)",
            "  section header string table index:    \(elf.nameSection)",
            "",
        ]
    }

    private static let programHeaderTypes = ["NULL", "LOAD", "DYN", "INTPR", "NOTE", "SHLIB", "PHDR", "TLS"]

    private static func programHeaders(_ file: SelfFile) -> [String] {
        if file.programHeaders.isEmpty { return ["Program headers", "No program headers in this file.", ""] }
        let isWide = file.elf.is64Bit
        var lines = ["Program headers"]
        lines += isWide
            ? ["    type  offset            vaddr             paddr", "          memsize           filesize          PPU  SPE  RSX  align"]
            : ["    type  offset   vaddr    paddr    memsize  filesize  PPU  SPE  RSX  align"]
        for part in file.programHeaders {
            let type = (programHeaderTypes.at(part.type) ?? "?????").padStart(5)
            let rights = "\(rights(part.flags))  \(rights(part.flags >> 20))  \(rights(part.flags >> 24))"
            if isWide {
                lines.append("    \(type) \(long(part.offset)) \(long(part.virtualAddress)) \(long(part.physicalAddress))")
                lines.append("          \(long(part.memorySize)) \(long(part.fileSize)) \(rights)  \(long(part.alignment))")
            } else {
                let places = [part.offset, part.virtualAddress, part.physicalAddress, part.memorySize, part.fileSize].map(short).joined(separator: " ")
                lines.append("    \(type) \(places)  \(rights)  \(short(part.alignment))")
            }
        }
        return lines + [""]
    }

    private static let sectionTypes = ["NULL", "PROGBITS", "SYMTAB", "STRTAB", "RELA", "HASH", "DYNAMIC", "NOTE", "NOBITS", "REL", "SHLIB", "DYNSYM"]

    private static func sectionHeaders(_ file: SelfFile) -> [String] {
        guard let sections = file.sectionHeaders else { return ["Section headers", "The section headers are not part of the readable file."] }
        if sections.isEmpty { return ["Section headers", "No section headers in this file."] }
        let isWide = file.elf.is64Bit
        let title = isWide
            ? "  [Nr] Type      Addr              Off               Size              ES Flg Lk  Inf Al"
            : "  [Nr] Type      Addr     Off      Size     ES Flg Lk  Inf Al"
        return ["Section headers", title] + sections.enumerated().map { i, section in
            let type = (sectionTypes.at(section.type) ?? "????").padEnd(9)
            let flags = (section.flags & 1 != 0 ? "w" : " ") + (section.flags & 2 != 0 ? "a" : " ") + (section.flags & 4 != 0 ? "e" : " ")
            let places = [section.address, section.offset, section.size].map(isWide ? long : short).joined(separator: " ")
            let numbers = "\(number(section.link, 2))  \(number(section.info, 3)) \(number(section.alignment, 2))"
            return "  [\(number(i, 2))] \(type) \(places) \(number(section.entrySize, 2)) \(flags) \(numbers)"
        }
    }

    private static func rights(_ flags: Int) -> String { (flags & 4 != 0 ? "r" : "-") + (flags & 2 != 0 ? "w" : "-") + (flags & 1 != 0 ? "x" : "-") }

    private static func number(_ value: Int, _ digits: Int) -> String { String(UInt(bitPattern: value)).padStart(digits, "0") }

    /// A number with 32 bits.
    private static func short(_ value: Int) -> String { hex(value, digits: 8).lowercased() }

    /// A number with 64 bits.
    private static func long(_ value: Int) -> String { "\(short(value >> 32 & 0xFFFF_FFFF))_\(short(value & 0xFFFF_FFFF))" }

    private static func hash(_ data: [UInt8], _ offset: Int, _ count: Int) -> String { data.toHex(offset, count).lowercased().chunked(2).joined(separator: " ") }
}
