import Foundation
@testable import Core

/// PNG files with generated pictures. The packed data is only stored, so every program writes the same bytes. The C# program that made the expected values has the
/// same function.
enum SamplePng {
    private static let left = [0, 4, 0, 2, 0, 1, 0]
    private static let top = [0, 0, 4, 0, 2, 0, 1]
    private static let stepX = [8, 8, 4, 4, 2, 2, 1]
    private static let stepY = [8, 8, 8, 4, 4, 2, 2]

    /// - Parameter spec: Width, height, kind of the picture, color type, bits, 1 for interlaced, and what is wrong or special.
    static func make(_ spec: String, _ seed: Int) -> [UInt8] {
        let parts = spec.components(separatedBy: ":")
        let width = Int(parts[0])!
        let height = Int(parts[1])!
        let type = Int(parts[3])!
        let depth = Int(parts[4])!
        let interlace = Int(parts[5])!
        let special = parts.count > 6 ? parts[6] : ""
        let rgba = SamplePictures.bytesOf(SamplePictures.make(parts[2], width, height, seed))

        var raw: [UInt8] = []
        func addPass(_ left: Int, _ top: Int, _ stepX: Int, _ stepY: Int) {
            let channels = type == 2 ? 3 : type == 4 ? 2 : type == 6 ? 4 : 1
            let bits = depth * channels
            let size = max(1, bits / 8)
            let columns = (width - left + stepX - 1) / stepX
            let count = (height - top + stepY - 1) / stepY
            if columns <= 0 || count <= 0 { return }
            var above = bytes((columns * bits + 7) / 8)
            for y in 0..<count {
                var row = bytes(above.count)
                for x in 0..<columns {
                    let at = ((top + y * stepY) * width + left + x * stepX) * 4
                    let color = (0..<4).map { Int(rgba[at + $0]) }
                    let samples = type == 2 ? Array(color.prefix(3)) : type == 4 ? [color[0], color[3]] : type == 6 ? color : [color[0]]
                    for (c, value) in samples.enumerated() {
                        switch depth {
                        case 8: row[x * channels + c] = UInt8(value)
                        case 16:
                            row[(x * channels + c) * 2] = UInt8(value)
                            row[(x * channels + c) * 2 + 1] = UInt8(truncatingIfNeeded: value * 7)
                        default: row[x * depth / 8] |= UInt8(truncatingIfNeeded: (value >> (8 - depth)) << (8 - depth - x * depth & 7))
                        }
                    }
                }
                let filter = special == "filter" && y == count / 2 ? 7 : (y + seed) % 5
                raw.append(UInt8(filter))
                for i in 0..<row.count {
                    let before = i >= size ? Int(row[i - size]) : 0
                    let up = Int(above[i])
                    let corner = i >= size ? Int(above[i - size]) : 0
                    let p = before + up - corner
                    let guess: Int
                    switch filter {
                    case 1: guess = before
                    case 2: guess = up
                    case 3: guess = (before + up) / 2
                    case 4: guess = abs(p - before) <= abs(p - up) && abs(p - before) <= abs(p - corner) ? before : abs(p - up) <= abs(p - corner) ? up : corner
                    default: guess = 0
                    }
                    raw.append(row[i] &- UInt8(truncatingIfNeeded: guess))
                }
                above = row
            }
        }
        if interlace == 0 { addPass(0, 0, 1, 1) } else { for i in 0..<7 { addPass(left[i], top[i], stepX[i], stepY[i]) } }
        if special == "rows" { raw = raw.part(0, raw.count * 2 / 3) }
        if special == "more" { raw += bytes(100) }

        var file: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        var header = bytes(13)
        header.putI32be(0, width)
        header.putI32be(4, height)
        header[8] = UInt8(depth)
        header[9] = UInt8(type)
        header[12] = UInt8(interlace)
        addChunk(&file, "IHDR", header)
        let colors = 1 << min(depth, 8)
        if type == 3 {
            let count = special == "palette" ? colors / 2 : colors
            addChunk(&file, "PLTE", (0..<(count * 3)).map { UInt8(truncatingIfNeeded: $0 / 3 * [37, 91, 153][$0 % 3]) })
            addChunk(&file, "tRNS", (0..<(colors / 2)).map { UInt8(truncatingIfNeeded: $0 * 50) })
        }
        if special == "clear" { addChunk(&file, "tRNS", type == 0 ? [0, depth == 16 ? 0 : 1] : [0, 16, 0, 16, 0, 16]) }
        var packed = pack(raw)
        switch special {
        case "sum": packed[packed.count - 1] ^= 1
        case "end": packed.removeLast(4)
        case "half": packed = packed.part(0, packed.count / 2)
        case "zlib": packed[0] = 0x79
        case "block": packed[2] = 7
        default: break
        }
        addChunk(&file, "IDAT", packed.part(0, packed.count / 3))
        addChunk(&file, "IDAT", packed.part(packed.count / 3, packed.count - packed.count / 3))
        addChunk(&file, "IEND", [])
        return special == "cut" ? file.part(0, file.count * 3 / 4) : file
    }

    private static func addChunk(_ file: inout [UInt8], _ name: String, _ data: [UInt8]) {
        let content = Array(name.utf8) + data
        var number = bytes(4)
        number.putI32be(0, data.count)
        file += number + content
        number.putI32be(0, crc32(content))
        file += number
    }

    /// Data in the form of zlib that is only stored.
    private static func pack(_ raw: [UInt8]) -> [UInt8] {
        var data: [UInt8] = [0x78, 0x01]
        var from = 0
        repeat {
            let count = min(raw.count - from, 60_000)
            var head = bytes(5)
            head[0] = from + count == raw.count ? 1 : 0
            head.putU16le(1, count)
            head.putU16le(3, ~count)
            data += head + raw.part(from, count)
            from += count
        } while from < raw.count
        var low = 1
        var high = 0
        for byte in raw {
            low = (low + Int(byte)) % 65521
            high = (high + low) % 65521
        }
        var end = bytes(4)
        end.putI32be(0, high << 16 | low)
        return data + end
    }
}
