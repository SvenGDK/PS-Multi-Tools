import Foundation
import zlib

/// Writes PNG files with 24 bits per pixel, or 32 when the picture has transparent parts.
enum PngWriter {
    private static let signature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]

    /// Large pictures are packed in parts of about this size, so several threads can work on them.
    private static let partSize = 1 << 20

    static func write(_ picture: Picture) -> [UInt8] {
        let hasAlpha = !picture.isOpaque
        var header = bytes(13)
        header.putI32be(0, picture.width)
        header.putI32be(4, picture.height)
        header[8] = 8
        header[9] = hasAlpha ? 6 : 2
        let parts = compress(picture, hasAlpha ? 4 : 3)
        var file = signature
        file.reserveCapacity(parts.reduce(128) { $0 + $1.count })
        file += chunk("IHDR", header)
        for part in parts { file += part }
        file += chunk("IEND", [])
        return file
    }

    /// One block of the file: its size, its name, the data and a checksum of name and data.
    private static func chunk(_ name: String, _ data: [UInt8]) -> [UInt8] {
        var chunk = bytes(8)
        chunk.putI32be(0, data.count)
        chunk.put(4, name.latin1)
        chunk += data
        chunk += bytes(4)
        chunk.putI32be(data.count + 8, crc32(chunk, offset: 4, count: data.count + 4))
        return chunk
    }

    /// The packed rows as finished chunks. Together their content is one stream of zlib.
    private static func compress(_ picture: Picture, _ pixelSize: Int) -> [[UInt8]] {
        let rowSize = picture.width * pixelSize + 1
        let rows = max(1, partSize / rowSize)
        let count = (picture.height + rows - 1) / rows
        var parts = [(data: [UInt8], sum: uLong)](repeating: ([], 0), count: count)
        parts.withUnsafeMutableBufferPointer { parts in
            let parts = parts
            inParallel(count, pixels: picture.argb.count) { i in
                let first = i * rows
                parts[i] = pack(picture, first..<min(first + rows, picture.height), pixelSize, isLast: i == count - 1)
            }
        }
        var sum = parts[0].sum
        for i in 1..<count { sum = adler32_combine(sum, parts[i].sum, rowSize * min(rows, picture.height - i * rows)) }
        // The head of the stream tells that it has a window of 32 KB and that it was packed fast.
        parts[0].data = [0x78, 0x5E] + parts[0].data
        var end = bytes(4)
        end.putI32be(0, Int(sum))
        parts[count - 1].data += end
        return parts.map { chunk("IDAT", $0.data) }
    }

    /// Packs some rows on their own.
    private static func pack(_ picture: Picture, _ rows: Range<Int>, _ pixelSize: Int, isLast: Bool) -> (data: [UInt8], sum: uLong) {
        let line = picture.width * pixelSize
        var filtered = bytes(rows.count * (line + 1))
        filter(picture, rows, pixelSize, &filtered)
        let sum = filtered.withUnsafeBufferPointer { adler32_z(1, $0.baseAddress, $0.count) }

        var stream = z_stream()
        deflateInit2_(&stream, 4, Z_DEFLATED, -MAX_WBITS, 8, Z_DEFAULT_STRATEGY, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        defer { deflateEnd(&stream) }
        // The end of a part that is not the last one needs a few bytes more than the bound for complete data.
        let size = Int(deflateBound(&stream, uLong(filtered.count))) + 64
        let data = [UInt8](unsafeUninitializedCapacity: size) { output, count in
            filtered.withUnsafeMutableBufferPointer { input in
                stream.next_in = input.baseAddress
                stream.avail_in = uInt(input.count)
                stream.next_out = output.baseAddress
                stream.avail_out = uInt(size)
                deflate(&stream, isLast ? Z_FINISH : Z_SYNC_FLUSH)
                count = size - Int(stream.avail_out)
            }
        }
        return (data, sum)
    }

    /// Stores each row as the difference to its neighbors, in the way that gives the smallest numbers. They can be compressed best.
    private static func filter(_ picture: Picture, _ rows: Range<Int>, _ pixelSize: Int, _ result: inout [UInt8]) {
        let line = picture.width * pixelSize
        // Zeros in front of a row stand for the missing pixel on its left side.
        var memory = bytes(2 * (line + pixelSize))
        memory.withUnsafeMutableBufferPointer { memory in
            var row = memory.baseAddress!
            var before = row + line + pixelSize
            picture.argb.withUnsafeBufferPointer { pixels in
                result.withUnsafeMutableBufferPointer { result in
                    if rows.lowerBound > 0 { readRow(pixels.baseAddress! + (rows.lowerBound - 1) * picture.width, picture.width, pixelSize, before + pixelSize) }
                    var target = result.baseAddress!
                    for y in rows {
                        readRow(pixels.baseAddress! + y * picture.width, picture.width, pixelSize, row + pixelSize)
                        let kind = bestKind(row, before, pixelSize, line)
                        target[0] = kind.rawValue
                        store(kind, row, before, pixelSize, line, target + 1)
                        target += line + 1
                        swap(&row, &before)
                    }
                }
            }
        }
    }

    private static func readRow(_ pixels: UnsafePointer<UInt32>, _ width: Int, _ pixelSize: Int, _ row: UnsafeMutablePointer<UInt8>) {
        if pixelSize == 4 {
            for x in 0..<width {
                let pixel = pixels[x]
                row[x * 4] = UInt8(truncatingIfNeeded: pixel >> 16)
                row[x * 4 + 1] = UInt8(truncatingIfNeeded: pixel >> 8)
                row[x * 4 + 2] = UInt8(truncatingIfNeeded: pixel)
                row[x * 4 + 3] = UInt8(truncatingIfNeeded: pixel >> 24)
            }
        } else {
            for x in 0..<width {
                let pixel = pixels[x]
                row[x * 3] = UInt8(truncatingIfNeeded: pixel >> 16)
                row[x * 3 + 1] = UInt8(truncatingIfNeeded: pixel >> 8)
                row[x * 3 + 2] = UInt8(truncatingIfNeeded: pixel)
            }
        }
    }

    /// How a row is stored. The number in front of each row names it.
    private enum Kind: UInt8 {
        case plain = 0
        case left = 1
        case above = 2
        case nearest = 4
    }

    /// The kind with the smallest differences. They count as numbers with a sign.
    private static func bestKind(_ row: UnsafePointer<UInt8>, _ before: UnsafePointer<UInt8>, _ pixelSize: Int, _ count: Int) -> Kind {
        var plain: UInt32 = 0
        var left: UInt32 = 0
        var above: UInt32 = 0
        var nearest: UInt32 = 0
        for i in 0..<count {
            let value = row[i + pixelSize]
            let a = row[i]
            let b = before[i + pixelSize]
            plain &+= sizeOf(value)
            left &+= sizeOf(value &- a)
            above &+= sizeOf(value &- b)
            nearest &+= sizeOf(value &- nearestOf(a, b, before[i]))
        }
        let least = min(plain, left, above, nearest)
        return least == plain ? .plain : least == above ? .above : least == left ? .left : .nearest
    }

    @inline(__always)
    private static func sizeOf(_ difference: UInt8) -> UInt32 { UInt32(Int8(bitPattern: difference).magnitude) }

    private static func store(
        _ kind: Kind, _ row: UnsafePointer<UInt8>, _ before: UnsafePointer<UInt8>, _ pixelSize: Int, _ count: Int, _ target: UnsafeMutablePointer<UInt8>
    ) {
        let values = row + pixelSize
        let above = before + pixelSize
        switch kind {
        case .plain: target.update(from: values, count: count)
        case .left: for i in 0..<count { target[i] = values[i] &- row[i] }
        case .above: for i in 0..<count { target[i] = values[i] &- above[i] }
        case .nearest: for i in 0..<count { target[i] = values[i] &- nearestOf(row[i], above[i], before[i]) }
        }
    }

    /// The neighbor that is nearest to left + above - corner.
    @inline(__always)
    private static func nearestOf(_ left: UInt8, _ above: UInt8, _ corner: UInt8) -> UInt8 {
        let a = Int16(left)
        let b = Int16(above)
        let c = Int16(corner)
        let toLeft = abs(b &- c)
        let toAbove = abs(a &- c)
        let toCorner = abs(a &+ b &- 2 &* c)
        return toLeft <= toAbove && toLeft <= toCorner ? left : toAbove <= toCorner ? above : corner
    }
}
