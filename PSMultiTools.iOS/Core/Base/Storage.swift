import Foundation

/// A file or folder of the device, a USB drive or another app.
protocol StorageEntry: AnyObject {
    var name: String { get }

    /// Time of the last change in milliseconds since 1970, 0 when it is not known.
    var modified: Int { get }

    /// The place in words for the user.
    var location: String { get }

    /// Two objects with the same value stand for the same file.
    var identity: String { get }

    /// Gives the entry another name and returns it.
    func rename(_ name: String) throws -> StorageEntry

    func delete() throws
}

protocol StorageFile: StorageEntry {
    var size: Int { get }

    /// True when the app can neither change nor replace the file.
    var isLocked: Bool { get }

    func open() throws -> RandomSource

    /// Opens the file for changes in place.
    func edit() throws -> RandomTarget

    /// Replaces the complete content.
    func replace(_ data: [UInt8]) throws

    /// Sets the time of the last change, in milliseconds since 1970.
    func setModified(_ time: Int)
}

protocol StorageFolder: StorageEntry {
    func list() throws -> [StorageEntry]

    /// The entry with a name in upper or lower case, nil when there is none.
    func find(_ name: String) throws -> StorageEntry?

    /// The folder with this name. It is created when it is missing.
    func folder(_ name: String) throws -> StorageFolder

    /// A new file that gets its final name when it is complete. An existing file is only replaced at the end.
    func create(_ name: String) throws -> PendingFile

    /// Free bytes, nil when the system cannot tell.
    var free: Int? { get }
}

/// A file in work. Without `commit` nothing is left of it.
protocol PendingFile: Closeable {
    var target: RandomTarget { get }

    func commit() throws -> StorageFile
}

extension StorageFile {
    var isLocked: Bool { false }

    func setModified(_ time: Int) {}

    /// Everything in the file. For small files.
    func readAll(maxSize: Int = 256 << 20) throws -> [UInt8] { try use(open()) { try $0.readAll(maxSize: maxSize) } }
}

extension StorageFolder {
    func find(_ name: String) throws -> StorageEntry? { try found(name, in: list()) }

    /// Goes through everything below the folder, with the path from there. Folders come before their content. The block returns false to stop.
    @discardableResult
    func visit(_ operation: Operation? = nil, prefix: String = "", _ block: (String, StorageEntry) throws -> Bool) throws -> Bool {
        try operation?.throwIfCancelled()
        for entry in try list().sortedBy({ $0.name.lowercased() }) {
            let path = prefix + entry.name
            if try !block(path, entry) { return false }
            if let folder = entry as? StorageFolder, try !folder.visit(operation, prefix: path + "/", block) { return false }
        }
        return true
    }

    /// Everything below the folder, with the path from there. Folders come before their content.
    func walk(_ operation: Operation? = nil, prefix: String = "") throws -> [(path: String, entry: StorageEntry)] {
        var all: [(path: String, entry: StorageEntry)] = []
        try visit(operation, prefix: prefix) {
            all.append(($0, $1))
            return true
        }
        return all
    }

    /// The file or folder at a path such as "sce_sys/param.json", nil when it does not exist.
    func at(_ path: String) throws -> StorageEntry? {
        var entry: StorageEntry = self
        for part in path.split(separator: "/") {
            guard let next = try (entry as? StorageFolder)?.find(String(part)) else { return nil }
            entry = next
        }
        return entry
    }

    func fileAt(_ path: String) throws -> StorageFile? { try at(path) as? StorageFile }

    /// A name that no entry of the folder has: "name (2).ext" when it is taken, or "Game 1.0 (2)" for a folder.
    func uniqueName(_ name: String, isFolder: Bool = false) throws -> String {
        let taken = Set(try list().map { $0.name.lowercased() })
        let (stem, ending) = isFolder ? (name, "") : FileNames.split(name)
        var number = 1
        while true {
            let next = number == 1 ? name : "\(stem) (\(number))\(ending)"
            if !taken.contains(next.lowercased()), try find(next) == nil { return next }
            number += 1
        }
    }

    /// True when the app cannot replace the file with this name.
    func isLocked(_ name: String) -> Bool { ((try? find(name)) as? StorageFile)?.isLocked == true }

