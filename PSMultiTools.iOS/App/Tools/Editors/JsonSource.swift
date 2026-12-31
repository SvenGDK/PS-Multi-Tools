import Foundation

/// Where a JSON file comes from and where it is saved. The functions block, so they belong on a worker thread.
class JsonSource: @unchecked Sendable {
    fileprivate static let maxSize = 16 << 20

    let name: String
    let place: String

    fileprivate init(_ name: String, _ place: String) {
        self.name = name
        self.place = place
    }

    /// True for files inside of packages, which can only be saved somewhere else.
    var isReadOnly: Bool { false }

    var kind: JobKind { .short }

    /// Nil when the file does not exist any more.
    func read(_ operation: Operation) throws -> [UInt8]? { nil }

    func write(_ data: [UInt8], _ operation: Operation) throws {}

    /// Notes in a draft where the file is.
    func note(in draft: inout EditorDraft) {}

    /// The place that a draft has noted, nil when it is gone or when the file is new.
    static func of(_ draft: EditorDraft, _ console: FtpAddress, pathInBackup: String) -> JsonSource? {
        if let address = draft.address { return FileBookmarks.file(address).map { JsonFileSource($0) } }
        if let path = draft.consolePath { return JsonConsoleSource(console, path) }
        return draft.backup.flatMap { try? Bookmarks.folder($0) }.map { JsonBackupSource($0, pathInBackup) }
    }
}

/// A file on this device.
final class JsonFileSource: JsonSource, @unchecked Sendable {
    let file: StorageFile
    private let address = Atomic<String?>(nil)

    init(_ file: StorageFile) {
        self.file = file
        super.init(file.name, file.location)
    }

    /// A new file that is saved already.
    static func saved(_ file: StorageFile) -> JsonFileSource {
        let source = JsonFileSource(file)
        source.address.value = FileBookmarks.save(file)
        return source
    }

    override func read(_ operation: Operation) throws -> [UInt8]? {
        // Asking iOS for the address can take a while, so it is not left for the first draft.
        if address.value == nil { address.value = FileBookmarks.save(file) }
        do { return try file.readAll(maxSize: Self.maxSize) } catch is FileNotFoundException { return nil }
    }

    override func write(_ data: [UInt8], _ operation: Operation) throws {
        try file.replace(data)
        address.value = FileBookmarks.save(file)
    }

    override func note(in draft: inout EditorDraft) { draft.address = address.value }
}

/// The file of a backup that has none yet. Saving puts it in its place.
final class JsonBackupSource: JsonSource, @unchecked Sendable {
    private let folder: StorageFolder
    private let path: String
    private let address: String?

    init(_ folder: StorageFolder, _ path: String) {
        self.folder = folder
        self.path = path
        address = (folder as? DiskFolder).flatMap { try? Bookmarks.save(URL(fileURLWithPath: $0.path, isDirectory: true)) }
        super.init(path.substringAfterLast("/"), folder.location + "/" + path)
    }

    override func read(_ operation: Operation) throws -> [UInt8]? { try folder.fileAt(path)?.readAll(maxSize: Self.maxSize) }

    override func write(_ data: [UInt8], _ operation: Operation) throws {
        let place = try path.components(separatedBy: "/").dropLast().reduce(folder) { try $0.folder($1) }
        try place.write(name, data)
    }

    override func note(in draft: inout EditorDraft) { draft.backup = address }
}

/// A file on the console. When the settings change while the file is open, it still belongs to the same console.
final class JsonConsoleSource: JsonSource, @unchecked Sendable {
    private let address: FtpAddress
    private let path: String

    init(_ address: FtpAddress, _ path: String) {
        self.address = address
        self.path = path
        super.init(RemotePath.nameOf(path), address.host + ": " + path)
    }

    override var kind: JobKind { .console }

    override func read(_ operation: Operation) throws -> [UInt8]? { try use(ConsoleFtp.connectToAny(address, operation)) { try $0.read(path, operation, maxSize: Self.maxSize) } }

    override func write(_ data: [UInt8], _ operation: Operation) throws { try use(ConsoleFtp.connectToAny(address, operation)) { try $0.write(path, data, operation) } }

    override func note(in draft: inout EditorDraft) { draft.consolePath = path }
}

/// The param.json of a package.
final class JsonPackageSource: JsonSource, @unchecked Sendable {
    private let file: StorageFile

    init(_ file: StorageFile) {
        self.file = file
        super.init("param.json", file.location)
    }

    override var isReadOnly: Bool { true }

    override func read(_ operation: Operation) throws -> [UInt8]? {
        guard let json = try use(Ps5Package.open(file), { $0.paramJson }) else { throw UserException(t("{0} contains no readable param.json.", file.name)) }
        return json.utf8Bytes
    }

    override func write(_ data: [UInt8], _ operation: Operation) throws { throw UserException(t("Files inside of a package cannot be changed.")) }
}
