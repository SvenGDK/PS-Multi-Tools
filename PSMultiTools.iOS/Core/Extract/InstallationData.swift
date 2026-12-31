import Foundation

/// The tables for the installer of a PS5 package. They are in a ZIP archive behind the container.
final class InstallationData {
    /// A file of the archive.
    struct Member {
        let path: String
        let size: Int
        let packedSize: Int
        let method: Int
        let header: Int
    }

    private static let localHeader = 0x0403_4B50
    private static let localHeaderSize = 30
    private static let entry = 0x0201_4B50
    private static let entrySize = 46
    private static let end = 0x0605_4B50
    private static let endSize = 22
    private static let stored = 0
    private static let deflated = 8
    private static let bufferSize = 1 << 18
    private static let mostTableBytes = 64 << 20

    private let archive: RandomSource
    let files: [Member]

    private init(_ archive: RandomSource, _ files: [Member]) {
        self.archive = archive
        self.files = files
    }

    func copyTo(_ target: RandomTarget, _ member: Member, _ operation: Operation) throws {
        do {
            let head = try archive.readAt(member.header, Self.localHeaderSize)
            if head.i32le(0) != Self.localHeader { throw EOFException() }
            let start = member.header + Self.localHeaderSize + head.u16le(26) + head.u16le(28)
            let packedSize = member.method == Self.stored ? member.size : member.packedSize
            if packedSize > archive.size - start { throw EOFException() }
            let data = SourceInput(archive, position: start, end: start + packedSize)
            switch member.method {
            case Self.stored: try copy(data, member.size, target, operation)
            case Self.deflated: try use(InflaterInput(data, inflater: Inflater(raw: true), size: Self.bufferSize)) { try copy($0, member.size, target, operation) }
            default: throw EOFException()
            }
        } catch where error is EOFException || error is DataFormatException {
            throw DamagedImageException(t(mark("LibProsperoPkg", "The data behind the container is damaged or not complete.")), cause: error)
        }
    }

    private func copy(_ data: ByteInput, _ size: Int, _ target: RandomTarget, _ operation: Operation) throws {
        var buffer = bytes(Self.bufferSize)
        var done = 0
        while done < size {
            try operation.throwIfCancelled()
            let count = try data.read(&buffer, offset: 0, count: min(buffer.count, size - done))
            if count <= 0 { throw EOFException() }
            try target.write(done, buffer, offset: 0, count: count)
            done += count
        }
    }

    /// Reads the list of the archive between `start` and the end of the file. Nil when there is no archive.
    static func read(_ file: RandomSource, _ start: Int) throws -> InstallationData? {
        if start <= 0 || start > file.size - endSize { return nil }
        let archive = ImageRange(image: file, start: start, size: file.size - start)
        // A comment can follow the last record.
        let tail = try archive.readAt(max(0, archive.size - endSize - 0xFFFF), min(archive.size, endSize + 0xFFFF))
        guard let at = stride(from: tail.count - endSize, through: 0, by: -1).first(where: { tail.i32le($0) == end }) else { return nil }
        let tableSize = tail.u32le(at + 12)
        let tableStart = tail.u32le(at + 16)
        if tableSize > mostTableBytes || tableStart + tableSize > archive.size { return nil }
        let table = try archive.readAt(tableStart, tableSize)
        var files: [Member] = []
        var place = 0
        for _ in 0..<tail.u16le(at + 10) {
            if place + entrySize > table.count || table.i32le(place) != entry { return nil }
            let nameSize = table.u16le(place + 28)
            let next = place + entrySize + nameSize + table.u16le(place + 30) + table.u16le(place + 32)
            if next > table.count { return nil }
            let name = table.text(place + entrySize, nameSize).replacingOccurrences(of: "\\", with: "/")
            // Folders have an entry, too.
            if !name.hasSuffix("/") && !name.isEmpty {
                files.append(Member(
                    path: name, size: table.u32le(place + 24), packedSize: table.u32le(place + 20), method: table.u16le(place + 10), header: table.u32le(place + 42)
                ))
            }
            place = next
        }
        return InstallationData(archive, files)
    }
}
