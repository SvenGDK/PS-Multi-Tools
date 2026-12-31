import Foundation

/// Looks at any place of a large file. The parts that were used last stay in memory, so small jumps cost nothing. Not for several threads at the same time.
final class PagedBytes {
    private static let bits = 14
    static let pageSize = 1 << bits
    static let mask = pageSize - 1

    /// Together 16 MB.
    private static let pageCount = 1024

    let size: Int
    private let source: RandomSource
    private let pages = UnsafeMutablePointer<UnsafeMutableRawPointer?>.allocate(capacity: pageCount)
    private let numbers = UnsafeMutablePointer<Int>.allocate(capacity: pageCount)

    init(_ source: RandomSource) {
        self.source = source
        size = source.size
        pages.initialize(repeating: nil, count: Self.pageCount)
        numbers.initialize(repeating: -1, count: Self.pageCount)
    }

    deinit {
        for i in 0..<Self.pageCount { pages[i]?.deallocate() }
        pages.deallocate()
        numbers.deallocate()
    }

    /// The part with a position, which is at `position & mask` there. It is only valid until the next call. Bytes behind the end of the file are zero.
    @inline(__always)
    func page(_ position: Int) throws -> UnsafeRawPointer {
        let number = position >> Self.bits
        let slot = number & (Self.pageCount - 1)
        if numbers[slot] != number { try load(number, slot) }
        return UnsafeRawPointer(pages[slot].unsafelyUnwrapped)
    }

    @inline(never)
    private func load(_ number: Int, _ slot: Int) throws {
        // Some more bytes than needed, so eight bytes can be read at each position of a page.
        let count = Self.pageSize + 8
        let page = pages[slot] ?? UnsafeMutableRawPointer.allocate(byteCount: count, alignment: 16)
        pages[slot] = page
        numbers[slot] = -1
        var filled = 0
        while filled < count {
            let read = try source.read(number << Self.bits + filled, page + filled, count - filled)
            if read <= 0 { break }
            filled += read
        }
        (page + filled).initializeMemory(as: UInt8.self, repeating: 0, count: count - filled)
        numbers[slot] = number
    }

    /// Eight bytes as number, the first one lowest.
    @inline(__always)
    func long(_ position: Int) throws -> UInt64 { UInt64(littleEndian: try page(position).loadUnaligned(fromByteOffset: position & Self.mask, as: UInt64.self)) }

    /// Passes a part on in pieces: their place in memory and the number of bytes.
    @inline(__always)
    func forEachPiece(_ position: Int, _ count: Int, _ action: (UnsafeRawPointer, Int) throws -> Void) throws {
        var at = position
        var left = count
        while left > 0 {
            let inside = at & Self.mask
            let part = min(left, Self.pageSize - inside)
            try action(try page(at) + inside, part)
            at += part
            left -= part
        }
    }
}
