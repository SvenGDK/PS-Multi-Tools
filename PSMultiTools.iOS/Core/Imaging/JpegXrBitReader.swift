import Foundation

/// Reads a JPEG XR stream bit by bit, the highest bit of a byte first. The bytes of the file have to stay in memory as long as the reader is in use.
final class JpegXrBitReader {
    let data: UnsafeBufferPointer<UInt8>

    /// Only one thread at a time uses a reader. Values in memory of their own need no checks for that, which would take more time than the reading itself.
    private let memory = UnsafeMutablePointer<JpegXrBits>.allocate(capacity: 1)

    init(_ data: UnsafeBufferPointer<UInt8>) {
        self.data = data
        memory.initialize(to: JpegXrBits())
    }

    deinit { memory.deallocate() }

    /// The fast loops work on a copy of it and write it back at their end.
    var state: JpegXrBits {
        get { memory.pointee }
        set { memory.pointee = newValue }
    }

    /// The next whole byte that was not used yet.
    var position: Int { memory.pointee.place - memory.pointee.count >> 3 }

    /// More bits were used than the file has. The reader itself goes on with zeros.
    var isPastEnd: Bool { position > data.count }

    var remaining: Int { max(0, data.count - position) }

    /// Goes to a place in the file, false when it is outside.
    func tryStart(_ offset: Int) -> Bool {
        if offset < 0 || offset > data.count { return false }
        memory.pointee = JpegXrBits(place: offset)
        return true
    }

    /// Reads up to 32 bits.
    func read(_ length: Int) -> Int {
        if memory.pointee.count < length { memory.pointee.refill(data) }
        // Two shifts, because a shift by 64 does nothing.
        let value = (memory.pointee.bits &>> 1) &>> UInt64(truncatingIfNeeded: 63 - length)
        memory.pointee.skip(length)
        return Int(truncatingIfNeeded: value)
    }

    func readFlag() -> Bool { read(1) != 0 }

    /// Goes on with the next whole byte.
    func align() { memory.pointee.skip(memory.pointee.count & 7) }
}

/// The place of a reader and its next bits.
struct JpegXrBits {
    /// The next bits, the first one is the highest.
    var bits: UInt64 = 0

    /// Number of usable bits in `bits`, at least 32 after ``refill(_:)``.
    var count = 0

    /// The next byte that is not in `bits`.
    var place = 0

    @inline(__always)
    mutating func skip(_ length: Int) {
        bits = bits &<< UInt64(truncatingIfNeeded: length)
        count -= length
    }

    @inline(__always)
    mutating func refill(_ data: UnsafeBufferPointer<UInt8>) {
        if count > 32 { return }
        var next: UInt32 = 0
        if place <= data.count - 4 { next = UInt32(bigEndian: UnsafeRawPointer(data.baseAddress! + place).loadUnaligned(as: UInt32.self)) }
        else { for i in place..<place + 4 { next = next << 8 | (i < data.count ? UInt32(data[i]) : 0) } }
        bits |= UInt64(next) &<< UInt64(truncatingIfNeeded: 32 - count)
        place += 4
        count += 32
    }
}
