import Foundation

/// The data of an image does not fit its format. The message is written for the user.
final class DamagedImageException: UserException, @unchecked Sendable {}

/// True for errors that damaged data or a wrong key can cause. All others, for example of the drive, have to reach the user as they are.
func isDamage(_ error: Error) -> Bool { error is DamagedImageException || error is EOFException || error is DataFormatException }

/// Objects that are expensive to create and belong to one thread at a time, such as ciphers with their memory.
final class Pool<T>: @unchecked Sendable {
    private let lock = NSLock()
    private let create: () -> T
    private var free: [T] = []

    init(create: @escaping () -> T) { self.create = create }

    func use<R>(_ block: (T) throws -> R) rethrows -> R {
        let one = take()
        defer { giveBack(one) }
        return try block(one)
    }

    func take() -> T {
        lock.lock()
        let one = free.popLast()
        lock.unlock()
        return one ?? create()
    }

    func giveBack(_ one: T) {
        lock.lock()
        free.append(one)
        lock.unlock()
    }

    /// Forgets all objects that nobody uses.
    func clear() {
        lock.lock()
        let old = free
        free = []
        lock.unlock()
        _ = old
    }
}

/// Memory that is not a list, so several threads can fill different parts of it and nothing copies it by accident. It starts with zeros.
final class Memory: @unchecked Sendable {
    let start: UnsafeMutableRawPointer
    let count: Int

    init(_ count: Int) {
        self.count = count
        start = .allocate(byteCount: max(count, 1), alignment: 64)
        start.initializeMemory(as: UInt8.self, repeating: 0, count: count)
    }

    deinit { start.deallocate() }
}

/// Keeps a few blocks in memory, because many small files can share one block that takes long to read. Every place has its own lock, so a thread only waits when
/// another one is reading the same block.
final class BlockCache: @unchecked Sendable {
    private final class Place {
        let lock = NSLock()
        var number = -1
        var data: Memory?
    }

    private let places: [Place]
    private let blockSize: Int

    init(places: Int, blockSize: Int) {
        self.places = (0..<places).map { _ in Place() }
        self.blockSize = blockSize
    }

    /// Copies a part of a block. `load` reads the complete block when it is not in memory.
    func copy(_ number: Int, _ inside: Int, _ target: UnsafeMutableRawPointer, _ count: Int, _ load: (Int, UnsafeMutableRawPointer) throws -> Void) throws {
        precondition(number >= 0 && inside >= 0 && count >= 0 && count <= blockSize - inside)
        let place = places[number % places.count]
        place.lock.lock()
        defer { place.lock.unlock() }
        let data = place.data ?? Memory(blockSize)
        if place.number != number {
            place.data = data
            // The block is only valid when it could be read completely.
            place.number = -1
            try load(number, data.start)
            place.number = number
        }
        target.copyMemory(from: data.start + inside, byteCount: count)
    }

    /// Forgets all blocks.
    func clear() {
        for place in places {
            place.lock.lock()
            place.number = -1
            place.lock.unlock()
        }
    }
}

extension RandomSource {
    /// Fills the memory from a place that a damaged file can have made up. A place outside of the source counts as its end.
    func readInside(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws {
        if position < 0 || count < 0 || count > size - position { throw EOFException() }
        try readFully(position, buffer, count)
    }

    /// Fills the memory. Bytes behind the end of the source are zero, because images can leave out the end of their last block.
    func readPadded(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws {
        if position < 0 || position >= size { throw EOFException() }
        let real = min(count, size - position)
        try readFully(position, buffer, real)
        if real < count { memset(buffer + real, 0, count - real) }
    }

    /// Reads a block that can go over the end of the source. The missing bytes are zero.
    func readPadded(_ position: Int, _ buffer: inout [UInt8]) throws {
        let count = buffer.count
        try buffer.withUnsafeMutableBytes { if count > 0 { try readPadded(position, $0.baseAddress!, count) } }
    }

    /// Reads a table of numbers with 64 bits.
    func readNumbers(_ position: Int, _ count: Int) throws -> [Int] {
        if position < 0 || position > size || count < 0 || count > (size - position) / 8 { throw EOFException() }
        if count == 0 { return [] }
        return try [Int](unsafeUninitializedCapacity: count) { numbers, filled in
            try readFully(position, UnsafeMutableRawPointer(numbers.baseAddress!), count * 8)
            for i in 0..<count { numbers[i] = Int(littleEndian: numbers[i]) }
            filled = count
        }
    }
}

/// A part of an image. Its place is only checked when it is read, so one damaged file does not hide the others.
final class ImageRange: RandomSource {
    /// No image is that large. A damaged place behind it could be too large to add something to it.
    private static let farthest = 1 << 60

    private let image: RandomSource
    private let start: Int
    let size: Int

    init(image: RandomSource, start: Int, size: Int) {
        self.image = image
        self.start = start
        self.size = max(0, size)
    }

    func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        if position >= size { return -1 }
        if start < 0 || position < 0 || start > Self.farthest || position > Self.farthest { throw EOFException() }
        return try image.read(start + position, buffer, min(count, size - position))
    }
}

/// A file whose blocks are spread over an image.
final class ImageBlocks: RandomSource {
    private let image: RandomSource
    private let numbers: [Int32]
    private let blockSize: Int
    let size: Int

    init(image: RandomSource, numbers: [Int32], blockSize: Int, size: Int) {
        self.image = image
        self.numbers = numbers
        self.blockSize = blockSize
        self.size = max(0, size)
    }

    func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        if position >= size { return -1 }
        let first = position / blockSize
        if position < 0 || first >= numbers.count || numbers[first] < 0 { throw EOFException() }
        let inside = position % blockSize
        let wanted = min(count, size - position)
        // Blocks that follow each other are read at once.
        var last = first
        while last + 1 < numbers.count && Int(numbers[last + 1]) == Int(numbers[last]) + 1 && (last + 1 - first) * blockSize - inside < wanted { last += 1 }
        let available = (last + 1 - first) * blockSize - inside
        return try image.read(Int(numbers[first]) * blockSize + inside, buffer, min(wanted, available))
    }
}