    /// Stops with a clear message when the app cannot write a file with this name. Long jobs ask at their start, not at the end.
    func requireUnlocked(_ name: String) throws {
        if isLocked(name) { throw lockedError(name) }
    }

    /// Writes a small file in one step.
    @discardableResult
    func write(_ name: String, _ data: [UInt8]) throws -> StorageFile {
        let file = try create(name)
        defer { file.close() }
        try file.target.write(0, data)
        return try file.commit()
    }

    /// Writes a file with a stream and removes the partial file on errors.
    @discardableResult
    func write(_ name: String, _ block: (TargetOutput) throws -> Void) throws -> StorageFile {
        let file = try create(name)
        defer { file.close() }
        let output = TargetOutput(file.target)
        try block(output)
        try output.flush()
        return try file.commit()
    }

    /// Stops with a clear message when the folder has not enough space.
    func requireSpace(_ bytes: Int) throws {
        guard let free, free < bytes else { return }
        throw UserException(t("Not enough space in {0}. Needed: {1}, free: {2}.", location, ByteSize.format(bytes), ByteSize.format(free)))
    }
}

private func found(_ name: String, in entries: [StorageEntry]) -> StorageEntry? {
    entries.first { $0.name == name } ?? entries.first { $0.name.equalsIgnoreCase(name) }
}

private func lockedError(_ name: String) -> UserException {
    UserException(t("{0} belongs to another app or to an earlier installation of this one, so the app cannot replace it. Use another name, or delete the file first.", name))
}

/// File name rules that work on every system, also on the drives of the consoles.
enum FileNames {
    /// Removes everything that is not allowed in a file name.
    static func clean(_ name: String, fallback: String = "file") -> String {
        var text = String.UnicodeScalarView()
        for sign in name.precomposedStringWithCanonicalMapping.unicodeScalars {
            // Marks for the reading direction come from Arabic and Persian texts. They are invisible and must not get into a name.
            if sign.value < 32 || (0x2066...0x2069).contains(sign.value) || sign.value == 0x200E || sign.value == 0x200F { continue }
            switch sign {
            case ":", "/", "\\": text.append("-")
            case "<", ">", "\"", "|", "?", "*": text.append("_")
            default: text.append(sign)
            }
        }
        let clean = String(text).trim().trimEnd(". ")
        if clean.isEmpty { return fallback }
        if clean.utf16.count <= 200 { return clean }
        let (stem, ending) = split(clean)
        return beginning(stem, 180) + beginning(ending, 20)
    }

    /// The first signs of a name. The drives allow 255 units of UTF-16, and one sign can have several of them.
    static func beginning(_ name: String, _ units: Int) -> String {
        var end = name.startIndex
        var left = units
        for (place, sign) in zip(name.indices, name) {
            left -= sign.utf16.count
            if left < 0 { break }
            end = name.index(after: place)
        }
        return String(name[..<end])
    }

    /// "game.pkg" becomes "game" and ".pkg".
    static func split(_ name: String) -> (stem: String, ending: String) {
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return (name, "") }
        return (String(name[..<dot]), String(name[dot...]))
    }

    static func stem(_ name: String) -> String { split(name).stem }

    /// Extension with point in lower case, "" when there is none.
    static func ending(_ name: String) -> String { split(name).ending.lowercased() }

    /// The parts of a path that comes from a package, archive or server. Paths that would leave the target folder are refused.
    static func partsInside(_ relative: String) throws -> [String] {
        let parts = relative.replacingOccurrences(of: "\\", with: "/").split(separator: "/").map(String.init)
        if parts.contains(where: { $0 == "." || $0 == ".." }) { throw UserException(t("The entry \"{0}\" points outside of the target folder.", relative)) }
        return parts.map { clean($0, fallback: "_") }
    }

    /// The paths in the same order, each of them only once. Two files of a console can get the same name on this device, for example "a" and "a ".
    /// Then the second one becomes "a (2)".
    /// - Parameter ignoresCase: False for drives that tell "a" and "A" apart.
    static func distinct(_ paths: [String], ignoresCase: Bool = true) -> [String] {
        var used: Set<String> = []
        return paths.map { path in
            let (stem, ending) = split(path.substringAfterLast("/"))
            let folder = path.contains("/") ? path.substringBeforeLast("/") + "/" : ""
            var next = path
            var number = 1
            while !used.insert(ignoresCase ? next.lowercased() : next).inserted {
                number += 1
                next = "\(folder)\(stem) (\(number))\(ending)"
            }
            return next
        }
    }
}

