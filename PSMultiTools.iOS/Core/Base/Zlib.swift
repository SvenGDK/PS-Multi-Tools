import Foundation
import zlib

/// Damaged data of zlib.
final class DataFormatException: IOException, @unchecked Sendable {}

/// Unpacks zlib or, with `raw`, plain Deflate data piece by piece. Not for several threads at the same time.
final class Inflater: Closeable {
    private var stream = z_stream()
    private let window: Int32
    private var input: [UInt8] = []
    private var offset = 0
    private var limit = 0
    private var isOpen = true
    private(set) var isFinished = false
    /// True when the data was packed with a dictionary that is missing.
    private(set) var needsDictionary = false
    private(set) var totalIn = 0
    private(set) var totalOut = 0

    init(raw: Bool = false) {
        window = raw ? -MAX_WBITS : MAX_WBITS
        inflateInit2_(&stream, window, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
    }

    deinit { close() }

    var needsInput: Bool { offset >= limit }

    /// Bytes of the input that were not used.
    var remaining: Int { limit - offset }

    func setInput(_ data: [UInt8], offset: Int = 0, count: Int? = nil) {
        input = data
        self.offset = offset
        limit = offset + (count ?? data.count - offset)
    }

    /// Unpacks into a part of the list. Returns 0 when it needs more input or is at the end.
    func inflate(_ output: inout [UInt8], offset: Int = 0, count: Int? = nil) throws -> Int {
        let count = count ?? output.count - offset
        if count == 0 { return 0 }
        return try output.withUnsafeMutableBytes { try inflate($0.baseAddress! + offset, count) }
    }

    func inflate(_ output: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        if isFinished || count == 0 { return 0 }
        let (result, written): (Int32, Int) = input.withUnsafeBufferPointer { data in
            stream.next_in = data.baseAddress.map { UnsafeMutablePointer(mutating: $0 + offset) }
            stream.avail_in = uInt(limit - offset)
            stream.next_out = output.assumingMemoryBound(to: UInt8.self)
            stream.avail_out = uInt(count)
            let before = stream.avail_in
            let result = zlib.inflate(&stream, Z_NO_FLUSH)
            let used = Int(before - stream.avail_in)
            offset += used
            totalIn += used
            return (result, count - Int(stream.avail_out))
        }
        totalOut += written
        switch result {
        case Z_OK, Z_BUF_ERROR: break
        case Z_STREAM_END: isFinished = true
        case Z_NEED_DICT: needsDictionary = true
        default: throw DataFormatException(stream.msg.map { String(cString: $0) } ?? "zlib \(result)")
        }
        return written
    }

    /// Gives the dictionary that ``needsDictionary`` asks for. False when the data was packed with another one.
    func setDictionary(_ data: [UInt8]) -> Bool {
        if inflateSetDictionary(&stream, data, uInt(data.count)) != Z_OK { return false }
        needsDictionary = false
        return true
    }

    func reset() {
        inflateReset(&stream)
        isFinished = false
        needsDictionary = false
        offset = 0
        limit = 0
        totalIn = 0
        totalOut = 0
    }

    func close() {
        if isOpen { inflateEnd(&stream) }
        isOpen = false
    }
}

/// Packs data with zlib or, with `raw`, as plain Deflate data. Not for several threads at the same time.
final class Deflater: Closeable {
    private var stream = z_stream()
    private var input: [UInt8] = []
    private var offset = 0
    private var limit = 0
    private var isEnding = false
    private var isOpen = true
    private(set) var isFinished = false

