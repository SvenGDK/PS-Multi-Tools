import Foundation

/// SHA3-256, the checksum of PS5 packages. Not for several threads at the same time.
final class Sha3: Digest {
    static let size = 32
    private static let rate = 136
    private static let rounds: [UInt64] = [
        0x0000_0000_0000_0001, 0x0000_0000_0000_8082, 0x8000_0000_0000_808A, 0x8000_0000_8000_8000, 0x0000_0000_0000_808B, 0x0000_0000_8000_0001,
        0x8000_0000_8000_8081, 0x8000_0000_0000_8009, 0x0000_0000_0000_008A, 0x0000_0000_0000_0088, 0x0000_0000_8000_8009, 0x0000_0000_8000_000A,
        0x0000_0000_8000_808B, 0x8000_0000_0000_008B, 0x8000_0000_0000_8089, 0x8000_0000_0000_8003, 0x8000_0000_0000_8002, 0x8000_0000_0000_0080,
        0x0000_0000_0000_800A, 0x8000_0000_8000_000A, 0x8000_0000_8000_8081, 0x8000_0000_0000_8080, 0x0000_0000_8000_0001, 0x8000_0000_8000_8008,
    ]

    private var state = [UInt64](repeating: 0, count: 25)
    private var block = bytes(rate)
    private var filled = 0

    static func hash(_ parts: [UInt8]...) -> [UInt8] {
        let sha = Sha3()
        parts.forEach { sha.update($0) }
        return sha.digest()
    }

    /// The checksum of a part of a list.
    static func hash(_ data: [UInt8], offset: Int, count: Int) -> [UInt8] {
        let sha = Sha3()
        sha.update(data, offset: offset, count: count)
        return sha.digest()
    }

    static func hash(_ data: UnsafeRawBufferPointer) -> [UInt8] {
        let sha = Sha3()
        sha.update(data)
        return sha.digest()
    }

    func update(_ data: UnsafeRawBufferPointer) {
        guard let start = data.baseAddress else { return }
        var at = 0
        if filled > 0 {
            let missing = min(Self.rate - filled, data.count)
            block.withUnsafeMutableBytes { ($0.baseAddress! + filled).copyMemory(from: start, byteCount: missing) }
            filled += missing
            at = missing
            if filled < Self.rate { return }
            block.withUnsafeBytes { absorb($0.baseAddress!) }
            filled = 0
        }
        while data.count - at >= Self.rate {
            absorb(start + at)
            at += Self.rate
        }
        if at < data.count {
            filled = data.count - at
            block.withUnsafeMutableBytes { $0.baseAddress!.copyMemory(from: start + at, byteCount: filled) }
        }
    }

    /// The result. The object starts again after that.
    func digest() -> [UInt8] {
        for i in filled..<Self.rate { block[i] = 0 }
        block[filled] = 6
        block[Self.rate - 1] |= 0x80
        block.withUnsafeBytes { absorb($0.baseAddress!) }
        var result = bytes(Self.size)
        for i in 0..<4 { result.putI64le(i * 8, Int(truncatingIfNeeded: state[i])) }
        state = [UInt64](repeating: 0, count: 25)
        filled = 0
        return result
    }

    private func absorb(_ data: UnsafeRawPointer) {
        state.withUnsafeMutableBufferPointer { s in
            for i in 0..<17 { s[i] ^= UInt64(littleEndian: data.loadUnaligned(fromByteOffset: i * 8, as: UInt64.self)) }
            Self.mix(s)
        }
    }

    @inline(__always) private static func turn(_ value: UInt64, _ by: UInt64) -> UInt64 { value << by | value >> (64 - by) }

