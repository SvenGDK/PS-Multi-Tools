import Foundation

/// Headers of TAR archives, as they are in firmware files of the PS3.
enum TarHeader {
    static let blockSize = 512

    /// The place of the checksum itself.
    private static let checksumPlace = 0x94..<0x9C

    /// Sum of all bytes, with spaces in the place of the checksum.
    static func checksum(_ header: [UInt8]) -> Int {
        (0..<blockSize).reduce(8 * 32) { checksumPlace.contains($1) ? $0 : $0 + header.u8($1) }
    }

    /// A number written with the digits 0 to 7. Nil when the place holds something else.
    static func octal(_ header: [UInt8], _ offset: Int, _ count: Int) -> Int? {
        var value: Int?
        for sign in header[offset..<offset + count] {
            switch sign {
            case 48...55: value = (value ?? 0) * 8 + Int(sign) - 48
            case 0, 32: if value != nil { return value }
            default: return nil
            }
        }
        return value
    }

    /// A wrong checksum alone does not matter, but without the word "ustar" as well this is no entry of an archive.
    static func isValid(_ header: [UInt8]) -> Bool { octal(header, checksumPlace.lowerBound, checksumPlace.count) == checksum(header) || header.hasAt(0x101, "ustar") }

    /// The size of an entry together with the bytes that fill up its last block.
    static func padded(_ size: Int) -> Int { (size + blockSize - 1) / blockSize * blockSize }
}

/// Extracts plain TAR archives.
enum TarArchive {
    private static let longName = Int(UInt8(ascii: "L"))
    private static let folder = Int(UInt8(ascii: "5"))
    private static let files = [0, Int(UInt8(ascii: "0")), Int(UInt8(ascii: "7"))]
    private static let maxName = 4096

    /// The year 1981 in seconds. Older times only stand for missing ones.
    private static let firstTime = 347_155_200

    /// Extracts all files and returns their number. Entries that point outside of the target folder are refused.
    /// - Parameter name: Name of the archive for messages.
    static func extract(_ archive: RandomSource, _ name: String, _ folder: StorageFolder, _ operation: Operation) throws -> Int {
        try operation.begin(t("Opening {0}", name))
        let writer = FolderWriter(folder)
        let end = archive.size
        var count = 0
        var position = 0
        var nextName: String?
        while position + TarHeader.blockSize <= end {
            try operation.throwIfCancelled()
            let header = try archive.readAt(position, TarHeader.blockSize)
            if header[0] == 0 { break }
            // Large sizes are stored as number with the highest bit set.
            let size = header[0x7C] & 0x80 != 0 ? header.i64be(0x80) : TarHeader.octal(header, 0x7C, 12) ?? -1
            if !TarHeader.isValid(header) { throw position == 0 ? UserException(t("{0} is not a readable archive.", name)) : damaged(name) }
            let start = position + TarHeader.blockSize
            if size < 0 || size > end - start { throw damaged(name) }
            let type = header.u8(0x9C)
            if type == longName {
                if size > maxName { throw damaged(name) }
                nextName = try archive.readAt(start, size).zeroTerminated(0, size)
            } else {
                let path = nextName ?? pathOf(header)
                nextName = nil
                if type == Self.folder || (files.contains(type) && path.hasSuffix("/")) {
                    try writer.folder(path)
                } else if files.contains(type) && !path.isEmpty {
                    try operation.report(start, end, text: t("Extracting {0}", path.substringAfterLast("/")))
                    let file = try writer.write(path) { try archive.copyTo($0, operation, position: start, count: size, doneBefore: start, total: end) }
                    if let time = TarHeader.octal(header, 0x88, 12), time >= firstTime { file.setModified(time * 1000) }
                    count += 1
                }
            }
            position = start + TarHeader.padded(size)
        }
        try operation.report(1, 1)
        return count
    }

    private static func pathOf(_ header: [UInt8]) -> String {
        let name = header.zeroTerminated(0, 100)
        // Only the POSIX form has the start of long paths in a place of its own.
        let prefix = header.hasAt(0x101, "ustar\u{0}") ? header.zeroTerminated(0x159, 155) : ""
        return prefix.isEmpty ? name : "\(prefix)/\(name)"
    }

    private static func damaged(_ name: String) -> FormatException { FormatException(t("{0} is damaged or uses an unknown compression method.", name)) }
}
