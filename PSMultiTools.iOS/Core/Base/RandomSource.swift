import Foundation

/// Something that has to be closed: a file, a connection, a running program.
protocol Closeable: AnyObject {
    func close()
}

/// Runs a block and closes the resource at its end.
@discardableResult
func use<C, R>(_ resource: C, _ block: (C) throws -> R) rethrows -> R {
    defer { (resource as? Closeable)?.close() }
    return try block(resource)
}

/// Closes something with a block.
final class CloseAction: Closeable {
    private let action: () -> Void

    init(_ action: @escaping () -> Void) { self.action = action }

    func close() { action() }
}

/// Bytes that can be read at any position, also from several threads at the same time.
protocol RandomSource: Closeable {
    var size: Int { get }

    /// Reads up to `count` bytes at a position into the buffer and returns how many there were, or -1 at the end.
    func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int
}

/// Bytes that can also be written at any position.
protocol RandomTarget: RandomSource {
    func write(_ position: Int, _ buffer: UnsafeRawPointer, _ count: Int) throws

    func truncate(_ size: Int) throws
}

extension RandomSource {
    func close() {}

    /// Reads up to `count` bytes into a part of the list and returns how many there were, or -1 at the end.
    func read(_ position: Int, _ buffer: inout [UInt8], offset: Int = 0, count: Int? = nil) throws -> Int {
        let count = count ?? buffer.count - offset
        precondition(offset >= 0 && count >= 0 && offset + count <= buffer.count)
        if count == 0 { return 0 }
        return try buffer.withUnsafeMutableBytes { try read(position, $0.baseAddress! + offset, count) }
    }

    /// Fills the memory. Fails at the end of the file.
    func readFully(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws {
        var done = 0
        while done < count {
            let read = try read(position + done, buffer + done, count - done)
            if read <= 0 { throw EOFException() }
            done += read
        }
    }

    /// Fills a part of the list. Fails at the end of the file.
    func readFully(_ position: Int, _ buffer: inout [UInt8], offset: Int = 0, count: Int? = nil) throws {
        let count = count ?? buffer.count - offset
        precondition(offset >= 0 && count >= 0 && offset + count <= buffer.count)
        if count == 0 { return }
        try buffer.withUnsafeMutableBytes { try readFully(position, $0.baseAddress! + offset, count) }
    }

    /// Reads exactly `count` bytes at a position.
    func readAt(_ position: Int, _ count: Int) throws -> [UInt8] {
        if count < 0 || position < 0 || count > size - position { throw EOFException() }
        if count == 0 { return [] }
        return try [UInt8](unsafeUninitializedCapacity: count) { buffer, filled in
            try readFully(position, buffer.baseAddress!, count)
            filled = count
        }
    }

    /// Reads as many bytes as available, up to `count`.
    func readUpTo(_ position: Int, _ count: Int) throws -> [UInt8] {
        position < 0 || position >= size ? [] : try readAt(position, min(count, size - position))
    }

    /// Reads everything. For small files such as pictures and tables.
    func readAll(maxSize: Int = 256 << 20) throws -> [UInt8] {
        if size > maxSize { throw UserException(t("The file is too large.")) }
        return try readAt(0, size)
    }

    /// A part of the source. Closing it does not close the source.
    func slice(_ position: Int, _ length: Int) throws -> RandomSource { try SliceSource(self, position, length) }

    /// Copies a part of the source and reports each block.
    func copyTo(_ output: ByteOutput, _ operation: Operation, position: Int = 0, count: Int? = nil, doneBefore: Int = 0, total: Int? = nil, status: String? = nil) throws {
        let count = count ?? size - position
        let total = total ?? count
        if let status { try operation.report(doneBefore, total, text: status) }
        var buffer = bytes(min(1 << 20, max(1, count)))
        var done = 0
        while done < count {
            let read = try read(position + done, &buffer, offset: 0, count: min(buffer.count, count - done))
            if read <= 0 { throw EOFException() }
            try output.write(buffer, 0, read)
            done += read
            try operation.report(doneBefore + done, total)
        }
    }
}

extension RandomTarget {
    func write(_ position: Int, _ buffer: [UInt8], offset: Int = 0, count: Int? = nil) throws {
        let count = count ?? buffer.count - offset
        precondition(offset >= 0 && count >= 0 && offset + count <= buffer.count)
        if count == 0 { return }
        try buffer.withUnsafeBytes { try write(position, $0.baseAddress! + offset, count) }
    }
}

private final class SliceSource: RandomSource {
    private let source: RandomSource
    private let start: Int
    let size: Int