    private static func mix(_ s: UnsafeMutableBufferPointer<UInt64>) {
        var a00 = s[0], a01 = s[1], a02 = s[2], a03 = s[3], a04 = s[4], a05 = s[5], a06 = s[6], a07 = s[7], a08 = s[8], a09 = s[9], a10 = s[10], a11 = s[11], a12 = s[12]
        var a13 = s[13], a14 = s[14], a15 = s[15], a16 = s[16], a17 = s[17], a18 = s[18], a19 = s[19], a20 = s[20], a21 = s[21], a22 = s[22], a23 = s[23], a24 = s[24]
        for round in rounds {
            let c0 = a00 ^ a05 ^ a10 ^ a15 ^ a20
            let c1 = a01 ^ a06 ^ a11 ^ a16 ^ a21
            let c2 = a02 ^ a07 ^ a12 ^ a17 ^ a22
            let c3 = a03 ^ a08 ^ a13 ^ a18 ^ a23
            let c4 = a04 ^ a09 ^ a14 ^ a19 ^ a24
            let d0 = c4 ^ turn(c1, 1), d1 = c0 ^ turn(c2, 1), d2 = c1 ^ turn(c3, 1), d3 = c2 ^ turn(c4, 1), d4 = c3 ^ turn(c0, 1)
            let b00 = a00 ^ d0, b10 = turn(a01 ^ d1, 1), b20 = turn(a02 ^ d2, 62), b05 = turn(a03 ^ d3, 28), b15 = turn(a04 ^ d4, 27)
            let b16 = turn(a05 ^ d0, 36), b01 = turn(a06 ^ d1, 44), b11 = turn(a07 ^ d2, 6), b21 = turn(a08 ^ d3, 55), b06 = turn(a09 ^ d4, 20)
            let b07 = turn(a10 ^ d0, 3), b17 = turn(a11 ^ d1, 10), b02 = turn(a12 ^ d2, 43), b12 = turn(a13 ^ d3, 25), b22 = turn(a14 ^ d4, 39)
            let b23 = turn(a15 ^ d0, 41), b08 = turn(a16 ^ d1, 45), b18 = turn(a17 ^ d2, 15), b03 = turn(a18 ^ d3, 21), b13 = turn(a19 ^ d4, 8)
            let b14 = turn(a20 ^ d0, 18), b24 = turn(a21 ^ d1, 2), b09 = turn(a22 ^ d2, 61), b19 = turn(a23 ^ d3, 56), b04 = turn(a24 ^ d4, 14)
            a00 = b00 ^ (~b01 & b02) ^ round
            a01 = b01 ^ (~b02 & b03); a02 = b02 ^ (~b03 & b04); a03 = b03 ^ (~b04 & b00); a04 = b04 ^ (~b00 & b01)
            a05 = b05 ^ (~b06 & b07); a06 = b06 ^ (~b07 & b08); a07 = b07 ^ (~b08 & b09); a08 = b08 ^ (~b09 & b05); a09 = b09 ^ (~b05 & b06)
            a10 = b10 ^ (~b11 & b12); a11 = b11 ^ (~b12 & b13); a12 = b12 ^ (~b13 & b14); a13 = b13 ^ (~b14 & b10); a14 = b14 ^ (~b10 & b11)
            a15 = b15 ^ (~b16 & b17); a16 = b16 ^ (~b17 & b18); a17 = b17 ^ (~b18 & b19); a18 = b18 ^ (~b19 & b15); a19 = b19 ^ (~b15 & b16)
            a20 = b20 ^ (~b21 & b22); a21 = b21 ^ (~b22 & b23); a22 = b22 ^ (~b23 & b24); a23 = b23 ^ (~b24 & b20); a24 = b24 ^ (~b20 & b21)
        }
        s[0] = a00; s[1] = a01; s[2] = a02; s[3] = a03; s[4] = a04; s[5] = a05; s[6] = a06; s[7] = a07; s[8] = a08; s[9] = a09; s[10] = a10; s[11] = a11; s[12] = a12
        s[13] = a13; s[14] = a14; s[15] = a15; s[16] = a16; s[17] = a17; s[18] = a18; s[19] = a19; s[20] = a20; s[21] = a21; s[22] = a22; s[23] = a23; s[24] = a24
    }
}