/// Creates files at relative paths below a folder. It remembers the folders, because looking them up again and again is slow. Can be used from several threads.
final class FolderWriter: @unchecked Sendable {
    private let root: StorageFolder
    private let lock = Lock()
    private var folders: [String: StorageFolder] = [:]

    init(_ root: StorageFolder) { self.root = root }

    @discardableResult
    func folder(_ path: String) throws -> StorageFolder {
        try lock.run {
            var folder = root
            var key = ""
            for part in try FileNames.partsInside(path) {
                key += "/" + part
                let next = try folders[key] ?? folder.folder(part)
                folders[key] = next
                folder = next
            }
            return folder
        }
    }

    func create(_ path: String) throws -> PendingFile {
        let parts = try FileNames.partsInside(path)
        guard let name = parts.last else { throw UserException(t("The entry \"{0}\" points outside of the target folder.", path)) }
        return try folder(parts.dropLast().joined(separator: "/")).create(name)
    }

    @discardableResult
    func write(_ path: String, _ data: [UInt8]) throws -> StorageFile {
        let file = try create(path)
        defer { file.close() }
        try file.target.write(0, data)
        return try file.commit()
    }

    @discardableResult
    func write(_ path: String, _ block: (TargetOutput) throws -> Void) throws -> StorageFile {
        let file = try create(path)
        defer { file.close() }
        let output = TargetOutput(file.target)
        try block(output)
        try output.flush()
        return try file.commit()
    }
}

/// How the user sees paths. The app replaces the long beginning that all paths of iOS have.
enum ShownPaths {
    static let change = Atomic<(String) -> String> { $0 }

    static func of(_ path: String) -> String { change.value(path) }
}

private func infoOf(_ path: String) -> stat? {
    var info = stat()
    return stat(path, &info) == 0 ? info : nil
}

private func isFolder(_ info: stat) -> Bool { info.st_mode & S_IFMT == S_IFDIR }

private func timeOf(_ path: String) -> Int { infoOf(path).map { Int($0.st_mtimespec.tv_sec) * 1000 + Int($0.st_mtimespec.tv_nsec) / 1_000_000 } ?? 0 }

private func join(_ folder: String, _ name: String) -> String { folder.hasSuffix("/") ? folder + name : folder + "/" + name }

/// The last part of a path. Scans of large folders read it very often, so entries keep it.
///
/// Drives of Apple return "Ü" as two signs, the letter and its dots. Packages, images and consoles need it as one sign, like the desktop program writes it.
/// The path stays as it is, the system finds files with both forms.
private func lastPart(_ path: String) -> String {
    let name = path.utf8.lastIndex(of: 47).map { String(path[path.utf8.index(after: $0)...]) } ?? path
    return name.utf8.allSatisfy { $0 < 128 } ? name : name.precomposedStringWithCanonicalMapping
}

/// A file on a drive with a normal path.
final class DiskFile: StorageFile {
    let path: String
    let name: String
    /// Keeps the permission for files outside of the app, see ``DiskFolder``.
    let access: AnyObject?

    init(_ path: String, access: AnyObject? = nil) {
        self.path = path
        self.access = access
        name = lastPart(path)
    }

    var identity: String { path }

    var size: Int { infoOf(path).map { Int($0.st_size) } ?? 0 }

    var isLocked: Bool { infoOf(path) != nil && Darwin.access(path, W_OK) != 0 }

    var modified: Int { timeOf(path) }

    var location: String { ShownPaths.of(path) }

    func open() throws -> RandomSource {
        guard let info = infoOf(path) else { throw IOException.system(errno, path) }
        if isFolder(info) { throw FileNotFoundException(path) }
        return try FileTarget(path, access: access)
    }

    func edit() throws -> RandomTarget { try FileTarget(path, writable: true, access: access) }

    func replace(_ data: [UInt8]) throws { try DiskFolder(path.substringBeforeLast("/"), access: access).write(name, data) }

