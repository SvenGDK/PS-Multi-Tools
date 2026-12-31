import Foundation

/// Bytes that are read one after the other.
class ByteInput: Closeable {
    /// Reads up to `count` bytes, at least one. Returns -1 at the end.
    func read(_ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int { -1 }

    func close() {}

    /// Leaves out up to `count` bytes and returns how many there were.
    func skip(_ count: Int) throws -> Int {
        var trash = bytes(min(max(count, 1), 1 << 16))
        var done = 0
        while done < count {
            let read = try read(&trash, offset: 0, count: min(trash.count, count - done))
            if read < 0 { break }
            done += read
        }
        return done
    }

    /// The next byte, -1 at the end.
    func read() throws -> Int {
        var one: UInt8 = 0
        return try withUnsafeMutableBytes(of: &one) { try read($0.baseAddress!, 1) } < 0 ? -1 : Int(one)
    }

    final func read(_ buffer: inout [UInt8], offset: Int = 0, count: Int? = nil) throws -> Int {
        let count = count ?? buffer.count - offset
        precondition(offset >= 0 && count >= 0 && offset + count <= buffer.count)
        if count == 0 { return 0 }
        return try buffer.withUnsafeMutableBytes { try read($0.baseAddress! + offset, count) }
    }

    /// Fills a part of the list. Fails when the data ends before.
    final func readFully(_ buffer: inout [UInt8], offset: Int = 0, count: Int? = nil) throws {
        let count = count ?? buffer.count - offset
        var done = 0
        while done < count {
            let read = try read(&buffer, offset: offset + done, count: count - done)
            if read <= 0 { throw EOFException() }
            done += read
        }
    }

    /// Reads exactly `count` bytes.
    final func readExactly(_ count: Int) throws -> [UInt8] {
        var data = bytes(count)
        try readFully(&data)
        return data
    }

    /// Reads up to `count` bytes. The result is only shorter at the end of the data.
    final func readUpTo(_ count: Int) throws -> [UInt8] {
        var data = bytes(count)
        var done = 0
        while done < count {
            let read = try read(&data, offset: done, count: count - done)
            if read < 0 { break }
            done += read
        }
        if done < count { data.removeLast(count - done) }
        return data
    }

    /// Everything up to the end.
    final func readAll(maxSize: Int = Int.max) throws -> [UInt8] {
        var data = [UInt8]()
        var buffer = bytes(1 << 16)
        while true {
            let read = try read(&buffer)
            if read < 0 { return data }
            data.append(contentsOf: buffer[0..<read])
            if data.count > maxSize { throw UserException(t("The file is too large.")) }
        }
    }
}

/// Reads a source from a position on. The stream has its own position, so several can read the same source.
final class SourceInput: ByteInput {
    private let source: RandomSource
    private let end: Int
    private(set) var position: Int

    init(_ source: RandomSource, position: Int = 0, end: Int? = nil) {
        self.source = source
        self.position = position
        self.end = end ?? source.size
    }

    override func read(_ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        if count == 0 { return 0 }
        if position >= end { return -1 }
        let read = try source.read(position, buffer, min(count, end - position))
        if read > 0 { position += read }
        return read
    }

    override func skip(_ count: Int) -> Int {
        let skipped = min(max(count, 0), end - position)
        position += skipped
        return skipped
    }

    var available: Int { end - position }
}

extension RandomSource {
    func asInput(position: Int = 0) -> SourceInput { SourceInput(self, position: position) }
}

/// Data in memory as a stream.
func inputOf(_ data: [UInt8]) -> SourceInput { SourceInput(MemorySource(data)) }

/// Reads larger blocks from another stream, so many small reads stay fast.
final class BufferedInput: ByteInput {
    private let input: ByteInput
    private var buffer: [UInt8]
    private var position = 0
    private var limit = 0

    init(_ input: ByteInput, size: Int = 1 << 16) {
        self.input = input
        buffer = bytes(size)
    }

    private func fill() throws -> Bool {
        let read = try input.read(&buffer)
        position = 0
        limit = max(read, 0)
        return read > 0
    }

    override func read() throws -> Int {
        if position == limit, try !fill() { return -1 }
        position += 1
        return Int(buffer[position - 1])
    }

    override func read(_ target: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        if count == 0 { return 0 }
        if position == limit {
            if count >= buffer.count { return try input.read(target, count) }
            if try !fill() { return -1 }
        }
        let part = min(count, limit - position)
        buffer.withUnsafeBytes { target.copyMemory(from: $0.baseAddress! + position, byteCount: part) }
        position += part
        return part
    }

    override func close() { input.close() }
}

/// Bytes that are written one after the other.
class ByteOutput: Closeable {
    func write(_ buffer: UnsafeRawPointer, _ count: Int) throws {}

    func flush() throws {}

    func close() {}

    /// Writes one byte. Only its lowest 8 bits count.
    func write(_ value: Int) throws {
        var one = UInt8(truncatingIfNeeded: value)
        try withUnsafeBytes(of: &one) { try write($0.baseAddress!, 1) }
    }

    final func write(_ data: [UInt8], _ offset: Int, _ count: Int) throws {
        precondition(offset >= 0 && count >= 0 && offset + count <= data.count)
        if count == 0 { return }
        try data.withUnsafeBytes { try write($0.baseAddress! + offset, count) }
    }

    final func write(_ data: [UInt8]) throws { try write(data, 0, data.count) }

    final func write(_ text: String) throws { try write(Array(text.utf8)) }

    final func writeZeros(_ count: Int) throws {
        let zeros = bytes(min(max(count, 0), 1 << 16))
        var left = count
        while left > 0 {
            let part = min(left, zeros.count)
            try write(zeros, 0, part)
            left -= part
        }
    }
}

/// Collects everything in memory.
final class ByteArrayOutput: ByteOutput {
    private(set) var data: [UInt8] = []

    init(capacity: Int = 0) { data.reserveCapacity(capacity) }

    var size: Int { data.count }

    override func write(_ buffer: UnsafeRawPointer, _ count: Int) {
        data.append(contentsOf: UnsafeRawBufferPointer(start: buffer, count: count))
    }

    override func write(_ value: Int) { data.append(UInt8(truncatingIfNeeded: value)) }

    func reset() { data.removeAll(keepingCapacity: true) }
}

/// Writes one byte after the other to a target. `position` is the place of the next byte.
final class TargetOutput: ByteOutput {
    private let target: RandomTarget
    private var buffer = bytes(1 << 18)
    private var filled = 0
    private var flushed: Int

    init(_ target: RandomTarget, start: Int = 0) {
        self.target = target
        flushed = start
    }

    var position: Int { flushed + filled }

    override func write(_ value: Int) throws {
        if filled == buffer.count { try flush() }
        buffer[filled] = UInt8(truncatingIfNeeded: value)
        filled += 1
    }

    override func write(_ data: UnsafeRawPointer, _ count: Int) throws {
        if count > buffer.count - filled { try flush() }
        if count >= buffer.count {
            try target.write(flushed, data, count)
            flushed += count
            return
        }
        buffer.withUnsafeMutableBytes { ($0.baseAddress! + filled).copyMemory(from: data, byteCount: count) }
        filled += count
    }

    /// Continues at another place.
    func seek(_ position: Int) throws {
        try flush()
        flushed = position
    }

    /// Has to be called at the end, because `close` cannot report an error.
    override func flush() throws {
        if filled == 0 { return }
        try target.write(flushed, buffer, offset: 0, count: filled)
        flushed += filled
        filled = 0
    }
}
