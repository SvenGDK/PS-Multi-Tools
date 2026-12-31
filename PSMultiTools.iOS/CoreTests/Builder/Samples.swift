import Foundation
@testable import Core

/// Files with generated content. The C# program that made the expected values has the same functions.
enum Samples {
    private static let words = [
        "block", "image", "folder", "table", "key", "number", "package", "sector", "console", "entry", "place", "size", "file", "name", "value", "list",
    ]

    /// Mixes the bits of a number (SplitMix64).
    private static func mix(_ number: UInt64) -> UInt64 {
        var z = number
        z = (z ^ z >> 30) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ z >> 27) &* 0x94D0_49BB_1331_11EB
        return z ^ z >> 31
    }

    /// Bytes that cannot be packed. Every place has its own value.
    static func random(_ count: Int, _ place: Int = 0) -> [UInt8] {
        var data = bytes((count + 15) / 8 * 8)
        for i in 0..<data.count / 8 { data.putI64le(i * 8, Int(bitPattern: UInt(mix(UInt64(place / 8 + i + 1) &* 0x9E37_79B9_7F4A_7C15)))) }
        return data.part(0, count)
    }

    static func text(_ count: Int, _ seed: Int) -> [UInt8] {
        var text: [UInt8] = []
        var i = 0
        while text.count < count {
            let n = i % 400
            text += words[(n * n + n / 9 + seed) % 16].utf8
            text += (n % 97 == 96 ? " \(i * 31 + seed).\n" : n % 13 == 12 ? " \((n * 31 + seed) % 499).\n" : n % 5 == 0 ? ", " : " ").utf8
            i += 1
        }
        return text.part(0, count)
    }

    /// Runs, repeated parts, numbers, words and noise one after the other.
    static func mixed(_ count: Int, _ seed: Int) -> [UInt8] {
        var state = UInt64(seed)
        func next(_ limit: Int) -> Int {
            state &+= 0x9E37_79B9_7F4A_7C15
            return Int(mix(state) >> 33) % limit
        }
        let words = Array("the quick brown fox jumps over a lazy dog and ".utf8)
        var data = bytes(count)
        let symbols = [2, 20, 100, 256][next(4)]
        var at = 0
        while at < count {
            let length = min(count - at, 1 + next(next(2) == 0 ? 400 : 20000))
            let kind = next(6)
            let first = next(256)
            let step = 1 + next(8)
            let distance = 1 + next(at + 1)
            for i in 0..<length {
                let value: Int
                if kind == 0 {
                    value = first % symbols
                } else if kind == 1 && distance <= at {
                    value = Int(data[at + i - distance])
                } else if kind == 2 {
                    value = first + i / step * (i % step)
                } else if kind == 3 {
                    value = min(next(symbols), next(symbols)) / 2
                } else if kind == 4 {
                    value = Int(words[(i + next(20) / 19) % words.count])
                } else {
                    value = next(symbols)
                }
                data[at + i] = UInt8(truncatingIfNeeded: value)
            }
            at += length
        }
        return data
    }

    /// Records of 16 bytes with fields of different kinds.
    static func records(_ count: Int, _ seed: Int) -> [UInt8] {
        var data = bytes(count + 16)
        for i in stride(from: 0, to: count, by: 16) {
            let n = i / 16 % 211 + i / 40_000 * 50
            data.putI32le(i, Int((Float(n / 8) + Float(seed) * 0.5).bitPattern))
            data.putI32le(i + 4, n % 61 == 0 ? n : seed)
            data.putU16le(i + 8, n % 50)
            data.putU16le(i + 10, n >> 6)
            data.putI32le(i + 12, n / 3 * 8 + seed)
        }
        return data.part(0, count)
    }

    /// A sound file with the header of ATRAC9 and any content. With the size 0 it is a WAV file.
    static func sound(_ size: Int, _ seed: Int) -> [UInt8] {
        var file = bytes(100 + size)
        file.put(0, Array("RIFF".utf8))
        file.putI32le(4, file.count - 8)
        file.put(8, Array("WAVEfmt ".utf8))
        file[16] = 52
        file.putU16le(20, size == 0 ? 1 : 0xFFFE)
        file[22] = 2
        file.putI32le(24, 48000)
        file.putI32le(28, 24000)
        file[33] = 2
        file[36] = 34
        file.putU16le(38, 1024)
        file[40] = 3
        file.put(44, parseHex("D242E147BA368D4D88FC61654F8C836C")!)
        file[60] = 1
        file.put(64, parseHex("FE80C04F")!)
        file.put(72, Array("fact".utf8))
        file[76] = 12
        file.putI32le(80, 90000)
        file.put(92, Array("data".utf8))
        file.putI32le(96, size)
        file.put(100, random(size, seed * 8))
        return file
    }

    /// A generated file or empty folder.
    struct Sample {
        let kind: String
        let path: String
        let data: [UInt8]
    }

    /// The files of an application.
    struct Case {
        let name: String
        let options: [String]
        var files: [Sample] = []
    }

    /// Reads lists of files. A line has the kind, details such as the size, the seed, the number of files and the path. With several files the number of the file
    /// takes the place of "#", and the number of its folder the one of "~". For the kind "is" the content is behind the path.
    static func read(_ lines: [String]) throws -> [Case] {
        var cases: [Case] = []
        for line in lines {
            if line.hasPrefix("[") {
                let head = line.dropFirst().dropLast().split(separator: " ").map(String.init)
                cases.append(Case(name: head[0], options: Array(head.dropFirst())))
                continue
            }
            let parts = line.split(separator: " ", maxSplits: 4, omittingEmptySubsequences: false).map(String.init)
            let (kind, spec, seed, count, path) = (parts[0], parts[1], Int(parts[2])!, Int(parts[3])!, parts[4])
            if kind == "is" {
                cases[cases.count - 1].files.append(Sample(kind: kind, path: path.substringBefore("="), data: path.substringAfter("=").utf8Bytes))
                continue
            }
            for i in 0..<count {
                let name = path.replacingOccurrences(of: "#", with: "\(i)").replacingOccurrences(of: "~", with: count == 1 ? "~" : "\(i / 40)")
                cases[cases.count - 1].files.append(Sample(kind: kind, path: name, data: try make(kind, spec, seed, count, i)))
            }
        }
        return cases
    }

    private static func make(_ kind: String, _ spec: String, _ seed: Int, _ count: Int, _ i: Int) throws -> [UInt8] {
        if kind == "png" { return SamplePng.make(spec, seed + i) }
        if kind == "elf" || kind == "self" { return try SamplePrograms.make(kind + ":" + spec, seed + i) }
        let size = Int(spec.substringBefore(":"))!
        let length = size == 0 || count == 1 ? size : size + i * 37 % 500
        switch kind {
        case "text": return text(length, seed + i)
        case "records": return records(length, seed + i)
        case "mixed": return mixed(length, seed + i)
        case "zeros": return bytes(length)
        case "folder": return []
        case "nptitle":
            var data = random(160, seed * 8)
            data.put(0, Array("NPTD".utf8))
            data.putI32be(4, size)
            data.put(8, bytes(0x18))
            data.put(0x10, Array("PPSA00001_00".utf8))
            return data
        case "npbind":
            var data = bytes(532)
            data.putI32be(0, 0xD294_A018)
            data.putI32be(4, 1)
            data.putI32be(0x0C, 532)
            data.putI32be(0x80, size == 0 ? 0x0010_000C : 0x0020_0008)
            data.put(0x84, Array("NPWR00001_00".utf8))
            data.put(0x200, random(20, seed * 8))
            return data
        case "ucp":
            var data = random(length, seed * 8)
            data.putI32be(0, 0xB228_C60A)
            if spec.hasSuffix(":right") {
                data.put(0x1C, bytes(20))
                data.put(0x1C, sha1(data))
            }
            return data
        default: return random(length, seed / 8 * 8 + i * 1024)
        }
    }
}
