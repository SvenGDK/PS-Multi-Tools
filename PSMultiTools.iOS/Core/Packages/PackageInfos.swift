import Foundation

/// PKG of PS3, PSP and PS Vita.
final class NpPackageInfo: PackageInfo, @unchecked Sendable {
    private static let program = "USRDIR/CONTENT/EBOOT.PBP"
    private static let covers = "https://raw.githubusercontent.com/SvenGDK/PSMT-Covers/main/"

    private let content: NpPackage
    /// Files that are only inside of the program of a PSP game.
    private var programParts: [String: PbpSection] = [:]

    init(content: NpPackage, location: String) throws {
        self.content = content
        super.init(name: content.name, location: location)
        console = switch content.platform {
        case .ps3: .ps3
        case .psp: .psp
        case .vita: .vita
        case .unknown: nil
        }
        contentId = content.contentId
        titleId = content.titleId
        size = content.size
        filesProblem = content.filesProblem
        format = content.isDebug ? t("Debug package") : t("Retail package")

        var files = content.entries.map { PackageFile(name: $0.name, size: $0.size, isFolder: $0.isFolder) }
        // Packages of PSP games may have their pictures only inside of the program.
        if content.find("ICON0.PNG") == nil {
            for part in try readProgramParts() where !part.name.hasPrefix("DATA") && content.find(part.name) == nil {
                programParts[part.name] = part
                files.append(PackageFile(name: part.name, size: part.size))
            }
        }
        self.files = files
        let sfo = try content.readSfo() ?? readFile("PARAM.SFO").flatMap { SfoFile.tryParse($0) }
        kind = t(kindOf(sfo?.text("CATEGORY") ?? ""))
        describe(sfo)
        describeSize(content.expectedSize)
        describeValues(firmware: content.systemVersion)
        if content.contentType == 6 { add(t("PS1 disc ID"), content.data(6)?.text(encoding: .ascii).trimEnd("\0")) }
        add(t("License"), license)
        add(t("Content type"), hexByte(content.contentType))
        if !content.entries.isEmpty {
            let folders = content.entries.filter(\.isFolder).count
            add(t("Files"), Texts.listOf([Counts.files(content.entries.count - folders), Counts.folders(folders)]))
        }
    }

    private var license: String {
        switch content.drmType {
        case 0: ""
        case 1: t("Online license")
        case 2: t("License for this console")
        case 3: t("None needed")
        case 0x0D: t("Free license")
        default: t("Type {0}", content.drmType)
        }
    }

    override var coverUrl: String? {
        if console != .vita || titleId.isEmpty { return nil }
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.")
        return Self.covers + "PSVita/" + (titleId.addingPercentEncoding(withAllowedCharacters: allowed) ?? "") + ".png"
    }

    override var canVerify: Bool { true }

    override func verify(_ operation: Operation) throws -> Bool? { try content.verify(operation) }

    override func openFile(_ file: PackageFile) throws -> RandomSource {
        let part = programParts[file.name]
        guard let source = content.openFile(part == nil ? file.name : Self.program) else { throw Self.missing(file) }
        return try part.map { try source.slice($0.offset, $0.size) } ?? source
    }

    override func close() { content.close() }

    private func readProgramParts() throws -> [PbpSection] {
        do {
            return try content.openFile(Self.program).map { try PbpFile.partsOf($0) } ?? []
        } catch is EOFException {
            return []
        }
    }

    /// The names that PSN_get_pkg_info gave these numbers. English and good for t(variable).
    private func kindOf(_ category: String) -> String {
        switch content.contentType {
        case 0x04, 0x0B: return content.isUpdate || content.data(0x0B) != nil ? mark("Update") : mark("Add-on")
        case 0x05, 0x13, 0x14: return content.isUpdate ? mark("Update") : mark("Game")
        case 0x01, 0x06: return mark("PS1 classic")
        case 0x07, 0x0E, 0x0F, 0x10:
            if category == "PG" { return mark("Update") }
            if category == "MG" { return mark("Add-on") }
            return content.contentType == 0x0F ? mark("PSP mini") : content.contentType == 0x10 ? mark("NEOGEO game") : mark("Game")
        case 0x09, 0x1F: return mark("Theme")
        case 0x0D: return mark("Avatar")
        case 0x12: return mark("PS2 classic")
        case 0x15: return category.hasPrefix("gp") ? mark("Update") : mark("Game")
        case 0x16: return mark("Add-on")
        case 0x17: return mark("LiveArea")
        case 0x18, 0x1D: return mark("PlayStation Mobile game")
        default: return mark("Other")
        }
    }
}

