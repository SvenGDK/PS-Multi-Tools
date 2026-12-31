import Foundation

/// What a PS5 package file is.
enum Ps5PackageType {
    /// Metadata only (CNT), for example the last part "_sc.pkg" of a split package.
    case metadata
    /// Complete image for consoles in debug mode (FIH).
    case debug
    /// Complete image of the store (FIH). Its files are encrypted.
    case retail
}

/// One file in the metadata container of a package.
struct Ps5Entry: CustomStringConvertible {
    /// For example "param.json", "icon0.png" or "trophy2/trophy00.ucp". Tables of the format have names that start with a dot.
    let name: String
    /// Position in the file that holds the metadata.
    let offset: Int
    let row: Ps5ContainerEntry

    var id: Int { row.id }
    var size: Int { row.dataSize }
    var isEncrypted: Bool { row.isEncrypted }

    var description: String { name }
}

/// PS5 package (CNT metadata package or FIH image). Reads the metadata, never the encrypted game files.
/// All methods can be used from several threads. The source is closed with this object.
final class Ps5Package: Closeable, @unchecked Sendable {
    private static let game = 0x20
    private static let addOn = 0x21
    /// An add-on without files. It only unlocks something in its game.
    private static let addOnKey = 0x22

    private static let splitPart = Pattern("^(.+)_[0-9]+\\.pkg$", ignoreCase: true)

    let source: RandomSource
    let container: Ps5Container
    private let header: Ps5ContainerHeader
    let opened: Ps5Container
    /// Name of the opened file.
    let name: String
    /// Name of the file with the metadata. For the first part of a split package this is the part "_sc.pkg".
    let metadataName: String
    let entries: [Ps5Entry]
    /// Text of param.json, nil when it cannot be read.
    let paramJson: String?
    /// The parsed param.json, nil when it is missing or damaged.
    let param: Ps5ParamInfo?
    /// Why param.json could not be read, or nil.
    let paramError: String?

    private init(_ source: RandomSource, _ container: Ps5Container, _ header: Ps5ContainerHeader, _ opened: Ps5Container, _ name: String, _ metadataName: String) throws {
        self.source = source
        self.container = container
        self.header = header
        self.opened = opened
        self.name = name
        self.metadataName = metadataName
        entries = container.entries.map { Ps5Entry(name: Self.nameOf($0), offset: container.offset + $0.dataOffset, row: $0) }
        paramJson = try Self.read(source, entries, "param.json", 4 << 20)?.text().trimMarks()
        do {
            param = try paramJson.map { try Ps5ParamInfo.parse($0) }
            paramError = nil
        } catch let error as UserException {
            param = nil
            paramError = error.message
        }
    }

    /// Opens a package. The first part of a split package takes its details from the part "_sc.pkg" in the same folder.
    /// - Parameter folder: The folder of the file, nil when the app only knows the file itself.
    static func open(_ file: StorageFile, folder: StorageFolder? = nil) throws -> Ps5Package {
        try open(file.open(), file.name, neighbor: folder?.neighbors)
    }

    /// Opens a package from any source, for example a web server. Only the small parts with the details are read. The source is also closed when this fails.
    /// - Parameter neighbor: Opens another file next to this one, or gives nil when it does not exist.
    static func open(_ source: RandomSource, _ name: String, neighbor: ((String) throws -> RandomSource?)? = nil) throws -> Ps5Package {
        try source.closeOnError { opened in
            do {
                return try openParts(ReadAheadSource.of(opened), name, neighbor)
            } catch let error as FormatException {
                throw FormatException(Texts.sentences(t("{0} is damaged or incomplete.", name), error.message), cause: error)
            } catch let error as EOFException {
                throw FormatException(t("{0} is damaged or incomplete.", name), cause: error)
            }
        }
    }

    private static func partOf(_ name: String) -> String? { splitPart.matchEntire(name)?[1] }

    /// Middle parts have no header. This tells which file to open instead, or nil when the name is no part.
    static func middlePartProblem(_ name: String) -> String? { partOf(name).map { t("{0} is a middle part of a split package. Open {1}_sc.pkg.", name, $0) } }

