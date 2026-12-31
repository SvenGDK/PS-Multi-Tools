import Foundation

/// What a package for the PS Vita has inside. Games for PSP and PS1 run in the PSP emulator of the console.
enum VitaContent {
    case app
    case update
    case addOn
    case theme
    case mobile
    case pspGame
    case pspTheme
    case ps1Game

    var label: String {
        switch self {
        case .app: t("Game")
        case .update: t("Update")
        case .addOn: t("Add-on")
        case .theme: t("Theme")
        case .mobile: t("PlayStation Mobile game")
        case .pspGame: t("PSP game")
        case .pspTheme: t("PSP theme")
        case .ps1Game: t("PS1 classic")
        }
    }

    /// The content does not start without its license.
    var needsLicense: Bool { self == .app || self == .addOn || self == .mobile }

    /// The license becomes a file of the extracted content.
    var usesLicense: Bool { needsLicense || self == .theme || self == .ps1Game }
}

/// The files that an extraction has written.
struct VitaExtraction {
    /// The folder with them, below the target folder, for example "app/PCSE00001".
    let folder: String
    let files: Int
}

/// Extracts packages for the PS Vita, also those with games for its PSP emulator. The folders are the ones of the memory card, so the user can copy all of them to
/// ux0: as they are. The layout of the files is the one of pkg2zip 2.6 (https://github.com/lusid1/pkg2zip, in the public domain).
/// ``close()`` also closes the source.
final class VitaPackageExtractor: Closeable {
    /// A file or folder of a package for the PS Vita.
    private struct Item {
        let name: String
        let offset: Int
        let size: Int
        let isFolder: Bool
    }

    private static let headerSize = 0x100
    private static let contentIdLength = 36
    private static let titleIdLength = 9
    /// Number of the value with place and size of the file table.
    private static let table = 0x0D
    private static let itemSize = 32
    private static let mostItems = 1 << 20
    private static let mostName = 4096
    private static let mostSfo = 1 << 20
    /// The files of one extraction have the same owner, so a few of them are enough for a check.
    private static let mostChecks = 50
    private static let packageFiles = "sce_sys/package/"
    private static let contentFolder = "USRDIR/CONTENT/"
    private static let program = "USRDIR/CONTENT/EBOOT.PBP"
    /// Updates and add-ons have files with other names for the program.
    private static let programNames: Set<String> = [program, "USRDIR/CONTENT/PBOOT.PBP", "USRDIR/CONTENT/PARAM.PBP"]
    private static let pspGames = "pspemu/PSP/GAME/"
    private static let pspThemes = "pspemu/PSP/THEME/"
    private static let mobileGames = "psm/"

    /// The keys of the console by their number in the header. Together with the counter they give the key of a package.
    private static let keys: [Int: [UInt8]] = [
        2: parseHex("E31A70C9CE1DD72BF3C0622963F2ECCB")!,
        3: parseHex("423ACA3A2BD5649F9686ABAD6FD8801F")!,
        4: parseHex("AF07FD59652527BAF13389668B17D9EA")!,
    ]

    private let source: RandomSource
    private let package: NpPackage
    private let head: [UInt8]
    private let dataOffset: Int
    /// Nil for packages of the PSP and PS1, which use other keys.
    private let cipher: NpCipher?

    let content: VitaContent
    let contentId: String
    /// The name of the folder on the console, for example PCSE00001. For PSP and PS1 games it is the ID of the disc.
    let titleId: String
    let title: String

    private init(_ source: RandomSource, _ package: NpPackage) throws {
        self.source = source
        self.package = package
        head = try source.readAt(0, Self.headerSize)
        dataOffset = head.i64be(0x20)
        let counter = head.part(0x70, 16)
        cipher = Self.keys[head.u8(0xE7) & 7].map { NpAesCipher(key: AesEcb(key: $0, decrypt: false).process(counter), counter: counter) }

        let sfo = try package.readSfo()
        content = try Self.contentOf(package, sfo?.text("CATEGORY") ?? "")
        let ownId = sfo?.text("CONTENT_ID") ?? ""
        contentId = ownId.count == Self.contentIdLength && content != .mobile ? ownId : package.contentId
        // The folder of an add-on has the end of the content ID as its name.
        if content == .addOn && contentId.count != Self.contentIdLength { throw Self.damaged() }

        let program = content == .pspGame || content == .ps1Game ? try Self.readProgramSfo(package) : nil
        if let discId = program?.text("DISC_ID").replacingOccurrences(of: "-", with: ""), discId.isNotBlank {
            titleId = String(discId.prefix(Self.titleIdLength))
        } else {
            titleId = String(contentId.dropFirst(7).prefix(Self.titleIdLength))
            if titleId.count != Self.titleIdLength { throw Self.damaged() }
        }
        let titles = [sfo, program].compactMap { $0 }.flatMap { [$0.text("STITLE"), $0.text("TITLE")] }
        title = titles.map { $0.replacingOccurrences(of: "\n", with: " ").trim() }.first { !$0.isEmpty } ?? ""
    }

