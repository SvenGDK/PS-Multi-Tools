import Foundation

/// Changes the bytes of a package. The same step encrypts and decrypts. Can be used from several threads.
protocol NpCipher: AnyObject {
    /// Changes bytes in place. `position` is their place in the data area of the package.
    func process(_ position: Int, _ data: UnsafeMutableRawPointer, _ count: Int)
}

extension NpCipher {
    func process(_ position: Int, _ data: inout [UInt8], _ offset: Int, _ count: Int) {
        precondition(offset >= 0 && count >= 0 && offset + count <= data.count)
        if count > 0 { data.withUnsafeMutableBytes { process(position, $0.baseAddress! + offset, count) } }
    }
}

/// Splits large pieces over the cores.
private func inParts(_ position: Int, _ data: UnsafeMutableRawPointer, _ count: Int, _ size: Int, _ work: (Int, UnsafeMutableRawPointer, Int) -> Void) {
    if count <= size { return work(position, data, count) }
    DispatchQueue.concurrentPerform(iterations: (count + size - 1) / size) { i in
        let start = i * size
        work(position + start, data + start, min(size, count - start))
    }
}

/// AES-128 in counter mode, which finished packages use. The counter is a value of the header and grows by one for every 16 bytes.
final class NpAesCipher: NpCipher {
    /// Bytes that one core works on at a time.
    private static let part = 1 << 18
    private let stream: AesCtr

    init(key: [UInt8], counter: [UInt8]) { stream = AesCtr(key: key, counter: counter) }

    func process(_ position: Int, _ data: UnsafeMutableRawPointer, _ count: Int) {
        inParts(position, data, count, Self.part) { stream.process($0, $1, $2) }
    }
}

/// Debug packages, which includes homebrew made with the free tools, use no secret key: every 16 bytes are combined with a SHA-1 of the digest in the header
/// (each half twice) and the number of the block.
///
/// Only the last eight of the 64 hashed bytes change from block to block. A general SHA-1 would repeat most of its work, so this one calculates the parts that
/// stay the same only once, and it works on eight blocks at the same time.
final class NpDebugCipher: NpCipher {
    /// One number of each of the eight blocks.
    private typealias Lanes = SIMD8<UInt32>

    private static let part = 1 << 16
    private static let lanes = 8
    /// Bytes that belong to one run of the calculation.
    private static let runSize = lanes * 16
    private static let fixedWords = 14

    private static let start: [UInt32] = [0x6745_2301, 0xEFCD_AB89, 0x98BA_DCFE, 0x1032_5476, 0xC3D2_E1F0]
    private static let constants: [UInt32] = [0x5A82_7999, 0x6ED9_EBA1, 0x8F1B_BCDC, 0xCA62_C1D6]

    /// The words of the second hash block together with the constants of the rounds. It only has the end mark and the length, so its words are always the same.
    private static let end: [UInt32] = {
        var words = [UInt32](repeating: 0, count: 80)
        words[0] = 0x8000_0000
        words[15] = 64 * 8
        for i in 16..<80 { words[i] = turn(words[i - 3] ^ words[i - 8] ^ words[i - 14] ^ words[i - 16], 1) }
        for i in 0..<80 { words[i] &+= constants[i / 20] }
        return words
    }()

    /// The 14 words of the first hash block that never change. The number of the block of data follows them.
    private let message: [UInt32]
    /// State of the hash behind these words.
    private let state: [UInt32]

    init(digest: [UInt8]) {
        var words = [UInt32](repeating: 0, count: 16)
        for half in 0...1 { for copy in 0...1 { for word in 0...1 { words[half * 4 + copy * 2 + word] = UInt32(digest.u32be(half * 8 + word * 4)) } } }
        message = Array(words[0..<Self.fixedWords])
        var (a, b, c, d, e) = (Self.start[0], Self.start[1], Self.start[2], Self.start[3], Self.start[4])
        for i in 0..<Self.fixedWords {
            let next = Self.turn(a, 5) &+ ((b & c) | (~b & d)) &+ e &+ Self.constants[0] &+ words[i]
            (a, b, c, d, e) = (next, a, Self.turn(b, 30), c, d)
        }
        state = [a, b, c, d, e]
    }

    func process(_ position: Int, _ data: UnsafeMutableRawPointer, _ count: Int) {
        inParts(position, data, count, Self.part) { processPart($0, $1, $2) }
    }

