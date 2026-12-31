import Foundation

/// Reads packages of all consoles, PBP and VPK files, disc images and CUE sheets for ``BackupFinder`` and the library.
struct BackupFormats: BackupReader {
    static let shared = BackupFormats()

    private static let pspProgram = "USRDIR/CONTENT/EBOOT.PBP"
    private static let parameters = "sce_sys/param.sfo"
    private static let icon = "icon0.png"
    private static let maxPicture = 16 << 20

    func kindOf(_ entry: StorageEntry, _ near: NearbyFiles?) -> FileKind {
        var shown = entry
        if let file = entry as? StorageFile, near != nil {
            guard let parts = try? partsOf(file, near) else { return .unknown }
            if parts.count > 1 { shown = JoinedParts(parts) }
        }
        let kind = FileInspector.identify(shown)
        // The inspector does not know this old format for packed PSP discs, but the disc reader opens it.
        return kind == .unknown && entry is StorageFile && FileNames.ending(entry.name) == ".dax" ? .compressedIso : kind
    }

    func readPackage(_ entry: StorageEntry, _ kind: FileKind, _ near: NearbyFiles?) throws -> BackupInfo {
        switch (kind, entry) {
        case let (.ps3Package, file as StorageFile), let (.pspPackage, file as StorageFile), let (.vitaPackage, file as StorageFile):
            return try use(NpPackage.open(file)) { try infoOf($0) }
        case let (.ps4Package, file as StorageFile):
            return try use(Ps4Package.open(file)) {
                try BackupInfo.ofPs4($0.readSfo(), contentId: $0.contentId, titleId: $0.titleId, type: $0.kind.text, missingBytes: $0.expectedSize - $0.size)
            }
        case (.ps5Package, _), (.ps5DiscBackup, _):
            return try use(openPs5(entry, near)) { try infoOf($0) }
        case let (.pbp, file as StorageFile):
            return try use(PbpFile.open(file)) { BackupInfo.ofPbp(try $0.readSfo(), try $0.discId(), try isPs1($0)) }
        case let (.archive, file as StorageFile):
            return try BackupInfo.ofVpk(readFromVpk(file, Self.parameters).map { try SfoFile.parse($0) })
        default:
            throw UserException(t("The file is damaged or is not a package."))
        }
    }

    func readIcon(_ entry: StorageEntry, _ kind: FileKind, _ near: NearbyFiles?) throws -> [UInt8]? {
        switch (kind, entry) {
        case let (.ps3Package, file as StorageFile), let (.pspPackage, file as StorageFile), let (.vitaPackage, file as StorageFile):
            return try use(NpPackage.open(file)) { content in
                if content.filesProblem != nil { return nil }
                return try content.readFile(Self.icon, maxSize: Self.maxPicture) ?? content.readFile("sce_sys/" + Self.icon, maxSize: Self.maxPicture)
                    ?? readProgram(content) { try $0.read(Self.icon, maxSize: Self.maxPicture) }
            }
        case let (.ps4Package, file as StorageFile): return try use(Ps4Package.open(file)) { try $0.readFile(Self.icon, maxSize: Self.maxPicture) }
        case (.ps5Package, _), (.ps5DiscBackup, _): return try use(openPs5(entry, near)) { try $0.readIcon() }
        case let (.pbp, file as StorageFile): return try use(PbpFile.open(file)) { try $0.read(Self.icon, maxSize: Self.maxPicture) }
        case let (.archive, file as StorageFile): return try readFromVpk(file, "sce_sys/" + Self.icon)
        default: return nil
        }
    }

    func openDisc(_ file: StorageFile, _ near: NearbyFiles?) throws -> DiscReader {
        let parts = try partsOf(file, near)
        if parts.count > 1 { return ImageReader(try parts.openJoined().closeOnError { try DiscImage.open($0) }) }
        return ImageReader(try DiscImage.open(file, near: near?.neighbours ?? .none))
    }

    func readSheet(_ sheet: StorageFile, _ near: NearbyFiles) throws -> SheetFiles {
        let content = try CueSheet.load(sheet, near: near.neighbours)
        let files = content.files.compactMap { file -> SheetFile? in
            // The pause in front of a track can be in the file of the track before.
            let track = content.tracks.first { $0.file.identity == file.identity || $0.indexes.first?.file.identity == file.identity }
            return track.map { SheetFile(file: file, track: $0.number) }
        }
        return SheetFiles(files: files, trackCount: content.tracks.count, hasData: content.dataTrack != nil)
    }

    func findDiscId(_ file: StorageFile, _ near: NearbyFiles?, _ wholeFile: Bool, _ operation: Operation?) throws -> String? {
        try DiscIds.find(file, near: near?.neighbours ?? .none, wholeFile: wholeFile, operation: operation)
    }

    /// All parts of a split image, or the file itself. Only files with the same beginning can be parts, so the others are left out at once.
    private func partsOf(_ file: StorageFile, _ near: NearbyFiles?) throws -> [StorageFile] {
        if !SplitFiles.isPart(file.name) { return [file] }
        guard let near else { return try SplitFiles.partsOf(file) }
        let whole = file.name.substringBeforeLast(".")
        return try SplitFiles.partsOf(file, near: Neighbours(files: [file] + near.files.filter { $0.name.hasPrefixIgnoreCase(whole) }))
    }