    static func open(_ file: StorageFile) throws -> VitaPackageExtractor { try open(file.open(), file.name) }

    /// Also closes the source when this fails.
    static func open(_ source: RandomSource, _ name: String) throws -> VitaPackageExtractor {
        try source.closeOnError { opened in
            let file = ReadAheadSource.of(opened)
            return try VitaPackageExtractor(file, NpPackage.open(file, name))
        }
    }

    private static func damaged() -> FormatException { FormatException(t("The file table of the package is damaged.")) }

    private static func contentOf(_ package: NpPackage, _ category: String) throws -> VitaContent {
        if package.platform == .ps3 { throw UserException(t("This package is for the PS3. Use the tool \"PS3 and PSP package extractor\".")) }
        switch package.contentType {
        case 0x06: return .ps1Game
        case 0x07, 0x0E, 0x0F, 0x10: return .pspGame
        case 0x09: return .pspTheme
        case 0x15: return category == "gp" ? .update : .app
        case 0x16: return .addOn
        case 0x18, 0x1D: return .mobile
        case 0x1F: return .theme
        default: throw UserException(t("The package type {0} is unknown.", package.contentType))
        }
    }

    var size: Int { package.size }

    /// Size the header states. A smaller file is incomplete.
    var expectedSize: Int { package.expectedSize }

    var isComplete: Bool { package.isComplete }

    /// Writes the content into a folder and replaces files with the same name.
    /// - Parameter license: The zRIF of the game, "" for none. Only some contents use it, see ``VitaContent/usesLicense``.
    func extract(_ target: StorageFolder, _ license: String, _ operation: Operation) throws -> VitaExtraction {
        if !isComplete { throw UserException(t("The package is incomplete: {0} of {1}.", ByteSize.format(size), ByteSize.format(expectedSize))) }
        let key = license.isBlank || !content.usesLicense ? nil : try VitaLicense.parse(license)
        if let key, content != .ps1Game, key.contentId != contentId || (key.data.count == VitaLicense.mobileSize) != (content == .mobile) {
            throw UserException(t("The zRIF key belongs to another game. Use the key of this package."))
        }
        switch content {
        case .pspGame: return try extractPspGame(target, operation)
        case .pspTheme: return try extractPspTheme(target, operation)
        case .ps1Game: return try extractPs1Game(target, key, operation)
        case .mobile: return try extractMobileGame(target, key, operation)
        case .app, .update, .addOn, .theme: return try extractApp(target, key, operation)
        }
    }

    /// What an extraction into this folder would replace: the folder of the content or the image of its disc. Nil when nothing is there.
    func existing(_ target: StorageFolder) throws -> StorageEntry? {
        switch content {
        // Every theme gets a new folder.
        case .theme: return nil
        case .pspTheme:
            for file in themeFiles() { if let found = try target.at(Self.pspThemes + file.name) { return found } }
            return nil
        case .pspGame: return try target.at(imagePath()) ?? target.at(Self.pspGames + titleId)
        case .ps1Game: return try target.at(Self.pspGames + titleId)
        case .mobile: return try target.at(Self.mobileGames + titleId)
        case .app, .update, .addOn: return try target.at(appFolder())
        }
    }

    /// True when the app cannot replace the files of an earlier extraction.
    func isLocked(_ target: StorageFolder) throws -> Bool { try paths().prefix(Self.mostChecks).contains { (try target.at($0) as? StorageFile)?.isLocked == true } }

