import Foundation

/// Unpacks a GZ file. Files with several parts one after the other are fine, too.
final class GzipInput: ByteInput {
    private let input: ByteInput
    private let inflater = Inflater(raw: true)
    private var buffer = bytes(1 << 16)
    private var position = 0
    private var limit = 0
    private var crc = Crc32()
    private var size = 0
    private var hasEnded = false

    init(_ input: ByteInput) throws {
        self.input = input
        super.init()
        if try !startPart() { throw DataFormatException("The start of a GZ file is missing.") }
    }

    override func close() {
        inflater.close()
        input.close()
    }

    override func read(_ target: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        if count == 0 { return 0 }
        while !hasEnded {
            if inflater.needsInput && !inflater.isFinished {
                if position == limit, try !fill() { throw EOFException() }
                inflater.setInput(buffer, offset: position, count: limit - position)
                position = limit
            }
            let read = try inflater.inflate(target, count)
            if read > 0 {
                crc.update(UnsafeRawBufferPointer(start: target, count: read))
                size += read
                return read
            }
            if inflater.isFinished { try endPart() }
        }
        return -1
    }

    private func fill() throws -> Bool {
        // The buffer must not have a second owner, or it would be copied.
        inflater.setInput([])
        position = 0
        limit = max(0, try input.read(&buffer))
        return limit > 0
    }

    private func byte() throws -> Int {
        if position == limit, try !fill() { throw EOFException() }
        position += 1
        return Int(buffer[position - 1])
    }

    /// Compares checksum and size, and looks for another part.
    private func endPart() throws {
        position = limit - inflater.remaining
        var numbers = [UInt8]()
        for _ in 0..<8 { numbers.append(UInt8(try byte())) }
        if numbers.u32le(0) != crc.value || numbers.u32le(4) != size & 0xFFFF_FFFF { throw DataFormatException("The checksum is wrong.") }
        hasEnded = try !startPart()
    }

    /// Reads the head of a part. False when there is something else, because some programs fill up their files.
    private func startPart() throws -> Bool {
        for expected in [0x1F, 0x8B] {
            if position == limit, try !fill() { return false }
            if try byte() != expected { return false }
        }
        let head = Crc32()
        head.update([0x1F, 0x8B])

        func next() throws -> Int {
            let value = try byte()
            head.update([UInt8(value)])
            return value
        }

        if try next() != 8 { throw DataFormatException("The kind of packing is unknown.") }
        let flags = try next()
        // Time, kind of packing and system.
        for _ in 0..<6 { _ = try next() }
        if flags & 4 != 0 {
            let extra = try next() | next() << 8
            for _ in 0..<extra { _ = try next() }
        }
        // Name and comment.
        for flag in [8, 16] where flags & flag != 0 { while try next() != 0 {} }
        if flags & 2 != 0 {
            let expected = head.value & 0xFFFF
            if try byte() | byte() << 8 != expected { throw DataFormatException("The start of a GZ file is damaged.") }
        }
        inflater.reset()
        crc = Crc32()
        size = 0
        return true
    }
}
