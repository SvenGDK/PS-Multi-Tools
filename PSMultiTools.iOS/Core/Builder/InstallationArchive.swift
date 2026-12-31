// From LibProsperoPkg, a library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GNU General Public License, version 3
import Foundation

/// Writes the installation data at the end of a debug package: a ZIP archive without compression. Its files:
///
///     common/etc/naps_meta_18.dat, 300, 301, 302, 308   see NapsData
///     common/etc/pfsimage.xml                           see ImageDescription
///     common/etc/playgo-chunk.dat                       the same file as in the container
///     config/<content id>/playgo-chunk.crc              CRC-32C of every 64 KB in front of the archive
///
/// The console depends on the exact values: "version made by" is 0, there are no extra fields, and the time is always the same.
final class InstallationArchive {
    private struct Member {
        let path: [UInt8]
        let offset: Int
        let size: Int
        let checksum: Int
    }

    /// Counts and hashes what is written.
    private final class MemberOutput: ByteOutput {
        private let stream: ByteOutput
        private let operation: Operation
        let checksum = Crc32()
        private(set) var size = 0

        init(_ stream: ByteOutput, _ operation: Operation) {
            self.stream = stream
            self.operation = operation
        }

        override func write(_ data: UnsafeRawPointer, _ count: Int) throws {
            try operation.throwIfCancelled()
            try stream.write(data, count)
            checksum.update(UnsafeRawBufferPointer(start: data, count: count))
            size += count
        }
    }

    private static let headerSize = 30
    private static let rowSize = 46

    private let target: RandomTarget
    private let start: Int
    private let operation: Operation
    private let stream: TargetOutput
    private var members: [Member] = []

    /// - Parameter start: Place of the archive in `target`.
    init(target: RandomTarget, start: Int, operation: Operation) {
        self.target = target
        self.start = start
        self.operation = operation
        stream = TargetOutput(target, start: start)
    }

    func add(_ path: String, _ content: [UInt8]) throws { try add(path) { try $0.write(content) } }

    /// Adds a file. Its header is written after the content, when size and checksum are known.
    func add(_ path: String, _ write: (ByteOutput) throws -> Void) throws {
        let name = FileSystem.bytesOf(path)
        let offset = stream.position - start
        try stream.writeZeros(Self.headerSize + name.count)
        let output = MemberOutput(stream, operation)
        try write(output)
        let member = Member(path: name, offset: offset, size: output.size, checksum: output.checksum.value)
        members.append(member)

        var header = bytes(Self.headerSize)
        header.putI32le(0, 0x0403_4B50)
        Self.writeCommon(&header, 4, member)
        let end = stream.position
        try stream.seek(start + offset)
        try stream.write(header + name)
        try stream.seek(end)
    }

    /// Writes the list of all files.
    func finish() throws {
        let list = stream.position - start
        for member in members {
            var row = bytes(Self.rowSize)
            row.putI32le(0, 0x0201_4B50)
            Self.writeCommon(&row, 6, member)
            row.putI32le(42, member.offset)
            try stream.write(row + member.path)
        }
        var end = bytes(22)
        end.putI32le(0, 0x0605_4B50)
        end.putU16le(8, members.count)
        end.putU16le(10, members.count)
        end.putI32le(12, stream.position - start - list)
        end.putI32le(16, list)
        try stream.write(end)
        try stream.flush()
        try target.truncate(stream.position)
    }

    /// The part that the header of a file and its row in the list have in common. All files are stored as they are.
    private static func writeCommon(_ header: inout [UInt8], _ at: Int, _ member: Member) {
        header.putU16le(at, 20) // needed version: 2.0
        header.putI32le(at + 6, 0x0021_0000) // 1980-01-01 00:00
        header.putI32le(at + 10, member.checksum)
        header.putI32le(at + 14, member.size)
        header.putI32le(at + 18, member.size)
        header.putU16le(at + 22, member.path.count)
    }
}