    func setModified(_ time: Int) { quietly { try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: Double(time) / 1000)], ofItemAtPath: path) } }

    func rename(_ name: String) throws -> StorageEntry { DiskFile(try renamed(path, name), access: access) }

    func delete() throws {
        if unlink(path) != 0 && errno != ENOENT { throw IOException(t("{0} could not be deleted.", name), cause: IOException.system()) }
    }
}

/// A folder on a drive with a normal path.
final class DiskFolder: StorageFolder {
    let path: String
    let name: String
    /// iOS only lets the app use a folder that the user has chosen as long as this object exists. All files and folders below it keep it, too.
    let access: AnyObject?

    init(_ path: String, access: AnyObject? = nil) {
        let clean = path.utf8.count > 1 && path.hasSuffix("/") ? path.trimEnd("/") : path
        self.path = clean
        self.access = access
        name = lastPart(clean)
    }

    var identity: String { path }

    var modified: Int { timeOf(path) }

    var location: String { ShownPaths.of(path) }

    var free: Int? {
        var url = URL(fileURLWithPath: path, isDirectory: true)
        while infoOf(url.path) == nil && url.path != "/" { url.deleteLastPathComponent() }
        guard let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey]) else { return nil }
        // Drives that are not part of the device only know the second value.
        let free = max(Int(values.volumeAvailableCapacityForImportantUsage ?? 0), values.volumeAvailableCapacity ?? 0)
        return free > 0 ? free : nil
    }

    func list() throws -> [StorageEntry] {
        guard let folder = opendir(path) else {
            if errno == ENOENT || errno == ENOTDIR { return [] }
            throw IOException.system(errno, path)
        }
        defer { closedir(folder) }
        var entries: [StorageEntry] = []
        while let entry = readdir(folder) {
            let name = withUnsafeBytes(of: entry.pointee.d_name) { String(decoding: $0.prefix(Int(entry.pointee.d_namlen)), as: UTF8.self) }
            if name == "." || name == ".." { continue }
            entries.append(entryOf(name, isFolder: entry.pointee.d_type == DT_DIR ? true : entry.pointee.d_type == DT_REG ? false : infoOf(join(path, name)).map(isFolder) ?? false))
        }
        return entries
    }

    private func entryOf(_ name: String, isFolder: Bool) -> StorageEntry { isFolder ? DiskFolder(join(path, name), access: access) : DiskFile(join(path, name), access: access) }

    func find(_ name: String) throws -> StorageEntry? {
        if let info = infoOf(join(path, name)) { return entryOf(name, isFolder: isFolder(info)) }
        return found(name, in: try list())
    }

    func folder(_ name: String) throws -> StorageFolder {
        let folder = join(path, name)
        try makeFolder(folder)
        return DiskFolder(folder, access: access)
    }

    private func makeFolder(_ path: String) throws {
        if let info = infoOf(path), isFolder(info) { return }
        do {
            try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        } catch {
            throw UserException(t("The folder {0} could not be created.", ShownPaths.of(path)), cause: error)
        }
    }

    func create(_ name: String) throws -> PendingFile {
        try makeFolder(path)
        let target = join(path, name)
        let existing = infoOf(target)
        // A long job would only notice it at its end.
        if let existing, isFolder(existing) { throw UserException(t("{0} is a folder, not a file.", name)) }
        if existing != nil && Darwin.access(target, W_OK) != 0 { throw lockedError(name) }
        return DiskPendingFile(target, replaces: existing != nil, access: access)
    }

    func rename(_ name: String) throws -> StorageEntry { DiskFolder(try renamed(path, name), access: access) }

    func delete() throws {
        do {
            try FileManager.default.removeItem(atPath: path)
        } catch {
            if infoOf(path) != nil { throw IOException(t("{0} could not be deleted.", name), cause: error) }
        }
    }
}

private func renamed(_ path: String, _ name: String) throws -> String {
    let target = join(path.substringBeforeLast("/"), name)
    let old = path.substringAfterLast("/")
    // Drives of consoles do not tell upper and lower case apart, so a change of the case is no other file.
    if infoOf(target) != nil && !old.equalsIgnoreCase(name) { throw UserException(t("{0} already exists.", name)) }
    if Darwin.rename(path, target) != 0 { throw UserException(t("{0} could not be renamed.", old), cause: IOException.system()) }
    return target
}

