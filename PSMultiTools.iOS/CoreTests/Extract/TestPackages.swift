import XCTest
@testable import Core

/// Packages that the desktop program built with LibOrbisPkg and LibProsperoPkg. The test files have them without encryption and without the random bytes in some
/// of their files, so they are small. The checksum shows that the package is the same one again.
enum TestPackages {
    /// The passcode of all packages that do not use zeros.
    static let passcode = "abcdefghijklmnopqrstuvwxyz012345"
    static let zeros = "00000000000000000000000000000000"
    static let ps4AppId = "UP0000-CUSA00001_00-TESTPACKAGE00001"
    static let ps4AddonId = "EP0000-CUSA00002_00-ADDON00000000001"
    static let ps5AppId = "UP9000-PPSA00000_00-PROSPERO00000000"
    static let ps5KeyId = "EP1000-PPSA00001_00-ENCRYPTED0000001"
    private static let imageStart = 0x10000

    static let ps4App = ps4("ps4-app", zeros, random(330_001))
    static let ps4Addon = ps4("ps4-addon", passcode, random(66_000, place: 1 << 20))

    /// A package that needs no key.
    static let ps5App = check("ps5-app", Stored("ps5-app", random(330_001)).data)

    /// An encrypted package.
    static let ps5Key: [UInt8] = {
        let stored = Stored("ps5-key", ps5Noise())
        var data = stored.data
        let superblock = data.i64le(0x20) - imageStart
        let cipher = cipherOf(data, imageStart + superblock, true)
        for block in 0..<data.i64le(0x18) / imageStart where block != superblock / imageStart {
            cipher.process(stored.inner.contains(block) ? block : block | 0x8000_0000_0000, &data, imageStart * (block + 1), imageStart)
        }
        return check("ps5-key", data)
    }()

    // Packages as older programs build them: the superblock is in front of the files. The names tell the form of the inner image.
    static let ps5Plain = old("ps5-plain", false, ps5Noise())
    static let ps5Zlib = old("ps5-zlib", false, ps5Noise())
    static let ps5Kraken = old("ps5-kraken", true, ps5Noise())
    static let ps5Direct = old("ps5-direct", true, ps5Noise())

    /// Its block table has the form that LibProsperoPkg wrote up to version 2.6.0. Two files cannot be read any more.
    static let ps5Old = old("ps5-old", false, random(532_248, place: 1 << 20))

    /// The inner image is encrypted, too, with the way to make keys that the first programs used.
    static let ps5Inner: [UInt8] = {
        var data = ps5Plain
        encrypt(&data, 0x70000, 0x180000, random(16, place: 99 * 8), false)
        encrypt(&data, imageStart, data.i64le(0x18), random(16, place: 55 * 8), true)
        let expected = "5584a0e3a87bca10259b382ccf449df9749875d73a1cd798fcea10bf0a506bcd"
        precondition(hash(data) == expected, "The package with two encrypted images is not the one of the desktop program.")
        return data
    }()

    /// Data in containers of version 2 and 3 for files that are compressed on their own.
    static func container(_ version: Int) -> [UInt8] { check("container-\(version)", Stored("container-\(version)", random(262_144, place: 1 << 21)).data) }

    /// What the desktop program extracted: checksum, size and path of each file, and the empty folders.
    static func list(_ name: String) -> [String] { Array(text(name).dropFirst()) }

    /// The same list for a folder.
    static func listOf(_ folder: DiskFolder) throws -> [String] {
        let entries = try folder.walk().sorted { $0.path < $1.path }
        let files = try entries.compactMap { path, entry in try (entry as? StorageFile).map { "\(hash(try $0.readAll())) \($0.size) \(path)" } }
        return files + (try entries.filter { try ($0.entry as? StorageFolder)?.list().isEmpty ?? false }.map { "empty 0 \($0.path)/" })
    }

    static func hash(_ data: [UInt8]) -> String { sha256(data).toHex().lowercased() }

