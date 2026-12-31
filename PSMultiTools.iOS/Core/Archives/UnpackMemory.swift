import Foundation
#if os(iOS)
import os
#endif

/// Memory for a decoder. The system only provides the parts that are used, so a large size alone costs nothing.
final class WorkMemory {
    let bytes: UnsafeMutablePointer<UInt8>

    /// Fails with a text for the user when the device does not have that much. Archives can ask for a dictionary of 4 GB.
    init(_ count: Int) throws {
        guard count <= Self.most, let memory = malloc(max(count, 1)) else { throw UserException(t("This device does not have enough free memory for this file.")) }
        bytes = memory.assumingMemoryBound(to: UInt8.self)
    }

    deinit { free(bytes) }

    /// The system ends an app that takes too much memory.
    private static var most: Int {
        #if os(iOS)
        // The simulator has no limit and answers with 0.
        let free = os_proc_available_memory()
        if free > 0 { return free / 2 }
        #endif
        return Int(ProcessInfo.processInfo.physicalMemory) / 2
    }
}

/// The next part of a packed stream in memory. Decoders read it without looking at its end for every byte.
final class PackedBuffer {
    private static let size = 1 << 16

    private let input: ByteInput
    private let slack: Int
    private let memory: WorkMemory
    private(set) var end: UnsafePointer<UInt8>
    private(set) var isAtEnd = false

    /// From here on, `slack` bytes can be read. They are zeros behind the end of the data.
    private(set) var last: UnsafePointer<UInt8>

    /// The first bytes are ready at ``start``.
    init(_ input: ByteInput, slack: Int) throws {
        self.input = input
        self.slack = slack
        memory = try WorkMemory(Self.size + slack)
        end = UnsafePointer(memory.bytes)
        last = end
        _ = try refill(end)
    }

    var start: UnsafePointer<UInt8> { UnsafePointer(memory.bytes) }

    /// Moves the data from `next` on to the start, reads more and returns the new place of `next`. Only allowed as long as ``isAtEnd`` is false.
    func refill(_ next: UnsafePointer<UInt8>) throws -> UnsafePointer<UInt8> {
        var count = end - next
        memmove(memory.bytes, next, count)
        while count < Self.size && !isAtEnd {
            let read = try input.read(memory.bytes + count, Self.size - count)
            if read < 0 {
                isAtEnd = true
                (memory.bytes + count).update(repeating: 0, count: slack)
            } else {
                count += read
            }
        }
        end = start + count
        last = isAtEnd ? end : end - slack
        return start
    }

    func close() { input.close() }
}

/// Lets exactly a number of bytes through. The end of the data before that is an error.
final class SizedInput: ByteInput {
    private let input: ByteInput
    private var left: Int

    init(_ input: ByteInput, _ size: Int) {
        self.input = input
        left = size
    }

    override func read(_ target: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        if left == 0 { return count == 0 ? 0 : -1 }
        let read = try input.read(target, min(count, left))
        if read < 0 { throw EOFException() }
        left -= read
        return read
    }

    override func close() { input.close() }
}

/// Compares the checksum at the end of the data.
final class CheckedInput: ByteInput {
    private let input: ByteInput
    private let expected: Int
    private let crc = Crc32()

    init(_ input: ByteInput, _ expected: Int) {
        self.input = input
        self.expected = expected
    }

    override func read(_ target: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        let read = try input.read(target, count)
        if read > 0 { crc.update(UnsafeRawBufferPointer(start: target, count: read)) }
        if read < 0 && crc.value != expected { throw DataFormatException("The checksum is wrong.") }
        return read
    }

    override func close() { input.close() }
}
