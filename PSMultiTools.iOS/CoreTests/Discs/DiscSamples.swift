import XCTest
@testable import Core

/// Test data for discs. The lists with expected results come from the desktop program, which created its input in the same way.
enum DiscSamples {
    /// The lines of a log.
    final class Log: @unchecked Sendable {
        private let all = Atomic<[String]>([])

        var lines: [String] {
            get { all.value }
            set { all.value = newValue }
        }

        func add(_ line: String) { all.run { $0.append(line) } }
    }

    /// The longest noise for each seed. The tests need the same data again and again.
    private static let known = Atomic<[Int: [UInt8]]>([:])

    static func noise(_ seed: Int, _ count: Int) -> [UInt8] {
        let data = known.run { known in
            if let old = known[seed], old.count >= count { return old }
            let new = [UInt8](unsafeUninitializedCapacity: count) { buffer, filled in
                var state = Int64(seed) &* -0x61C8_8646_80B5_83EB &+ 1
                for i in 0..<count {
                    state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                    buffer[i] = UInt8(truncatingIfNeeded: state >> 56)
                }
                filled = count
            }
            known[seed] = new
            return new
        }
        return data.count == count ? data : data.part(0, count)
    }

    /// Blocks of 2048 bytes: zeros, noise, a repeated text, noise with few values.
    static func mixed(_ seed: Int, _ count: Int) -> [UInt8] {
        var data = noise(seed, count)
        let text = Array("The quick brown fox \(seed) jumps over the lazy dog. ".utf8)
        for i in 0..<count {
            switch (i / 2048 + seed) % 4 {
            case 0: data[i] = 0
            case 2: data[i] = text[i % text.count]
            case 3: data[i] &= 3
            default: break
            }
        }
        return data
    }

    /// Lines with numbers: every place is different, but the data can be compressed well.
    static func numbers(_ first: Int, _ count: Int) -> [UInt8] {
        var text: [UInt8] = []
        var i = first
        while text.count < count {
            text += (String(i).padStart(7, "0") + "\n").utf8
            i += 1
        }
        return text.part(0, count)
    }

    /// Complete sectors around blocks of 2048 bytes.
    static func raw(_ iso: [UInt8], _ mode: Int, size: Int = 2352, firstSector: Int = 150) -> [UInt8] {
        let count = iso.count / 2048
        var raw = bytes(count * size)
        for i in 0..<count {
            let start = i * size
            for at in start + 1..<start + 11 { raw[at] = 0xFF }
            Msf.writeBcd(&raw, start + 12, i + firstSector)
            raw[start + 15] = UInt8(mode)
            if mode == 2 {
                raw[start + 18] = 8
                raw[start + 22] = 8
            }
            raw.put(start + (mode == 2 ? 24 : 16), iso, from: i * 2048, count: 2048)
        }
        return raw
    }

    /// A file of the test resources. Files that end with ".gz" are expanded.
    static func resource(_ name: String) throws -> [UInt8] {
        let data = try Expected.bytes("discs/" + name)
        return name.hasSuffix(".gz") ? try Zlib.gunzip(data) : data
    }

    /// The files of the app for discs. The tests can also run in a copy of this folder, which has them next to the other test files.
    static func useAppFiles() {
        let folder = "PSMultiTools.Core/Data/Ps2"
        let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../" + folder).standardized.path
        let files = FileManager.default.fileExists(atPath: repository) ? repository : Expected.folder + "/../agents/discs/" + folder
        DiscFiles.load.value = { try DiskFile(files + "/" + $0).readAll() }
    }

    /// The lines of a text file. Git may have changed how they end.
    static func lines(_ name: String) throws -> [String] { try resource(name).text().trimEnd("\r\n").trimEnd("\r").trimEnd("\n").lines() }

    /// Lines "key=value" with the results of the desktop program.
    static func expected(_ name: String) throws -> [String: String] {
        try Dictionary(uniqueKeysWithValues: lines(name).map { ($0.substringBefore("="), expand($0.substringAfter("="))) })
    }

    private static func expand(_ text: String) -> String {
        var result = String.UnicodeScalarView()
        var isMark = false
        for sign in text.unicodeScalars {
            if isMark { result.append(sign == "n" ? "\n" : sign == "r" ? "\r" : sign) } else if sign != "\\" { result.append(sign) }
            isMark = !isMark && sign == "\\"
        }
        return String(result)
    }

    static func sha1(_ data: [UInt8]) -> String { Core.sha1(data).toHex() }

    static func sha1(_ source: RandomSource) throws -> String {
        let digest = Digests.sha1()
        defer { source.close() }
        var buffer = bytes(1 << 16)
        var done = 0
        while done < source.size {
            let read = try source.read(done, &buffer)
            if read <= 0 { break }
            digest.update(buffer, offset: 0, count: read)
            done += read
        }
        return digest.digest().toHex()
    }

    /// Name, size and SHA-1 of files.
    static func describe(_ files: [StorageFile]) throws -> String { try files.map { "\($0.name) \($0.size) \(try sha1($0.open()))" }.joined(separator: "\n") }

    /// The result of an action, or the message of its error.
    static func attempt(_ action: () throws -> String) -> String {
        do {
            return try action()
        } catch let error as UserException {
            return "! " + error.message
        } catch is EOFException {
            return "! end"
        } catch {
            return "unexpected: \(error)"
        }
    }

    static func text(_ file: StorageFile) throws -> String { try file.readAll().text() }

    /// An operation that keeps the lines of its log.
    static func logged() -> (Operation, Log) {
        let log = Log()
        return (Operation { log.add($0) }, log)
    }

    /// "True" and "False", as the desktop program writes them.
    static func name(_ value: Bool) -> String { value ? "True" : "False" }
}

extension DiskFolder {
    /// Writes a file, also into folders below, and returns it.
    @discardableResult
    func with(_ path: String, _ data: [UInt8]) throws -> DiskFile {
        let file = self.path + "/" + path
        try FileManager.default.createDirectory(atPath: file.substringBeforeLast("/"), withIntermediateDirectories: true)
        try Data(data).write(to: URL(fileURLWithPath: file))
        return DiskFile(file)
    }

    /// A new folder below this one.
    func newFolder(_ name: String = "folder " + UUID().uuidString.prefix(8)) throws -> DiskFolder { try folder(name) as! DiskFolder }

    /// Names of the files and folders in this one.
    func names() throws -> [String] { try list().map(\.name).sorted() }

    /// Paths of all files below.
    func paths() throws -> [String] { try walk().filter { $0.entry is StorageFile }.map(\.path).sorted() }

    /// Removes a file.
    func remove(_ path: String) throws { try FileManager.default.removeItem(atPath: self.path + "/" + path) }
}