    /// Some of the files that an extraction writes.
    private func paths() throws -> [String] {
        switch content {
        case .theme: return []
        case .pspTheme: return themeFiles().map { Self.pspThemes + $0.name }
        case .pspGame: return try [imagePath()] + programFiles().map { "\(Self.pspGames)\(titleId)/\($0.name)" }
        case .ps1Game: return try programFiles().map { "\(Self.pspGames)\(titleId)/\($0.name)" }
        case .mobile: return ["\(Self.mobileGames)\(titleId)/RW/System/content_id"]
        case .app, .update, .addOn: return try readItems().filter { !$0.isFolder }.map { "\(appFolder())/\($0.name)" }
        }
    }

    func close() { package.close() }

    // MARK: PS Vita

    private func appFolder() -> String {
        switch content {
        case .update: "patch/\(titleId)"
        case .addOn: "addcont/\(titleId)/\(contentId.dropFirst(20))"
        default: "app/\(titleId)"
        }
    }

    private func extractApp(_ target: StorageFolder, _ license: VitaLicense?, _ operation: Operation) throws -> VitaExtraction {
        let task = content == .theme ? try freeTask(target) : ""
        let root = content == .theme ? "\(task)/\(titleId)" : appFolder()
        guard let table = package.data(Self.table), table.count >= 8 else { throw Self.damaged() }
        let headSize = dataOffset + table.u32be(4)
        let tailStart = dataOffset + package.dataSize
        let end = expectedSize > 0 ? expectedSize : size
        if headSize > size || tailStart > end { throw Self.damaged() }

        let items = try readItems()
        let output = try VitaOutput(target, operation, items.reduce(headSize + end - tailStart) { $0 + $1.size })
        let own = root + "/" + Self.packageFiles
        for item in items {
            if item.isFolder {
                try output.folder("\(root)/\(item.name)")
            } else if item.name == Self.packageFiles + "digs.bin" || item.name == Self.packageFiles + "cert.bin" {
                // The console checks its own files in here, so one of them stays encrypted and gets the name that the console uses.
                try output.copy(own + "body.bin", source.slice(dataOffset + item.offset, item.size))
            } else {
                try output.copy("\(root)/\(item.name)", open(item))
            }
        }
        try output.copy(own + "head.bin", source.slice(0, headSize))
        try output.copy(own + "tail.bin", source.slice(tailStart, end - tailStart))
        try output.write(own + "stat.bin", bytes(0x300))
        if let license { try output.write(own + "work.bin", license.data) }
        if content == .theme {
            try output.write("\(task)/d0.pdb", taskFile(2))
            try output.write("\(task)/d1.pdb", taskFile(0))
            try output.write("\(task)/f0.pdb", [])
        }
        return try output.finish(task.nilIfEmpty ?? root)
    }

    /// Games of PlayStation Mobile have a folder that never changes and one for their data.
    private func extractMobileGame(_ target: StorageFolder, _ license: VitaLicense?, _ operation: Operation) throws -> VitaExtraction {
        let root = Self.mobileGames + titleId
        let items = try readItems()
        let output = try VitaOutput(target, operation, items.reduce(0) { $0 + $1.size })
        for item in items {
            // All names start with "contents/".
            let name = item.name.substringAfter("/", "")
            if name.isEmpty { continue }
            let path = item.name.contains("runtime") ? "\(root)/\(name)" : "\(root)/RO/\(name)"
            if item.isFolder { try output.folder(path) } else { try output.copy(path, open(item)) }
        }
        if let license { try output.write("\(root)/RO/License/FAKE.rif", license.data) }
        for folder in ["Documents", "Temp", "System"] { try output.folder("\(root)/RW/\(folder)") }
        try output.write("\(root)/RW/System/content_id", head.part(0x30, 0x30))
        try output.write("\(root)/RW/System/pm.dat", bytes(0x10000))
        return try output.finish(root)
    }

    /// The console installs a theme like a finished download. This is the first number without a download.
    private func freeTask(_ target: StorageFolder) throws -> String {
        let downloads = Set(try (target.at("bgdl/t") as? StorageFolder)?.list().map { $0.name.lowercased() } ?? [])
        var number = 1
        while true {
            let name = String(number, radix: 16).padStart(8, "0")
            if !downloads.contains(name) { return "bgdl/t/" + name }
            number += 1
        }
    }

