import Foundation

/// One of the eight parts of a PBP file. Missing parts have the size 0.
struct PbpSection: Hashable {
    let name: String
    let offset: Int
    let size: Int

    var isEmpty: Bool { size == 0 }
}

/// What the last part (DATA.PSAR) of a PBP file holds.
enum PbpContent {
    /// No data, as in most homebrew.
    case none
    /// A PSP disc image from the PlayStation Store or from an ISO converter.
    case pspDisc
    /// One PS1 disc.
    case ps1Disc
    /// Several PS1 discs.
    case ps1Discs
    /// System software of the PSP.
    case firmware
    case other

    var label: String {
        switch self {
        case .none: t("Program without disc data")
        case .pspDisc: t("PSP disc image")
        case .ps1Disc: t("PS1 disc")
        case .ps1Discs: t("PS1 game with several discs")
        case .firmware: t("PSP system software")
        case .other: t("Other data")
        }
    }
}

/// PBP file of the PSP (EBOOT.PBP): a header with eight offsets, then the parts one after the other without gaps. The source is closed with this object.
final class PbpFile: Closeable, @unchecked Sendable {
    private static let magic = 0x5042_5000
    private static let usualVersion = 0x0001_0000
    private static let headerSize = 0x28

    /// Names of the parts in the order of the file.
    static let names = ["PARAM.SFO", "ICON0.PNG", "ICON1.PMF", "PIC0.PNG", "PIC1.PNG", "SND0.AT3", "DATA.PSP", "DATA.PSAR"]

    private let source: RandomSource
    let version: Int
    let size: Int
    /// The eight parts in the order of ``names``.
    let sections: [PbpSection]

    private init(_ source: RandomSource, _ name: String) throws {
        self.source = source
        size = source.size
        let head = try source.readUpTo(0, Self.headerSize)
        if head.count < Self.headerSize || head.u32le(0) != Self.magic { throw UserException(t("{0} is not a PBP file.", name)) }
        version = head.u32le(4)
        var sections: [PbpSection] = []
        for (i, part) in Self.names.enumerated() {
            let start = head.u32le(8 + i * 4)
            let end = i + 1 < Self.names.count ? head.u32le(12 + i * 4) : size
            if start < Self.headerSize || end < start || end > size {
                throw FormatException(t("{0} is damaged or incomplete: {1} lies outside of the file.", name, part))
            }
            sections.append(PbpSection(name: part, offset: start, size: end - start))
        }
        self.sections = sections
    }

    static func open(_ file: StorageFile) throws -> PbpFile { try open(file.open(), file.name) }

    /// Reads a PBP file inside of another file, for example of a package. The source is also closed when this fails.
    static func open(_ source: RandomSource, _ name: String) throws -> PbpFile { try source.closeOnError { try PbpFile($0, name) } }

    /// The parts that are not empty, for a PBP file inside of a package. An empty list when the data is no PBP file. The source stays open.
    static func partsOf(_ source: RandomSource) throws -> [PbpSection] {
        do {
            return try PbpFile(source, "EBOOT.PBP").sections.filter { !$0.isEmpty }
        } catch is UserException {
            return []
        }
    }

    /// Tells the kind of game by the first bytes of DATA.PSAR.
    func content() throws -> PbpContent {
        let section = self["DATA.PSAR"]
        if section.isEmpty { return .none }
        let head = try source.readUpTo(section.offset, min(16, section.size))
        if head.hasAt(0, "NPUMDIMG") { return .pspDisc }
        if head.hasAt(0, "PSISOIMG") { return .ps1Disc }
        if head.hasAt(0, "PSTITLEIMG") { return .ps1Discs }
        return head.hasAt(0, "PSAR") ? .firmware : .other
    }

    /// A part by its name, for example "ICON0.PNG".
    subscript(_ name: String) -> PbpSection { sections.first { $0.name.equalsIgnoreCase(name) }! }

    /// A part in memory, or nil when it is empty or larger than `maxSize`.
    func read(_ name: String, maxSize: Int = 16 << 20) throws -> [UInt8]? {
        let section = self[name]
        return section.isEmpty || section.size > maxSize ? nil : try source.readAt(section.offset, section.size)
    }