    /// Random bytes. Every place has its own value, so the test files can leave them out.
    static func random(_ count: Int, place: Int = 0) -> [UInt8] {
        var data = bytes((count + 15) / 8 * 8)
        for i in stride(from: 0, to: data.count, by: 8) {
            var z = UInt64(place / 8 + i / 8 + 1) &* 0x9E37_79B9_7F4A_7C15
            z = (z ^ z >> 30) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ z >> 27) &* 0x94D0_49BB_1331_11EB
            data.putI64le(i, Int(bitPattern: UInt(z ^ z >> 31)))
        }
        data.removeLast(data.count - count)
        return data
    }

    static func resource(_ name: String) -> [UInt8] { try! Expected.bytes("extract/" + name) }

    private static func text(_ name: String) -> [String] { String(decoding: resource(name + ".txt"), as: UTF8.self).lines().filter { !$0.isEmpty } }

    private static func check(_ name: String, _ data: [UInt8]) -> [UInt8] {
        precondition("\(hash(data)) \(data.count)" == text(name)[0], "The package \(name) is not the one of the desktop program.")
        return data
    }

    private static func ps5Noise() -> [UInt8] { random(262_244, place: 1 << 20) }

    private static func ps4(_ name: String, _ passcode: String, _ noise: [UInt8]) -> [UInt8] {
        let stored = Stored(name, noise)
        var data = stored.data
        let start = data.i64be(0x410)
        let key = PackageKeys.fromPasscode(data.zeroTerminated(0x40, 0x30), passcode, PackageKeys.image, PackageKeys.sha256)
        let (dataKey, tweakKey) = PackageKeys.ofImage(key, data.part(start + 0x370, 16), false)
        let cipher = AesXts(dataKey: dataKey, tweakKey: tweakKey, decrypt: false)
        for sector in 16..<data.i64be(0x418) / 0x1000 where !stored.open.contains(sector) { cipher.process(sector, &data, start + sector * 0x1000, 0x1000) }
        return check(name, data)
    }

    private static func old(_ name: String, _ isEncrypted: Bool, _ noise: [UInt8]) -> [UInt8] {
        // These packages have the container of the encrypted one.
        let container = ps5Key.i64le(0x58)
        let size = ps5Key.i64be(container + 0x20) + ps5Key.i64be(container + 0x28)
        var data = Stored(name, noise).data
        if isEncrypted { encryptSectors(&data, imageStart, data.count - imageStart, true) }
        return check(name, data + ps5Key.part(container, size))
    }

    /// Encrypts an image with its superblock in front.
    private static func encrypt(_ data: inout [UInt8], _ start: Int, _ size: Int, _ seed: [UInt8], _ isNew: Bool) {
        data[start + 0x1C] |= 4
        data.put(start + 0x370, seed)
        encryptSectors(&data, start, size, isNew)
    }

    private static func encryptSectors(_ data: inout [UInt8], _ start: Int, _ size: Int, _ isNew: Bool) {
        let cipher = cipherOf(data, start, isNew)
        for sector in 16..<size / 0x1000 { cipher.process(sector, &data, start + sector * 0x1000, 0x1000) }
    }

    private static func cipherOf(_ data: [UInt8], _ superblock: Int, _ isNew: Bool) -> AesXts {
        let key = PackageKeys.fromPasscode(ps5KeyId, passcode, PackageKeys.image, PackageKeys.sha3)
        let (dataKey, tweakKey) = PackageKeys.ofImage(key, data.part(superblock + 0x370, 16), isNew)
        return AesXts(dataKey: dataKey, tweakKey: tweakKey, decrypt: false)
    }

    private struct Stored {
        /// Sectors that are not encrypted.
        let open: Set<Int>

        /// The blocks of the inner image.
        let inner: Range<Int>
        let data: [UInt8]

        init(_ name: String, _ noise: [UInt8]) {
            let file = try! Zlib.gunzip(TestPackages.resource(name + ".gz"))
            var at = 0
            func number() -> Int {
                at += 4
                return file.i32le(at - 4)
            }
            func place() -> Int {
                at += 8
                return file.i64le(at - 8)
            }
            open = Set((0..<number()).map { _ in number() })
            let first = number()
            inner = first..<number()
            let parts = (0..<number()).map { _ in (place: place(), from: place(), count: number()) }
            var data = Array(file[at...])
            for part in parts { data.put(part.place, noise, from: part.from, count: part.count) }
            self.data = data
        }
    }
}