    /// Describes the finished download to the console. Each value has a number, its size twice and its content.
    private func taskFile(_ state: Int) -> [UInt8] {
        var data = bytes(4)
        func add(_ id: Int, _ value: [UInt8]) {
            var start = bytes(12)
            start.putI32le(0, id)
            start.putI32le(4, value.count)
            start.putI32le(8, value.count)
            data += start + value
        }
        func number(_ id: Int, _ value: Int) {
            var four = bytes(4)
            four.putI32le(0, value)
            add(id, four)
        }
        func flag(_ id: Int, _ value: UInt8) { add(id, [value]) }
        func text(_ id: Int, _ value: String, _ most: Int, _ size: Int) {
            let text = value.utf8Bytes.prefix(most)
            add(id, text + bytes(size - text.count))
        }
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
        text(0xD9, String(contentId.dropFirst(7)), 0x24, 0x25)
        flag(0xDA, 1)
        text(0xDC, titleId, 9, 10)
        return data + bytes(0x200 - data.count)
    }

    private func readItems() throws -> [Item] {
        guard let cipher else { throw Self.damaged() }
        let count = head.u32be(0x14)
        let place = package.data(Self.table).flatMap { $0.count >= 8 ? $0.u32be(0) : nil } ?? 0
        if count > Self.mostItems || place + count * Self.itemSize > package.dataSize { throw Self.damaged() }
        var table = try source.readAt(dataOffset + place, count * Self.itemSize)
        cipher.process(place, &table, 0, table.count)
        return try stride(from: 0, to: table.count, by: Self.itemSize).map { row in
            let nameOffset = table.u32be(row)
            let nameSize = table.u32be(row + 4)
            let offset = table.i64be(row + 8)
            let size = table.i64be(row + 16)
            let kind = table.u8(row + 27)
            if nameSize < 1 || nameSize > Self.mostName || nameOffset + nameSize > package.dataSize { throw Self.damaged() }
            if offset < 0 || size < 0 || offset > package.dataSize || size > package.dataSize - offset { throw Self.damaged() }
            var stored = try source.readAt(dataOffset + nameOffset, nameSize)
            cipher.process(nameOffset, &stored, 0, nameSize)
            let name = stored.text().trimEnd("\0").replacingOccurrences(of: "\\", with: "/").trimStart("/").trimEnd("/")
            return Item(name: name, offset: offset, size: size, isFolder: kind == 4 || kind == 18)
        }
    }

    /// One file of the package. Reading decrypts it.
    private func open(_ item: Item) throws -> RandomSource {
        guard let cipher else { throw Self.damaged() }
        return DecryptedSource(source: source, cipher: cipher, dataOffset: dataOffset, offset: item.offset, size: item.size)
    }

    // MARK: PSP and PS1

    private func imagePath() -> String { "pspemu/ISO/" + FileNames.clean("\(fileTitle()) [\(titleId)]".trim()) + ".iso" }

    private func themeFiles() -> [NpEntry] { package.entries.filter { !$0.isFolder && $0.name != "PARAM.SFO" } }

    private func extractPspGame(_ target: StorageFolder, _ operation: Operation) throws -> VitaExtraction {
        let files = try programFiles()
        // The parts of a program without a disc image stay as they are.
        let image = try package.openFile(Self.program).flatMap { try Self.partOf($0, "DATA.PSAR") }.flatMap { try PspDiscImage.open($0) }
        let skipped: Set<String> = image == nil ? [] : ["EBOOT.PBP", "DOCUMENT.DAT", "DOCINFO.EDAT"]
        let chosen = files.filter { !skipped.contains($0.name) }
        let output = try VitaOutput(target, operation, chosen.reduce(image?.size ?? 0) { $0 + $1.entry.size })
        if let image { try output.write(imagePath()) { try image.write($0, operation, doneBefore: output.done, total: output.total) } }
        for (name, entry) in chosen {
            let file = package.open(entry)
            let content = name.hasSuffixIgnoreCase(".edat") ? try PspProtection.openEdat(file) : file
            if content == nil { operation.log(t("{0} is encrypted. It is saved as it is.", name)) }
            try output.copy("\(Self.pspGames)\(titleId)/\(name)", content ?? file)
        }
        if output.files == 0 { throw UserException(t("The package has no files for the PS Vita.")) }
        return try output.finish("pspemu")
    }

