import Foundation
import zlib

/// CRC-32 of data that comes in pieces.
final class Crc32 {
    private(set) var value = 0

    func update(_ data: UnsafeRawBufferPointer) {
        // Without data the library would begin a new checksum.
        if data.isEmpty { return }
        value = Int(crc32_z(uLong(value), data.bindMemory(to: UInt8.self).baseAddress, data.count))
    }

    func update(_ data: [UInt8], offset: Int = 0, count: Int? = nil) {
        let count = count ?? data.count - offset
        if count > 0 { data.withUnsafeBytes { update(UnsafeRawBufferPointer(rebasing: $0[offset..<offset + count])) } }
    }
}

func crc32(_ data: [UInt8], offset: Int = 0, count: Int? = nil) -> Int {
    let crc = Crc32()
    crc.update(data, offset: offset, count: count)
    return crc.value
}

/// CRC-32, MD5, SHA-1 and SHA-256 of a file.
struct FileChecksums {
    let crc32: Int
    let md5: String
    let sha1: String
    let sha256: String

    var crc32Text: String { hex(crc32, digits: 8) }

    /// Calculates all four values in one pass.
    static func of(_ source: RandomSource, _ operation: Operation) throws -> FileChecksums {
        let crc = Crc32()
        let digests = [Digests.md5(), Digests.sha1(), Digests.sha256()]
        var buffer = bytes(4 << 20)
        var done = 0
        while done < source.size {
            let read = try source.read(done, &buffer)
            if read <= 0 { break }
            buffer.withUnsafeBytes { all in
                let part = UnsafeRawBufferPointer(rebasing: all[0..<read])
                // The four values do not depend on each other.
                DispatchQueue.concurrentPerform(iterations: 4) { i in if i == 3 { crc.update(part) } else { digests[i].update(part) } }
            }
            done += read
            try operation.report(done, source.size)
        }
        let texts = digests.map { $0.digest().toHex() }
        return FileChecksums(crc32: crc.value, md5: texts[0], sha1: texts[1], sha256: texts[2])
    }
}