/// PKG of the PS4.
final class Ps4PackageInfo: PackageInfo, @unchecked Sendable {
    private let content: Ps4Package

    init(content: Ps4Package, location: String) throws {
        self.content = content
        super.init(name: content.name, location: location)
        console = .ps4
        contentId = content.contentId
        titleId = content.titleId
        size = content.size
        format = content.isFake ? t("Fake package") : t("Retail package")
        kind = content.kind.label
        files = content.entries.filter { !$0.name.hasPrefix(".") }.map { PackageFile(name: $0.name, size: $0.size, isEncrypted: $0.isEncrypted) }
        filesProblem = t("Only the details of the package are listed. The program files are in an encrypted image.")
        describe(try content.readSfo())
        describeSize(content.expectedSize)
        describeValues()
        if !details.contains(where: { $0.label == t("Build date") }) { add(t("Tool date"), content.toolDate) }
        if let version = sfo?.number("PUBTOOLVER") { add(t("Tool version"), SfoKeys.versionText(version)) }
        add(t("Content type"), hexByte(content.contentType) + (content.isDeltaPatch ? " (\(t("differences only")))" : ""))
        add(t("Program image"), ByteSize.format(content.imageSize))
    }

    override func openFile(_ file: PackageFile) throws -> RandomSource {
        guard let entry = content.find(file.name) else { throw Self.missing(file) }
        return try content.openFile(entry)
    }

    override func close() { content.close() }
}

/// PKG of the PS5: complete images and metadata packages.
final class Ps5PackageInfo: PackageInfo, @unchecked Sendable {
    private let content: Ps5Package

    init(content: Ps5Package, location: String) {
        self.content = content
        super.init(name: content.name, location: location)
        console = .ps5
        contentId = content.contentId
        titleId = content.titleId
        size = content.size
        region = t(content.region)
        kind = t(content.kind)
        json = content.paramJson
        format = switch content.type {
        case .metadata: t("Metadata package (_sc.pkg)")
        case .debug: content.isFakeSigned ? t("Fake-signed package") : t("Debug package")
        case .retail: t("Retail package")
        }
        files = content.entries.filter { !$0.name.hasPrefix(".") }.map { PackageFile(name: $0.name, size: $0.size, isEncrypted: $0.isEncrypted) }
        filesProblem = content.isImage ? t("Only the details of the package are listed. The program files are in an encrypted image.") : nil
        warning = content.paramError
        title = oneLine(content.title)
        describe(nil)
        describeSize(0)
        if let param = content.param { Ps5Details.add(param) { self.add($0, $1) } }
        add(t("Content type"), hexByte(content.contentType))
        if content.isImage { add(t("Program image"), ByteSize.format(content.imageSize)) }
        if content.metadataName != content.name { add(t("Details from"), content.metadataName) }
    }

    override func readIcon() throws -> [UInt8]? { try content.readIcon() }

    override func readBackground() throws -> [UInt8]? { try content.readBackground() }

    override func openFile(_ file: PackageFile) throws -> RandomSource {
        guard let entry = content.find(file.name) else { throw Self.missing(file) }
        return try content.openFile(entry)
    }

    override func close() { content.close() }
}

/// EBOOT.PBP of the PSP.
final class PbpInfo: PackageInfo, @unchecked Sendable {
    private let source: RandomSource
    private let parts: [PbpSection]

    init(source: RandomSource, name: String, location: String) throws {
        self.source = source
        parts = try PbpFile.partsOf(source)
        super.init(name: name, location: location)
        if parts.isEmpty { throw UserException(t("{0} is a damaged PBP file.", name)) }
        console = .psp
        size = source.size
        format = t("PBP file")
        files = parts.map { PackageFile(name: $0.name, size: $0.size) }
        describe(try readFile("PARAM.SFO").flatMap { SfoFile.tryParse($0) })
        describeSize(0)
        describeValues()
    }

    override func openFile(_ file: PackageFile) throws -> RandomSource {
        guard let part = parts.first(where: { $0.name == file.name }) else { throw Self.missing(file) }
        return try source.slice(part.offset, part.size)
    }

    override func close() { source.close() }
}

private func hexByte(_ value: Int) -> String { "0x" + hex(value, digits: 2) }