private final class DiskPendingFile: PendingFile {
    private let final: String
    /// The folder already has a file with this name. It stays as it is until the new one is complete.
    private let replaces: Bool
    private let access: AnyObject?
    // The Files app does not show files with a leading point.
    private let temporary: String
    private let content: SmallFirstTarget
    private var isDone = false

    init(_ final: String, replaces: Bool, access: AnyObject?) {
        self.final = final
        self.replaces = replaces
        self.access = access
        temporary = join(final.substringBeforeLast("/"), "." + FileNames.beginning(final.substringAfterLast("/"), 180) + "." + UUID().uuidString.prefix(8) + ".part")
        content = SmallFirstTarget(temporary, access: access)
    }

    deinit { close() }

    var target: RandomTarget { content }

    func commit() throws -> StorageFile {
        if try replaces || !saveAtOnce() {
            try content.saveToFile()
            content.close()
            if Darwin.rename(temporary, final) != 0 {
                unlink(final)
                if Darwin.rename(temporary, final) != 0 { throw UserException(t("The app could not save {0}.", final.substringAfterLast("/")), cause: IOException.system()) }
            }
        }
        isDone = true
        return DiskFile(final, access: access)
    }

    private func saveAtOnce() throws -> Bool {
        do {
            return try content.saveTo(final)
        } catch {
            unlink(final)
            throw error
        }
    }

    func close() {
        if isDone { return }
        isDone = true
        content.close()
        unlink(temporary)
    }
}

/// The content of a new file, in memory as long as it is small. Packages have thousands of small files, and creating and renaming a temporary file takes
/// longer than everything else.
final class SmallFirstTarget: RandomTarget {
    private static let limit = 1 << 20
    private let path: String
    private let access: AnyObject?
    private let lock = Lock()
    private var memory: [UInt8] = []
    private var disk: FileTarget?

    /// `path` is the file that gets the content when it grows. Until then it does not exist.
    init(_ path: String, access: AnyObject? = nil) {
        self.path = path
        self.access = access
    }

    var size: Int { lock.run { disk?.size ?? memory.count } }

    func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        let (file, read): (FileTarget?, Int) = lock.run {
            if let disk { return (disk, 0) }
            if count == 0 { return (nil, 0) }
            if position >= memory.count { return (nil, -1) }
            let read = min(count, memory.count - position)
            memory.withUnsafeBytes { buffer.copyMemory(from: $0.baseAddress! + position, byteCount: read) }
            return (nil, read)
        }
        return try file?.read(position, buffer, count) ?? read
    }

    func write(_ position: Int, _ buffer: UnsafeRawPointer, _ count: Int) throws {
        if count == 0 { return }
        let file: FileTarget? = try lock.run {
            if disk != nil || position + count > Self.limit { return try toDisk() }
            if memory.count < position + count { memory.append(contentsOf: repeatElement(0, count: position + count - memory.count)) }
            memory.withUnsafeMutableBytes { ($0.baseAddress! + position).copyMemory(from: buffer, byteCount: count) }
            return nil
        }
        try file?.write(position, buffer, count)
    }

    func truncate(_ size: Int) throws {
        let file: FileTarget? = try lock.run {
            if disk != nil || size > Self.limit { return try toDisk() }
            if size < memory.count { memory.removeLast(memory.count - size) } else { memory.append(contentsOf: repeatElement(0, count: size - memory.count)) }
            return nil
        }
        try file?.truncate(size)
    }

    private func toDisk() throws -> FileTarget {
        if let disk { return disk }
        let file = try FileTarget(path, writable: true, access: access)
        disk = file
        try file.write(0, memory)
        memory = []
        return file
    }

    /// Writes the content to another file when it is still in memory. Otherwise the result is false, and the content is in the file of this target.
    func saveTo(_ path: String) throws -> Bool {
        try lock.run {
            if disk != nil { return false }
            let file = try FileTarget(path, writable: true, access: access)
            defer { file.close() }
            try file.write(0, memory)
            return true
        }
    }

    /// Moves the content from the memory to the file of this target.
    func saveToFile() throws { _ = try lock.run { try toDisk() } }

    func close() { lock.run { disk?.close() } }
}