    init(level: Int = -1, raw: Bool = false, strategy: Int32 = Z_DEFAULT_STRATEGY) {
        deflateInit2_(&stream, Int32(level), Z_DEFLATED, raw ? -MAX_WBITS : MAX_WBITS, 8, strategy, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
    }

    deinit { close() }

    var needsInput: Bool { offset >= limit }

    func setInput(_ data: [UInt8], offset: Int = 0, count: Int? = nil) {
        input = data
        self.offset = offset
        limit = offset + (count ?? data.count - offset)
    }

    /// No more input follows.
    func finish() { isEnding = true }

    /// Packs into a part of the list. Returns 0 when it needs more input or is at the end.
    func deflate(_ output: inout [UInt8], offset target: Int = 0, count: Int? = nil) -> Int {
        let count = count ?? output.count - target
        if isFinished || count == 0 { return 0 }
        return output.withUnsafeMutableBytes { bytes in
            input.withUnsafeBufferPointer { data in
                stream.next_in = data.baseAddress.map { UnsafeMutablePointer(mutating: $0 + offset) }
                stream.avail_in = uInt(limit - offset)
                stream.next_out = (bytes.baseAddress! + target).assumingMemoryBound(to: UInt8.self)
                stream.avail_out = uInt(count)
                let before = stream.avail_in
                let result = zlib.deflate(&stream, isEnding ? Z_FINISH : Z_NO_FLUSH)
                offset += Int(before - stream.avail_in)
                if result == Z_STREAM_END { isFinished = true }
                return count - Int(stream.avail_out)
            }
        }
    }

    func reset() {
        deflateReset(&stream)
        isEnding = false
        isFinished = false
        offset = 0
        limit = 0
    }

    func close() {
        if isOpen { deflateEnd(&stream) }
        isOpen = false
    }
}

/// Unpacks a stream of zlib or, with `raw`, Deflate data.
final class InflaterInput: ByteInput {
    private let input: ByteInput
    let inflater: Inflater
    private var buffer: [UInt8]

    init(_ input: ByteInput, inflater: Inflater = Inflater(), size: Int = 1 << 16) {
        self.input = input
        self.inflater = inflater
        buffer = bytes(size)
    }

    override func read(_ target: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        if count == 0 { return 0 }
        while true {
            let done = try inflater.inflate(target, count)
            if done > 0 { return done }
            if inflater.isFinished || inflater.needsDictionary { return -1 }
            if inflater.needsInput {
                let read = try input.read(&buffer)
                if read < 0 { throw EOFException() }
                inflater.setInput(buffer, offset: 0, count: read)
            }
        }
    }

    override func close() {
        inflater.close()
        input.close()
    }
}

/// Packs everything that is written and passes it on. `finish` has to be called at the end.
final class DeflaterOutput: ByteOutput {
    private let output: ByteOutput
    private let deflater: Deflater
    private var buffer = bytes(1 << 16)

    init(_ output: ByteOutput, deflater: Deflater = Deflater()) {
        self.output = output
        self.deflater = deflater
    }

    override func write(_ data: UnsafeRawPointer, _ count: Int) throws {
        deflater.setInput([UInt8](UnsafeRawBufferPointer(start: data, count: count)))
        while !deflater.needsInput { try pass() }
    }

    private func pass() throws {
        // On its own line, because the buffer has to be filled before the call takes it.
        let count = deflater.deflate(&buffer)
        try output.write(buffer, 0, count)
    }

    func finish() throws {
        deflater.finish()
        while !deflater.isFinished { try pass() }
        try output.flush()
    }

    override func close() { deflater.close() }
}

enum Zlib {
    /// Packs a complete piece of data.
    static func pack(_ data: [UInt8], level: Int = -1, raw: Bool = false) -> [UInt8] {
        let deflater = Deflater(level: level, raw: raw)
        defer { deflater.close() }
        deflater.setInput(data)
        deflater.finish()
        var result = [UInt8]()
        var buffer = bytes(1 << 16)
        while !deflater.isFinished {
            let count = deflater.deflate(&buffer)
            result.append(contentsOf: buffer[0..<count])
        }
        return result
    }

    /// Unpacks a complete piece of data whose size is known. Fails when it has another size.
    static func unpack(_ data: [UInt8], size: Int, raw: Bool = false) throws -> [UInt8] {
        let inflater = Inflater(raw: raw)
        defer { inflater.close() }
        inflater.setInput(data)
        var result = bytes(size)
        var done = 0
        while done < size {
            let read = try inflater.inflate(&result, offset: done, count: size - done)
            if read == 0 { throw EOFException() }
            done += read
        }
        return result
    }

    /// Unpacks a file with a gzip head.
    static func gunzip(_ data: [UInt8]) throws -> [UInt8] {
        guard data.count > 18, data[0] == 0x1F, data[1] == 0x8B else { throw DataFormatException("No gzip data") }
        var at = 10
        let flags = data[3]
        if flags & 4 != 0 { at += 2 + data.u16le(at) }
        for flag in [UInt8(8), 16] where flags & flag != 0 {
            while at < data.count && data[at] != 0 { at += 1 }
            at += 1
        }
        if flags & 2 != 0 { at += 2 }
        if at >= data.count { throw EOFException() }
        return try InflaterInput(SourceInput(MemorySource(data), position: at), inflater: Inflater(raw: true)).readAll()
    }
}