    /// The first bytes of a part.
    func readStart(_ name: String, _ count: Int) throws -> [UInt8] {
        let section = self[name]
        return try source.readUpTo(section.offset, min(count, section.size))
    }

    /// The parameters of the game, or nil when they are missing or damaged.
    func readSfo() throws -> SfoFile? { try read("PARAM.SFO", maxSize: 1 << 20).flatMap { SfoFile.tryParse($0) } }

    /// ID of the disc inside: from the image header of PSP games, else from the parameters.
    func discId() throws -> String {
        // The image header starts with "NPUMDIMG", two numbers and the content ID, for example UP0000-ULUS10001_00-0000000000000000.
        if try content() == .pspDisc {
            let contentId = try readStart("DATA.PSAR", 0x40).zeroTerminated(0x10, 0x30, encoding: .ascii)
            if contentId.count >= 16 { return NpPackage.titleIdOf(contentId) }
        }
        return try (readSfo()?.text("DISC_ID")).orEmpty.replacingOccurrences(of: "-", with: "")
    }

    /// Writes all parts that are not empty into a folder and returns them.
    func extract(_ target: StorageFolder, _ operation: Operation) throws -> [PbpSection] {
        let chosen = sections.filter { !$0.isEmpty }
        let total = max(1, chosen.reduce(0) { $0 + $1.size })
        try target.requireSpace(total)
        var done = 0
        for section in chosen {
            try target.write(section.name) {
                try source.copyTo($0, operation, position: section.offset, count: section.size, doneBefore: done, total: total, status: t("Writing {0}", section.name))
            }
            done += section.size
        }
        try operation.report(1, 1)
        return chosen
    }

    func close() { source.close() }

    /// Builds a PBP file with the name `name` in the folder `target`.
    /// - Parameter files: The eight parts in the order of ``names``. Nil for an empty part.
    static func pack(_ files: [StorageFile?], _ target: StorageFolder, _ name: String, _ operation: Operation) throws -> StorageFile {
        precondition(files.count == names.count, "\(names.count) files are needed.")
        let sizes = files.map { $0?.size ?? 0 }
        let total = sizes.reduce(headerSize, +)
        // The offsets are 32-bit numbers. Only the end of the last part may lie behind this border.
        if total - sizes[sizes.count - 1] > 0xFFFF_FFFF {
            throw UserException(t("The files are too large for a PBP file. All parts before DATA.PSAR together must be smaller than 4 GB."))
        }

        var header = bytes(headerSize)
        header.putI32le(0, magic)
        header.putI32le(4, usualVersion)
        var offset = headerSize
        for (i, size) in sizes.enumerated() {
            header.putI32le(8 + i * 4, offset)
            offset += size
        }

        try target.requireSpace(total)
        let written = try target.write(name) { output in
            try output.write(header)
            var done = headerSize
            for (i, file) in files.enumerated() where sizes[i] > 0 {
                guard let file else { continue }
                try use(file.open()) { try $0.copyTo(output, operation, count: sizes[i], doneBefore: done, total: total, status: t("Adding {0}", names[i])) }
                done += sizes[i]
            }
        }
        try operation.report(1, 1)
        return written
    }

    /// Checks that a file fits to its part, so a wrong choice is found before packing. Nil when it fits.
    static func checkPart(_ name: String, _ file: StorageFile) throws -> String? {
        let head = try use(file.open()) { try $0.readUpTo(0, 16) }
        if head.isEmpty { return t("This file is empty.") }
        switch name.uppercased() {
        case "PARAM.SFO": return head.hasAt(0, "\0PSF") ? nil : t("This is not a PARAM.SFO file.")
        case "ICON0.PNG", "PIC0.PNG", "PIC1.PNG": return head.hasAt(0, "\u{89}PNG") ? nil : t("This is not a PNG picture.")
        case "ICON1.PMF": return head.hasAt(0, "PSMF") ? nil : t("This is not a PMF video.")
        case "SND0.AT3": return head.hasAt(0, "RIFF") ? nil : t("This is not an ATRAC3 sound file.")
        case "DATA.PSP": return ["~PSP", "~SCE", "\u{7F}ELF"].contains { head.hasAt(0, $0) } ? nil : t("This is not a PSP program. It has to start with ~PSP or ELF.")
        default: return nil
        }
    }
}
