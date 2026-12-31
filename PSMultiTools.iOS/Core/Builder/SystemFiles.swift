// From LibProsperoPkg, a library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GNU General Public License, version 3
// The library names LibOrbisPkg as the source of this part, Copyright (c) 2018-2020 Maxton. License: LGPL-3.0
import Foundation

/// Checks and repairs files in sce_sys, and makes the keystone.
enum SystemFiles {
    private static let npbindSize = 532
    private static let nptitleSize = 160

    // Archives with the trophies and activities (UCP).
    private static let archiveMagic = 0xB228_C60A
    private static let archiveHeader = 0x60
    private static let archiveHash = 0x1C
    private static let archiveHashSize = 20

    // The keys for both hashes in a keystone.
    private static let passcodeKey = parseHex("FE2F86DC4C110C93B1F687D2DA21B87862FD16E31DC0F0A8321035FDDF6C56B7")!
    private static let keystoneKey = parseHex("4BAC100583DC7ED2178D0CE199FEE9A2D72C7B7B0A10B72FE4BE51D8BCA18828")!

    /// Makes sce_sys/keystone from the passcode. The console uses it for the saved data of an application: 32 bytes with a name and the version 3, the keyed hash
    /// of the passcode, and the keyed hash of both.
    static func createKeystone(_ passcode: String) -> [UInt8] {
        let header = Array("keystone".utf8) + [3, 0, 1] + bytes(21)
        let start = header + hmacSha256(passcodeKey, FileSystem.bytesOf(passcode))
        return start + hmacSha256(keystoneKey, start)
    }

    /// Archives with trophies and activities have the SHA-1 of the complete file in them, and the console refuses edited ones with the old hash. Returns the file
    /// with the right hash, or the same file when it is right or when it is something else.
    static func repairArchive(_ file: SourceFile, _ operation: Operation) throws -> SourceFile {
        if file.size < archiveHeader { return file }
        var start = try file.readStart(archiveHeader)
        if start.u32be(0) != archiveMagic { return file }
        let stored = start.part(archiveHash, archiveHashSize)
        start.put(archiveHash, bytes(archiveHashSize))

        let digest = Digests.sha1()
        digest.update(start)
        try use(file.open()) { source in
            var buffer = bytes(1 << 18)
            var position = archiveHeader
            while position < file.size {
                try operation.throwIfCancelled()
                let count = min(buffer.count, file.size - position)
                try source.readFully(position, &buffer, offset: 0, count: count)
                digest.update(buffer, offset: 0, count: count)
                position += count
            }
        }
        let hash = digest.digest()
        if hash == stored { return file }
        start.put(archiveHash, hash)
        return SourceFile(path: file.path, size: file.size) { [start] in ChangedStart(try file.open(), start) }
    }

    /// A file with other bytes at its start.
    private final class ChangedStart: RandomSource {
        private let source: RandomSource
        private let start: [UInt8]

        init(_ source: RandomSource, _ start: [UInt8]) {
            self.source = source
            self.start = start
        }

        var size: Int { source.size }

        func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
            if position >= start.count { return try source.read(position, buffer, count) }
            let part = min(count, start.count - position)
            start.withUnsafeBytes { buffer.copyMemory(from: $0.baseAddress! + position, byteCount: part) }
            return part
        }

        func close() { source.close() }
    }

    /// Checks a file that only the server of the publisher can make. A package gets it as it is, so a damaged one is found before.
    /// - Parameter name: The path below sce_sys in lower case.
    /// - Returns: The first problem, or nil. All files without a check are right.
    static func problemOf(_ name: String, _ file: SourceFile) throws -> String? {
        switch name {
        case "npbind.dat": file.size == npbindSize ? problemOfNpbind(try file.read()) : wrongSize(npbindSize, file.size)
        case "nptitle.dat": file.size == nptitleSize ? problemOfNptitle(try file.read()) : wrongSize(nptitleSize, file.size)
        default: nil
        }
    }

    private static func problemOfNpbind(_ data: [UInt8]) -> String? {
        if data.u32be(0) != 0xD294_A018 { return t(mark("LibProsperoPkg", "This is not an npbind.dat.")) }
        if data.u32be(4) != 1 { return t(mark("LibProsperoPkg", "The file has an unknown version.")) }
        let size = data.u32be(0x0C)
        if size != npbindSize { return t(mark("LibProsperoPkg", "The file is damaged. Its header has the size {0}."), size) }

        // Values have a number, a size and their data. The one with the number 0x10 is the communication ID. The signature starts at 0x200.
        var position = 0x80
        while position + 4 <= 0x200 {
            let number = data.u16be(position)
            let length = data.u16be(position + 2)
            if number == 0 { break }
            if position + 4 + length > data.count { return t(mark("LibProsperoPkg", "The file is damaged. A value goes beyond its end.")) }
            if number == 0x10 {
                if isEmpty(data, position + 4, length) { break }
                return nil
            }
            position += 4 + length
        }
        return t(mark("LibProsperoPkg", "The file has no communication ID."))
    }

    private static func problemOfNptitle(_ data: [UInt8]) -> String? {
        if !data.hasAt(0, "NPTD") { return t(mark("LibProsperoPkg", "This is not an nptitle.dat.")) }
        if data.u32be(4) != 0x80 { return t(mark("LibProsperoPkg", "The file is damaged. Its signature is at the wrong place.")) }
        if isEmpty(data, 0x10, 16) { return t(mark("LibProsperoPkg", "The file has no title ID.")) }
        return nil
    }

    /// True for a text that only has zeros.
    private static func isEmpty(_ data: [UInt8], _ offset: Int, _ count: Int) -> Bool { data[offset..<offset + count].allSatisfy { $0 == 0 } }

    private static func wrongSize(_ expected: Int, _ size: Int) -> String { t(mark("LibProsperoPkg", "The file must have {0} bytes. It has {1}."), expected, size) }
}