    init(_ source: RandomSource, _ start: Int, _ size: Int) throws {
        if start < 0 || size < 0 || size > source.size - start { throw EOFException() }
        self.source = source
        self.start = start
        self.size = size
    }

    func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        position >= size ? -1 : try source.read(start + position, buffer, min(count, size - position))
    }
}

/// Data in memory.
final class MemorySource: RandomSource {
    let data: [UInt8]

    init(_ data: [UInt8]) { self.data = data }

    var size: Int { data.count }

    func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) -> Int {
        if position >= data.count { return -1 }
        let part = min(count, data.count - position)
        data.withUnsafeBytes { buffer.copyMemory(from: $0.baseAddress! + position, byteCount: part) }
        return part
    }
}

/// Several sources one after the other, for example the parts of a split file.
final class JoinedSource: RandomSource {
    private let parts: [RandomSource]
    private let starts: [Int]

    init(_ parts: [RandomSource]) {
        self.parts = parts
        starts = parts.reduce(into: [0]) { $0.append($0.last! + $1.size) }
    }

    var size: Int { starts.last! }

    func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        if position >= size { return -1 }
        // The last part that begins at the position or before it. Empty parts have the same start as the next one.
        var low = 0
        var high = parts.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if starts[middle] <= position { low = middle } else { high = middle - 1 }
        }
        let inside = position - starts[low]
        return try parts[low].read(inside, buffer, min(count, parts[low].size - inside))
    }

    func close() { parts.forEach { $0.close() } }
}

/// A file on a drive.
final class FileTarget: RandomTarget {
    private let lock = NSLock()
    private var file: Int32
    private let path: String
    /// Keeps the permission for a file that the user has chosen.
    private let access: AnyObject?

    init(_ path: String, writable: Bool = false, access: AnyObject? = nil) throws {
        self.path = path
        self.access = access
        file = open(path, writable ? O_RDWR | O_CREAT | O_CLOEXEC : O_RDONLY | O_CLOEXEC, 0o644)
        if file < 0 { throw IOException.system(errno, path) }
    }

    deinit { close() }

    private func handle() throws -> Int32 {
        lock.lock()
        defer { lock.unlock() }
        if file < 0 { throw IOException("The file is closed.") }
        return file
    }

    var size: Int {
        var info = stat()
        guard let file = try? handle(), fstat(file, &info) == 0 else { return 0 }
        return Int(info.st_size)
    }

    func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        if count == 0 { return 0 }
        let file = try handle()
        while true {
            let read = pread(file, buffer, count, off_t(position))
            if read > 0 { return read }
            if read == 0 { return -1 }
            if errno != EINTR { throw IOException.system(errno, path) }
        }
    }

    func write(_ position: Int, _ buffer: UnsafeRawPointer, _ count: Int) throws {
        let file = try handle()
        var done = 0
        while done < count {
            let written = pwrite(file, buffer + done, count - done, off_t(position + done))
            if written < 0 {
                if errno == EINTR { continue }
                throw IOException.system(errno, path)
            }
            done += written
        }
    }

    func truncate(_ size: Int) throws {
        if ftruncate(try handle(), off_t(size)) != 0 { throw IOException.system(errno, path) }
    }

    func close() {
        lock.lock()
        let old = file
        file = -1
        lock.unlock()
        if old >= 0 { Darwin.close(old) }
    }
}