    private static func openParts(_ source: RandomSource, _ name: String, _ neighbor: ((String) throws -> RandomSource?)?) throws -> Ps5Package {
        if try Ps5Container.detectType(source) == nil { throw UserException(middlePartProblem(name) ?? t("{0} is not a PS5 package.", name)) }
        let container = try Ps5Container.read(source)
        if let header = container.header { return try create(source, container, header, container, name, name) }

        // The end of the package is another file. When it has only two, the first one has no number in its name.
        let part = partOf(name)
        let last = (part ?? FileNames.stem(name)) + "_sc.pkg"
        guard let metadata = try neighbor?(last) else {
            if part == nil { throw UserException(t("{0} is incomplete. Its details are in the missing end of the file.", name)) }
            if neighbor == nil { throw UserException(t("{0} is incomplete. Its details are in {1}. Open that file.", name, last)) }
            throw UserException(t("{0} is incomplete. Its details are in {1}, which is not in the same folder.", name, last))
        }
        let package = try metadata.closeOnError { metadata in
            let end = ReadAheadSource.of(metadata)
            let details = try Ps5Container.read(end)
            guard let header = details.header else { throw UserException(t("{0} contains no package details.", last)) }
            return try create(end, details, header, container, name, last)
        }
        source.close()
        return package
    }

    private static func create(_ source: RandomSource, _ container: Ps5Container, _ header: Ps5ContainerHeader, _ opened: Ps5Container, _ name: String,
                               _ metadataName: String) throws -> Ps5Package {
        if container.find(EntryNames.paramJson) == nil && container.find(EntryNames.paramSfo) != nil { throw UserException(t("{0} is a PS4 package.", name)) }
        return try Ps5Package(source, container, header, opened, name, metadataName)
    }

    private static func nameOf(_ entry: Ps5ContainerEntry) -> String {
        entry.name?.nilIfEmpty?.replacingOccurrences(of: "\\", with: "/") ?? EntryNames.ofPs5(entry.id) ?? ".entry_" + String(entry.id, radix: 16).padStart(4, "0")
    }

    /// Size of the opened file.
    var size: Int { opened.length }

    var type: Ps5PackageType { opened.type }

    /// True when kstuff accepts the package: its image is not encrypted and has the mark of fake-signed packages.
    var isFakeSigned: Bool { opened.hasPlainImage }

    /// What the package is made for, for example "Store". English and good for t(variable).
    var madeFor: String {
        switch type {
        case .debug: isFakeSigned ? mark("kstuff (fake-signed)") : mark("Debug mode")
        case .retail: mark("Store")
        case .metadata: mark("Metadata only")
        }
    }

    /// True for a complete image (FIH), false for metadata only (CNT).
    var isImage: Bool { type != .metadata }

    /// False for the first part of a split package and for a file that is cut off.
    var isComplete: Bool { metadataName == name && container.isComplete }

    var isAddOn: Bool { contentType == Self.addOn || contentType == Self.addOnKey }

    var isUpdate: Bool { !isAddOn && container.patchKind != .none }

    var contentId: String { header.contentId }

    var titleId: String { Ps5ParamInfo.titleIdOf(contentId).nilIfEmpty ?? param?.titleId ?? "" }

    /// Title of param.json, else the title ID.
    var title: String { param?.title.nilIfEmpty ?? titleId }

    /// Content version such as "01.000.000", "" when unknown.
    var version: String { param.map { $0.contentVersion.nilIfEmpty ?? $0.masterVersion } ?? "" }

    /// For example "09.00", "" when the package has no limit.
    var requiredFirmware: String { param?.requiredFirmware ?? "" }

    /// "America", "Europe", "Japan", ... English and good for t(variable).
    var region: String { Ps5ParamInfo.regionOf(contentId) }

    /// "Game", "Update", "Add-on", "Media app", ... English and good for t(variable).
    var kind: String { isAddOn ? mark("Add-on") : isUpdate ? mark("Update") : param?.categoryText.nilIfEmpty ?? mark("Game") }

    /// What an update changes.
    var patchKind: Ps5PatchKind { container.patchKind }

    var drmType: Int { header.drmType }

    var contentType: Int { header.contentType }

    /// The name that the installation services use for the content type: GD, AC, AL or "".
    var contentTypeName: String {
        switch contentType {
        case Self.game: "GD"
        case Self.addOn: "AC"
        case Self.addOnKey: "AL"
        default: ""
        }
    }

    var contentFlags: Int { header.contentFlags }

    /// Size up to the end of the metadata, as the header states it. Packages for debug mode have installation data behind it.
    var packageSize: Int { header.packageSize > 0 ? header.packageSize : container.end }

    /// Position of the metadata container. In a split package this is the total size of the numbered parts.
    var containerOffset: Int { opened.offset }