    private func processPart(_ position: Int, _ data: UnsafeMutableRawPointer, _ count: Int) {
        // Complete runs change 16 bytes at a time, everything else goes byte by byte.
        withUnsafeTemporaryAllocation(byteCount: Self.runSize, alignment: 16) { stream in
            withUnsafeTemporaryAllocation(of: Lanes.self, capacity: 80) { words in
                let words = words.baseAddress!
                let stream = stream.baseAddress!
                for i in 0..<Self.fixedWords { words[i] = Lanes(repeating: message[i]) }
                var block = position >> 4
                var skip = position & 15
                var at = 0
                while at < count {
                    calculate(block, words, stream)
                    block += Self.lanes
                    let part = min(Self.runSize - skip, count - at)
                    if part == Self.runSize {
                        for i in stride(from: 0, to: part, by: 16) {
                            let mixed = (data + at + i).loadUnaligned(as: SIMD2<UInt64>.self) ^ stream.load(fromByteOffset: i, as: SIMD2<UInt64>.self)
                            (data + at + i).storeBytes(of: mixed, as: SIMD2<UInt64>.self)
                        }
                    } else {
                        for i in 0..<part {
                            let mixed = data.load(fromByteOffset: at + i, as: UInt8.self) ^ stream.load(fromByteOffset: skip + i, as: UInt8.self)
                            data.storeBytes(of: mixed, toByteOffset: at + i, as: UInt8.self)
                        }
                    }
                    at += part
                    skip = 0
                }
            }
        }
    }

    @inline(__always) private static func turn(_ value: UInt32, _ by: UInt32) -> UInt32 { value << by | value >> (32 - by) }

    @inline(__always) private static func turn5(_ value: Lanes) -> Lanes { value &<< 5 | value &>> 27 }

    @inline(__always) private static func turn30(_ value: Lanes) -> Lanes { value &<< 30 | value &>> 2 }

    /// Writes the first 16 bytes of the SHA-1 for eight blocks of data in a row. `w` has the fixed words at its start and room for all 80.
    @inline(__always) private func calculate(_ block: Int, _ w: UnsafeMutablePointer<Lanes>, _ result: UnsafeMutableRawPointer) {
        var high = Lanes()
        var low = Lanes()
        for lane in 0..<Self.lanes {
            let number = UInt64(truncatingIfNeeded: block + lane)
            high[lane] = UInt32(truncatingIfNeeded: number >> 32)
            low[lane] = UInt32(truncatingIfNeeded: number)
        }
        w[14] = high
        w[15] = low
        for i in 16..<80 {
            let mixed = w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16]
            w[i] = mixed &<< 1 | mixed &>> 31
        }

        var a = Lanes(repeating: state[0]), b = Lanes(repeating: state[1]), c = Lanes(repeating: state[2]), d = Lanes(repeating: state[3]), e = Lanes(repeating: state[4])
        @inline(__always) func round(_ mix: Lanes, _ word: Lanes) {
            let next = Self.turn5(a) &+ mix &+ e &+ word
            e = d
            d = c
            c = Self.turn30(b)
            b = a
            a = next
        }
        let k0 = Lanes(repeating: Self.constants[0]), k1 = Lanes(repeating: Self.constants[1])
        let k2 = Lanes(repeating: Self.constants[2]), k3 = Lanes(repeating: Self.constants[3])
        for i in Self.fixedWords..<20 { round((b & c) | (~b & d), k0 &+ w[i]) }
        for i in 20..<40 { round(b ^ c ^ d, k1 &+ w[i]) }
        for i in 40..<60 { round((b & c) | (b & d) | (c & d), k2 &+ w[i]) }
        for i in 60..<80 { round(b ^ c ^ d, k3 &+ w[i]) }

        let h0 = a &+ Lanes(repeating: Self.start[0]), h1 = b &+ Lanes(repeating: Self.start[1]), h2 = c &+ Lanes(repeating: Self.start[2])
        let h3 = d &+ Lanes(repeating: Self.start[3]), h4 = e &+ Lanes(repeating: Self.start[4])
        a = h0
        b = h1
        c = h2
        d = h3
        e = h4
        Self.end.withUnsafeBufferPointer { end in
            for i in 0..<20 { round((b & c) | (~b & d), Lanes(repeating: end[i])) }
            for i in 20..<40 { round(b ^ c ^ d, Lanes(repeating: end[i])) }
            for i in 40..<60 { round((b & c) | (b & d) | (c & d), Lanes(repeating: end[i])) }
            for i in 60..<80 { round(b ^ c ^ d, Lanes(repeating: end[i])) }
        }
        let hash = (h0 &+ a, h1 &+ b, h2 &+ c, h3 &+ d)
        for lane in 0..<Self.lanes {
            let four = SIMD4<UInt32>(hash.0[lane].bigEndian, hash.1[lane].bigEndian, hash.2[lane].bigEndian, hash.3[lane].bigEndian)
            result.storeBytes(of: four, toByteOffset: lane * 16, as: SIMD4<UInt32>.self)
        }
    }
}
