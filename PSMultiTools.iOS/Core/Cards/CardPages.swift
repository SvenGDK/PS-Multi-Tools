import Foundation

/// Error correction data of a page: three bytes for every 128 bytes, then zeros. It stands behind the page.
enum CardEcc {
    static let size = 16
    private static let part = 128
    private static let odd: UInt8 = 0x80

    /// Parity of single bits, pairs and halves of each byte. The highest bit is the parity of the whole byte.
    private static let parity: [UInt8] = (0..<256).map { value in
        let masks = [0x55, 0x33, 0x0F, 0, 0xAA, 0xCC, 0xF0, 0xFF]
        return UInt8(masks.indices.reduce(0) { $0 | ((value & masks[$1]).nonzeroBitCount & 1) << $1 })
    }

    /// Calculates the data for the page at an offset.
    static func update(_ data: inout [UInt8], _ offset: Int) {
        precondition(offset >= 0 && offset + CardImage.pageSize + size <= data.count)
        data.withUnsafeMutableBufferPointer { data in
            parity.withUnsafeBufferPointer { parity in
                let page = data.baseAddress! + offset
                let target = page + CardImage.pageSize
                for number in 0..<CardImage.pageSize / part {
                    let start = page + number * part
                    var columns: UInt8 = 0
                    var lines: UInt8 = 0
                    var inverted: UInt8 = 0
                    for i in 0..<part {
                        let bits = parity[Int(start[i])]
                        columns ^= bits
                        if bits & odd == 0 { continue }
                        inverted ^= ~UInt8(truncatingIfNeeded: i)
                        lines ^= UInt8(truncatingIfNeeded: i)
                    }
                    target[number * 3] = ~columns & 0x77
                    target[number * 3 + 1] = ~inverted & 0x7F
                    target[number * 3 + 2] = ~lines & 0x7F
                }
                for i in CardImage.pageSize / part * 3..<size { target[i] = 0 }
            }
        }
    }

    /// The same for a page of a complete image. Pages that were never written keep the value of erased memory.
    static func updateUnlessErased(_ data: inout [UInt8], _ offset: Int) {
        if data[offset..<offset + CardImage.pageSize].contains(where: { $0 != CardImage.erased }) {
            update(&data, offset)
        } else {
            for i in offset + CardImage.pageSize..<offset + CardImage.pageSize + size { data[i] = CardImage.erased }
        }
    }
}

/// The pages of a card image. Those that were used last stay in memory, and so do changed tables and folders. The image itself is only changed by ``commit()``.
final class CardPages {
    /// Together 4 MB, enough for the allocation table of the largest card.
    private static let slots = 8192
    private static let readAhead = 16

    private let file: RandomSource
    let hasEcc: Bool
    /// Number of pages.
    let count: Int
    /// Size of a page in the file.
    let stride: Int
    private var cached = [[UInt8]](repeating: [], count: slots)
    private var numbers = [Int](repeating: -1, count: slots)
    private var buffer: [UInt8]
    private var changed: [Int: [UInt8]] = [:]

    /// Takes the new content of files, because there can be a lot of it. Nil for a card that is only read.
    var change: CardJournal.Change?

    init(_ file: RandomSource, _ hasEcc: Bool, _ count: Int) {
        self.file = file
        self.hasEcc = hasEcc
        self.count = count
        stride = Self.strideOf(hasEcc)
        buffer = bytes(Self.readAhead * stride)
    }

    static func strideOf(_ hasEcc: Bool) -> Int { CardImage.pageSize + (hasEcc ? CardEcc.size : 0) }

    /// The content of a page.
    func read(_ page: Int) throws -> [UInt8] {
        if let data = changed[page] { return data }
        return try change?.read(page) ?? original(page)
    }

    /// The content of a page in the file.
    private func original(_ page: Int) throws -> [UInt8] {
        let slot = page & (Self.slots - 1)
        if numbers[slot] != page { try load(page) }
        return cached[slot]
    }

    private func load(_ page: Int) throws {
        let first = page & ~(Self.readAhead - 1)
        let pages = min(Self.readAhead, count - first)
        try file.readFully(first * stride, &buffer, offset: 0, count: pages * stride)
        for i in 0..<pages {
            let slot = (first + i) & (Self.slots - 1)
            cached[slot] = buffer.part(i * stride, stride)
            numbers[slot] = first + i
        }
    }

    /// Changes a page.
    func edit(_ page: Int, _ change: (inout [UInt8]) -> Void) throws {
        if changed[page] == nil { changed[page] = try read(page) }
        change(&changed[page]!)
    }

    /// Puts a page that was empty at first in the place of the old one.
    func replace(_ page: Int, _ fill: (inout [UInt8]) -> Void) {
        var data = bytes(stride)
        fill(&data)
        changed[page] = data
    }

    /// Writes a page with the content of a file.
    func write(_ page: Int, _ data: [UInt8]) throws {
        changed[page] = nil
        try change!.put(page, original(page), data)
    }

    /// Writes all changes into the image.
    func commit() throws {
        let change = change!
        for page in changed.keys.sorted() {
            if hasEcc { CardEcc.update(&changed[page]!, 0) }
            try change.put(page, original(page), changed[page]!)
        }
        try change.commit()
    }
}

/// Collects pages, so neighbours go into the file with one write.
final class PageWriter {
    private static let pages = 512
    private let target: RandomTarget
    private let stride: Int
    var buffer: [UInt8]
    private var first = 0
    private var count = 0

    init(_ target: RandomTarget, _ stride: Int) {
        self.target = target
        self.stride = stride
        buffer = bytes(Self.pages * stride)
    }

    /// The place in ``buffer`` for the content of a page. The caller fills it completely.
    func next(_ page: Int) throws -> Int {
        if count == Self.pages || count > 0 && page != first + count { try flush() }
        if count == 0 { first = page }
        count += 1
        return (count - 1) * stride
    }

    func flush() throws {
        if count > 0 { try target.write(first * stride, buffer, offset: 0, count: count * stride) }
        count = 0
    }
}