    /// A package, or the package in the copy of a disc.
    private func openPs5(_ entry: StorageEntry, _ near: NearbyFiles?) throws -> Ps5Package {
        if let file = entry as? StorageFile { return try Ps5Package.open(file, folder: near?.folder) }
        guard let folder = entry as? StorageFolder, let list = try Ps5DiscBackup.find(folder).first else {
            throw UserException(t("There is no app.json with the parts of a package in this folder."))
        }
        return try Ps5Package.open(Ps5DiscBackup.open(list).openPackage(), entry.name)
    }

    private func infoOf(_ content: Ps5Package) throws -> BackupInfo {
        if content.param == nil { throw BackupInfo.unreadablePs5(content.paramError) }
        return BackupInfo.ofPs5(content.title, content.titleId, content.contentId, content.version, content.kind, content.requiredFirmware)
    }

    private func infoOf(_ content: NpPackage) throws -> BackupInfo {
        let console: ConsoleId = content.platform == .psp ? .psp : content.platform == .vita ? .vita : .ps3
        let missing = content.expectedSize - content.size
        let sfo = try content.readSfo()
        if console != .psp {
            return BackupInfo.ofNpPackage(
                console, content.titleId, content.contentId, content.isUpdate, content.systemVersion, sfo,
                filesProblem: content.filesProblem, missingBytes: missing, contentType: content.contentType
            )
        }
        // The parameters of the package are for the PS3. The ones of the program tell what kind of game it is and what the PSP needs for it.
        let program = try readProgram(content) { (sfo: try $0.readSfo(), isPs1: try isPs1($0)) }
        let own = program?.sfo
        var info = BackupInfo.ofNpPackage(
            console, content.titleId, content.contentId, content.isUpdate, content.systemVersion, sfo ?? own, filesProblem: content.filesProblem, missingBytes: missing
        )
        if let own {
            if info.version.isEmpty { info.version = own.text("DISC_VERSION") }
            if info.firmware.isEmpty { info.firmware = own.text("PSP_SYSTEM_VER") }
            info.category = own.text("CATEGORY")
        }
        info.group = BackupGroups.ofPsp(info.category, isPs1: program?.isPs1 == true, isPackage: true)
        return info
    }

    /// Reads the program of a PSP game or PS1 classic in its package. Nil when there is none or when the file is cut off.
    private func readProgram<T>(_ content: NpPackage, _ read: (PbpFile) throws -> T?) throws -> T? {
        guard content.filesProblem == nil, let program = content.openFile(Self.pspProgram) else { return nil }
        do {
            return try use(PbpFile.open(program, "EBOOT.PBP"), read)
        } catch {
            if error is UserException || error is EOFException { return nil }
            throw error
        }
    }

    private func isPs1(_ file: PbpFile) throws -> Bool {
        let content = try file.content()
        return content == .ps1Disc || content == .ps1Discs
    }

    /// A small file of a VPK file, which is a ZIP archive.
    private func readFromVpk(_ file: StorageFile, _ name: String) throws -> [UInt8]? {
        try use(file.open()) { source in
            let archive = try ZipReader(source: source)
            return try archive.items.first { $0.name == name && (1...Self.maxPicture).contains($0.size) }.map { try archive.read($0) }
        }
    }
}

private final class ImageReader: DiscReader {
    private let image: DiscImage

    init(_ image: DiscImage) { self.image = image }

    var titleId: String? { get throws { try DiscIds.read(image) } }

    var isPs2: Bool { get throws { try DiscIds.isPs2(image) } }

    var missingBytes: Int {
        get throws {
            // The first descriptor of the file system has the number of all sectors.
            let sectors = try image.data.readUpTo(16 * DiscImage.sectorSize + 80, 4)
            return sectors.count < 4 ? 0 : max(0, sectors.u32le(0) * DiscImage.sectorSize - image.data.size)
        }
    }

    func hasFile(_ path: String) throws -> Bool { try image.fileExists(path) }

    func readFile(_ path: String, _ maxSize: Int) throws -> [UInt8]? {
        guard let entry = try image.find(path), !entry.isFolder, entry.size <= maxSize else { return nil }
        return try image.readFile(path, maxSize: maxSize)
    }

    func close() { image.close() }
}

/// The parts of a split image as one file. The list of its folders can be in any of them.
private final class JoinedParts: StorageFile {
    private let parts: [StorageFile]

    init(_ parts: [StorageFile]) { self.parts = parts }

    var name: String { parts[0].name }

    var modified: Int { parts[0].modified }

    var location: String { parts[0].location }

    var identity: String { parts[0].identity }

    var size: Int { parts.reduce(0) { $0 + $1.size } }

    func open() throws -> RandomSource { try parts.openJoined() }

    func edit() throws -> RandomTarget { try parts[0].edit() }

    func replace(_ data: [UInt8]) throws { try parts[0].replace(data) }

    func rename(_ name: String) throws -> StorageEntry { try parts[0].rename(name) }

    func delete() throws { try parts[0].delete() }
}
