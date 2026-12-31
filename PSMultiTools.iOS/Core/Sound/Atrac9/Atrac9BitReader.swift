// Part of LibAtrac9 by Alex Barney (MIT License, see Atrac9Decoder.swift), https://github.com/Thealexbarney/LibAtrac9
import Foundation

/// Reads numbers of any width up to 25 bits, highest bit first. Behind the end of the data there are only zeros.
struct Atrac9BitReader {
    /// Zeros that the caller puts behind the data, so every number can be read with the same four bytes.
    static let slack = 3

    private let data: UnsafePointer<UInt8>
    private let size: Int

    /// Number of the next bit.
    var position = 0

    init(_ data: UnsafePointer<UInt8>, _ size: Int) {
        self.data = data
        self.size = size
    }

    @inline(__always) func peek(_ bits: Int) -> Int {
        let at = position >> 3
        if at >= size { return 0 }
        let window = UInt32(bigEndian: UnsafeRawPointer(data + at).loadUnaligned(as: UInt32.self))
        return Int(UInt64(window &<< UInt32(position & 7)) >> UInt64(32 - bits))
    }

    @inline(__always) mutating func read(_ bits: Int) -> Int {
        let value = peek(bits)
        position += bits
        return value
    }

    @inline(__always) mutating func readSigned(_ bits: Int) -> Int { Self.signed(read(bits), bits) }

    /// Reads several numbers with sign.
    mutating func readSigned(_ bits: Int, _ target: UnsafeMutablePointer<Int32>, _ range: Range<Int>) {
        for i in range { target[i] = Int32(truncatingIfNeeded: readSigned(bits)) }
    }

    mutating func readFlag() -> Bool { read(1) == 1 }

    /// Continues at the next full byte.
    mutating func align() { position = (position + 7) & ~7 }

    /// Takes the lowest bits of a number as number with sign.
    @inline(__always) static func signed(_ value: Int, _ bits: Int) -> Int { (value << (Int.bitWidth - bits)) >> (Int.bitWidth - bits) }
}

/// A Huffman code. A symbol has one, two or four values. See ``Atrac9HuffmanTables`` for the two texts.
final class Atrac9HuffmanBook: @unchecked Sendable {
    /// Number of values of a symbol as power of two.
    private let valuesPower: Int

    /// Bits of one value.
    let valueBits: Int

    /// Length of the longest code.
    private let maxBits: Int

    /// For every pattern of ``maxBits`` bits the symbol that it starts with, and the length of its code from bit 8 on.
    private let symbols: UnsafeMutablePointer<UInt16>

    init(_ valuesPower: Int, _ lengths: String, _ codes: String) {
        self.valuesPower = valuesPower
        let lengths = lengths.utf8.map(Self.digit)
        let codes = codes.utf8.map(Self.digit)
        valueBits = lengths.count.trailingZeroBitCount >> valuesPower
        maxBits = lengths.max()!
        symbols = .allocate(capacity: 1 << maxBits)
        symbols.initialize(repeating: 0, count: 1 << maxBits)
        var next = 0
        for (symbol, length) in lengths.enumerated() where length > 0 {
            let code = codes[next] * 36 + codes[next + 1]
            next += 2
            precondition(code < 1 << length)
            (symbols + code << (maxBits - length)).update(repeating: UInt16(symbol | length << 8), count: 1 << (maxBits - length))
        }
    }

    deinit { symbols.deallocate() }

    private static func digit(_ sign: UInt8) -> Int { sign <= 57 ? Int(sign) - 48 : Int(sign) - 87 }

    /// Reads one symbol.
    @inline(__always) func read(_ reader: inout Atrac9BitReader) -> Int {
        let entry = Int(symbols[reader.peek(maxBits)])
        reader.position += entry >> 8
        return entry & 0xFF
    }

    /// Reads one symbol as number with sign.
    func readSigned(_ reader: inout Atrac9BitReader) -> Int { Atrac9BitReader.signed(read(&reader), valueBits) }

    /// Reads symbols and writes their values with sign.
    func readValues(_ reader: inout Atrac9BitReader, _ target: UnsafeMutablePointer<Int32>, _ range: Range<Int>) {
        let perSymbol = 1 << valuesPower
        let valueBits = valueBits
        var at = target + range.lowerBound
        for _ in 0..<range.count >> valuesPower {
            var symbol = read(&reader)
            for i in 0..<perSymbol {
                at[i] = Int32(truncatingIfNeeded: Atrac9BitReader.signed(symbol, valueBits))
                symbol >>= valueBits
            }
            at += perSymbol
        }
    }
}