    /// Position of the encrypted file system, 0 for metadata only.
    var imageOffset: Int { opened.first?.imageOffset ?? 0 }

    /// Size of the encrypted file system, 0 for metadata only.
    var imageSize: Int { opened.first?.imageSize ?? 0 }

    /// The icon as PNG, nil when there is none.
    func readIcon() throws -> [UInt8]? { try readPicture("icon0.png", "icon0.dds") }

    /// The background as PNG, nil when there is none.
    func readBackground() throws -> [UInt8]? { try readPicture("pic0.png", "pic1.png", "pic2.png", "pic0.dds", "pic1.dds", "pic2.dds") }

    /// Finds an entry by name. "sce_sys/" in front of the name is allowed, the case does not matter.
    func find(_ name: String) -> Ps5Entry? { Self.find(entries, name) }

    private static func find(_ entries: [Ps5Entry], _ name: String) -> Ps5Entry? {
        var wanted = name.replacingOccurrences(of: "\\", with: "/").trimStart("/")
        if wanted.hasPrefixIgnoreCase("sce_sys/") { wanted = String(wanted.dropFirst("sce_sys/".count)) }
        return entries.first { $0.name.equalsIgnoreCase(wanted) }
    }

    /// Content of an entry. Nil when it is missing, encrypted, larger than `maxSize` or cut off.
    func readFile(_ name: String, maxSize: Int = 32 << 20) throws -> [UInt8]? { try Self.read(source, entries, name, maxSize) }

    private static func read(_ source: RandomSource, _ entries: [Ps5Entry], _ name: String, _ maxSize: Int) throws -> [UInt8]? {
        guard let entry = find(entries, name), !entry.isEncrypted, entry.size <= maxSize, entry.offset + entry.size <= source.size else { return nil }
        return try source.part(entry.offset, entry.size)
    }

    /// The stored bytes of an entry of any size. Closing the result leaves the package open.
    func openFile(_ entry: Ps5Entry) throws -> RandomSource { try source.slice(entry.offset, entry.size) }

    /// Content of an encrypted entry, for example nptitle.dat. Nil when the passcode is wrong. The passcodes of store packages are not known.
    /// - Parameter passcode: 32 characters. Packages of homebrew tools have 32 zeros.
    func decrypt(_ entry: Ps5Entry, _ passcode: String) throws -> [UInt8]? { try container.read(source, entry.row, passcode: passcode) }

    /// A file of the installation data behind the metadata, for example "common/etc/pfsimage.xml". Only packages for debug mode have it in a readable form.
    func readSupplement(_ name: String, maxSize: Int = 32 << 20) throws -> [UInt8]? {
        guard let archive = try supplement(), let item = archive.items.first(where: { $0.name == name }), item.size <= maxSize else { return nil }
        return try archive.read(item)
    }

    /// Saves the installation data of a package for debug mode and returns the number of files. Packages of the store have it encrypted.
    func extractSupplement(_ target: StorageFolder, _ operation: Operation) throws -> Int {
        guard let archive = try supplement() else { return 0 }
        let files = archive.items.filter { !$0.isFolder }
        let total = max(1, files.reduce(0) { $0 + $1.size })
        try target.requireSpace(total)
        let writer = FolderWriter(target)
        var buffer = bytes(1 << 18)
        var done = 0
        for item in files {
            try operation.report(done, total, text: t("Extracting {0}", item.name))
            try use(archive.open(item)) { content in
                try writer.write(item.name) { output in
                    while true {
                        let count = try content.read(&buffer)
                        if count < 0 { break }
                        try output.write(buffer, 0, count)
                        done += count
                        try operation.report(done, total)
                    }
                }
            }
        }
        try operation.report(1, 1)
        return files.count
    }

    func close() { source.close() }

    /// The ZIP archive behind the metadata, or nil when there is none.
    private func supplement() throws -> ZipReader? {
        if container.first == nil || type != .debug || container.end < 1 || container.end > source.size - ZipReader.smallest { return nil }
        do {
            return try ZipReader(source: source.slice(container.end, source.size - container.end))
        } catch is FormatException {
            return nil
        }
    }

    private func readPicture(_ names: String...) throws -> [UInt8]? {
        for name in names {
            guard let picture = try readFile(name, maxSize: 64 << 20), !picture.isEmpty else { continue }
            // When one is damaged, the next one may be readable.
            if let shown = try? Pictures.toDisplayable(picture) { return shown }
        }
        return nil
    }
}