/// A file in memory with a name.
final class TestPackageFile: StorageFile {
    let name: String
    private let data: [UInt8]

    /// Reads from this place on fail.
    var failFrom = Int.max
    var failure: () -> Error = { IOException("The cable is out.") }
    private(set) var isOpen = false

    init(_ name: String, _ data: [UInt8]) {
        self.name = name
        self.data = data
    }

    var modified: Int { 0 }
    var location: String { name }
    var identity: String { name }
    var size: Int { data.count }

    private final class Content: RandomSource {
        private let file: TestPackageFile
        private let memory: MemorySource

        init(_ file: TestPackageFile) {
            self.file = file
            memory = MemorySource(file.data)
        }

        var size: Int { memory.size }

        func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
            // A drive refuses such a place, too. The code has to check it before.
            precondition(position >= 0 && count >= 0)
            if position + count > file.failFrom { throw file.failure() }
            return memory.read(position, buffer, count)
        }

        func close() { file.isOpen = false }
    }

    func open() throws -> RandomSource {
        isOpen = true
        return Content(self)
    }

    func edit() throws -> RandomTarget { fatalError() }

    func replace(_ data: [UInt8]) throws { fatalError() }

    func rename(_ name: String) throws -> StorageEntry { fatalError() }

    func delete() throws { fatalError() }
}

/// A folder that forgets everything.
final class NoFolder: StorageFolder {
    let name = "none"
    let modified = 0
    let location = "none"
    let identity = "none"
    let free: Int? = nil

    private final class Target: RandomTarget {
        let size = 0

        func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) -> Int { -1 }

        func write(_ position: Int, _ buffer: UnsafeRawPointer, _ count: Int) {}

        func truncate(_ size: Int) {}
    }

    private final class NoFile: PendingFile {
        private let name: String
        let target: RandomTarget = Target()

        init(_ name: String) { self.name = name }

        func commit() -> StorageFile { TestPackageFile(name, []) }

        func close() {}
    }

    func list() -> [StorageEntry] { [] }

    func folder(_ name: String) -> StorageFolder { self }

    func rename(_ name: String) throws -> StorageEntry { fatalError() }

    func delete() throws { fatalError() }

    func create(_ name: String) -> PendingFile { NoFile(name) }
}

/// A folder whose behavior a test changes in some points.
final class ChangedFolder: StorageFolder {
    private let folder: DiskFolder
    var free: Int?
    var onFolder: () -> Void = {}
    var onCreate: (String) -> Void = { _ in }

    init(_ folder: DiskFolder) {
        self.folder = folder
        free = folder.free
    }

    var name: String { folder.name }
    var modified: Int { folder.modified }
    var location: String { folder.location }
    var identity: String { folder.identity }

    func list() throws -> [StorageEntry] { try folder.list() }

    func find(_ name: String) throws -> StorageEntry? { try folder.find(name) }

    func folder(_ name: String) throws -> StorageFolder {
        onFolder()
        let changed = ChangedFolder(try folder.folder(name) as! DiskFolder)
        changed.free = free
        changed.onFolder = onFolder
        changed.onCreate = onCreate
        return changed
    }

    func create(_ name: String) throws -> PendingFile {
        let file = try folder.create(name)
        onCreate(name)
        return file
    }

    func rename(_ name: String) throws -> StorageEntry { try folder.rename(name) }

    func delete() throws { try folder.delete() }
}

extension RandomSource {
    /// Everything, also when the size is not the one of a file.
    func readWhole() throws -> [UInt8] {
        var data = bytes(size)
        try readFully(0, &data)
        return data
    }
}