    private func extractPspTheme(_ target: StorageFolder, _ operation: Operation) throws -> VitaExtraction {
        let files = themeFiles()
        let output = try VitaOutput(target, operation, files.reduce(0) { $0 + $1.size })
        for entry in files {
            let file = package.open(entry)
            try output.copy(Self.pspThemes + entry.name, PspProtection.openEdat(file) ?? file)
        }
        if output.files == 0 { throw UserException(t("The package has no files for the PS Vita.")) }
        return try output.finish("pspemu")
    }

    private func extractPs1Game(_ target: StorageFolder, _ license: VitaLicense?, _ operation: Operation) throws -> VitaExtraction {
        let files = try programFiles().filter { ["EBOOT.PBP", "DOCUMENT.DAT", "texture.enc"].contains($0.name) }
        if !files.contains(where: { $0.name == "EBOOT.PBP" }) { throw UserException(t("The package has no files for the PS Vita.")) }
        let output = try VitaOutput(target, operation, files.reduce(0) { $0 + $1.entry.size })
        for (name, entry) in files {
            let file = package.open(entry)
            try output.copy(name == "texture.enc" ? "ps1emu/\(titleId)/\(name)" : "\(Self.pspGames)\(titleId)/\(name)", file)
            if name == "EBOOT.PBP", let keys = try Self.partOf(file, "DATA.PSAR").flatMap({ try PspProtection.keysOf($0) }) {
                try output.write("\(Self.pspGames)\(titleId)/KEYS.BIN", keys)
            }
        }
        // Only games for the PocketStation have one.
        if let license { try output.write("pspemu/PSP/LICENSE/\(license.contentId).rif", license.data) }
        return try output.finish("pspemu")
    }

    /// The files that belong to the game folder, with their path there.
    private func programFiles() throws -> [(name: String, entry: NpEntry)] {
        if let problem = package.filesProblem { throw UserException(problem) }
        let folder = Self.contentFolder
        let files = package.entries.filter { !$0.isFolder && $0.name.hasPrefixIgnoreCase(folder) && $0.name.count > folder.count }
        return files.map { (String($0.name.dropFirst(folder.count)), $0) }
    }

    /// The parameters of the program.
    private static func readProgramSfo(_ package: NpPackage) throws -> SfoFile? {
        guard let entry = package.entries.first(where: { programNames.contains($0.name) }), let part = try partOf(package.open(entry), "PARAM.SFO") else { return nil }
        return part.size > mostSfo ? nil : SfoFile.tryParse(try part.readAt(0, part.size))
    }

    private static func partOf(_ program: RandomSource, _ name: String) throws -> RandomSource? {
        do {
            return try PbpFile.partsOf(program).first { $0.name == name }.map { try program.slice($0.offset, $0.size) }
        } catch is EOFException {
            return nil
        }
    }

    /// The title without the characters that file names cannot have.
    private func fileTitle() -> String {
        let signs = title.replacingOccurrences(of: ":", with: " -").unicodeScalars.filter { $0.value >= 32 && !"<>\"/\\|?*".unicodeScalars.contains($0) }
        return String(String.UnicodeScalarView(signs))
    }
}

/// Writes the files of an extraction and counts them for the progress.
private final class VitaOutput {
    private let writer: FolderWriter
    private let operation: Operation
    let total: Int
    private(set) var done = 0
    private(set) var files = 0

    init(_ target: StorageFolder, _ operation: Operation, _ size: Int) throws {
        writer = FolderWriter(target)
        self.operation = operation
        total = max(1, size)
        try target.requireSpace(size)
    }

    func folder(_ path: String) throws { try writer.folder(path) }

    func copy(_ path: String, _ content: RandomSource) throws {
        try write(path) { try content.copyTo($0, operation, count: content.size, doneBefore: done, total: total) }
    }

    func write(_ path: String, _ data: [UInt8]) throws { try copy(path, MemorySource(data)) }

    func write(_ path: String, _ block: (TargetOutput) throws -> Void) throws {
        try operation.throwIfCancelled()
        try operation.report(done, total, text: t("Extracting {0}", path.substringAfterLast("/")))
        try writer.write(path) { output in
            try block(output)
            done += output.position
        }
        files += 1
    }

    func finish(_ folder: String) throws -> VitaExtraction {
        try operation.report(1, 1)
        return VitaExtraction(folder: folder, files: files)
    }
}
