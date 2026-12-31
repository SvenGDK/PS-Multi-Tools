import Foundation

/// Writes and decompresses disc images in the formats CSO, ZSO and DAX.
enum CompressedIso {
    static let defaultBlockSize = 2048
    private static let pieceSize = 1 << 20

    /// Compresses a disc image. A CSO or ZSO file as source is converted.
    /// - Parameters:
    ///   - source: ISO or another image. The content is not checked.
    ///   - name: Name of the new file. An existing file is replaced.
    ///   - level: 1 (fast) to 9 (small).
    ///   - blockSize: 2048 works everywhere. Larger blocks (a power of two up to 262144) save space, but not every reader knows them.
    static func compress(
        _ source: StorageFile, _ folder: StorageFolder, _ name: String, _ operation: Operation,
        format: CompressedIsoFormat = .cso, level: Int = 9, blockSize: Int = defaultBlockSize
    ) throws -> StorageFile {
        precondition((1...9).contains(level), "The level is a number from 1 to 9.")
        precondition(format != .dax, "DAX files can only be read.")
        if !(defaultBlockSize...CompressedIsoSource.maxBlockSize).contains(blockSize) || blockSize & (blockSize - 1) != 0 {
            throw UserException(t("The block size has to be a power of two from 2048 to 262144."))
        }
        let input = try openPlain(source)
        defer { input.close() }
        if input.size == 0 { throw UserException(t("{0} is empty.", source.name)) }
        if (input.size + blockSize - 1) / blockSize >= Int(Int32.max) / 4 { throw UserException(t("{0} is too large for this block size.", source.name)) }
        try operation.report(0, input.size, text: t("Writing {0}", name))
        return try use(folder.create(name)) { file in
            try writeBlocks(input, file.target, format, level, blockSize, operation)
            return try file.commit()
        }
    }

    /// Writes the original image of a CSO, ZSO or DAX file.
    static func decompress(_ source: StorageFile, _ folder: StorageFolder, _ name: String, _ operation: Operation) throws -> StorageFile {
        let file = try source.open()
        defer { file.close() }
        do {
            return try use(CompressedIsoSource(source: file, ownsSource: false)) { input in
                try folder.requireSpace(input.size)
                try operation.report(0, input.size, text: t("Writing {0}", name))
                return try folder.write(name) { try readBlocks(file, input, $0, operation) }
            }
        } catch let error as FormatException {
            throw UserException(Texts.titled(source.name, error.message), cause: error)
        }
    }

    private static func readBlocks(_ file: RandomSource, _ input: CompressedIsoSource, _ output: TargetOutput, _ operation: Operation) throws {
        let most = max(1, pieceSize / input.blockSize)
        let inflaters = Pool { InflaterPair() }
        defer { inflaters.close() }
        var next = 0
        var done = 0
        try OrderedWork.process(
            operation,
            { PackedPiece(most * input.blockSize) },
            { piece in
                let count = min(most, input.blockCount - next)
                piece.places = try (0..<count).map { try input.locate(next + $0) }
                try piece.load(file)
                next += count
                return count > 0
            },
            { piece in
                try inflaters.lend { own in
                    try piece.plain.withUnsafeMutableBytes { plain in
                        for (i, place) in piece.places.enumerated() {
                            try input.decompress(place, piece.packed, piece.positions[i], plain.baseAddress! + i * input.blockSize, own)
                        }
                    }
                }
            },
            { piece in
                let count = piece.places.reduce(0) { $0 + input.sizeOf($1.number) }
                try output.write(piece.plain, 0, count)
                done += count
                try operation.report(done, input.size)
            }
        )
    }

    private static func writeBlocks(
        _ input: RandomSource, _ target: RandomTarget, _ format: CompressedIsoFormat, _ level: Int, _ blockSize: Int, _ operation: Operation
    ) throws {
        let size = input.size
        let blocks = (size + blockSize - 1) / blockSize

        // Positions are stored in 31 bits. Larger files are aligned to 2, 4, ... bytes.
        let first = CompressedIsoSource.headerSize + 4 * (blocks + 1)
        var shift = 0
        while (first + 1 << shift + blocks * blockSize) >> shift > Int(Int32.max) { shift += 1 }
        let align = 1 << shift
        let output = TargetOutput(target, start: aligned(first, align))
        var table = TableWriter(target)

        let most = max(1, pieceSize / blockSize)
        let packers = Pool { BlockPacker(blockSize, level, format) }
        defer { packers.close() }
        var next = 0
        var done = 0
        try OrderedWork.process(
            operation,
            { PlainPiece(most * blockSize, most) },
            { piece in
                let wanted = min(piece.plain.count, size - next)
                if wanted <= 0 { return false }
                try input.readFully(next, &piece.plain, offset: 0, count: wanted)
                next += wanted
                piece.count = (wanted + blockSize - 1) / blockSize
                // The last block is filled up with zeros. The header keeps the real size.
                for i in wanted..<piece.count * blockSize { piece.plain[i] = 0 }
                return true
            },
            { piece in
                packers.lend { packer in
                    for i in 0..<piece.count { piece.blocks[i] = packer.pack(piece.plain, i * blockSize, &piece.packed, i * blockSize, align) }
                    packer.release()
                }
            },
            { piece in
                for i in 0..<piece.count {
                    let block = piece.blocks[i]
                    let isMarked = format == .cso2 ? block.isLz4 : block.length == 0
                    try table.add(output.position >> shift | (isMarked ? CompressedIsoSource.flag : 0))
                    if block.length == 0 { try output.write(piece.plain, i * blockSize, blockSize) } else { try output.write(piece.packed, i * blockSize, block.length) }
                    try output.writeZeros(aligned(output.position, align) - output.position)
                }
                done = min(size, done + piece.count * blockSize)
                try operation.report(done, size)
            }
        )
        try table.add(output.position >> shift)
        try table.flush()
        try output.flush()
        try target.write(0, header(format, size, blockSize, shift))
        // The space between the table and the first block belongs to nobody.
        if aligned(first, align) > first { try target.write(first, bytes(aligned(first, align) - first)) }
    }

    private static func openPlain(_ file: StorageFile) throws -> RandomSource {
        let source = try file.open()
        do {
            return try CompressedIsoSource.isCompressed(source.readUpTo(0, 4)) ? CompressedIsoSource(source: source) : source
        } catch {
            source.close()
            throw error
        }
    }

    fileprivate static func aligned(_ position: Int, _ align: Int) -> Int { (position + align - 1) / align * align }

    private static func header(_ format: CompressedIsoFormat, _ size: Int, _ blockSize: Int, _ shift: Int) -> [UInt8] {
        var header = bytes(CompressedIsoSource.headerSize)
        header.put(0, (format == .zso ? "ZISO" : "CISO").latin1)
        header.putI32le(4, CompressedIsoSource.headerSize)
        header.putI64le(8, size)
        header.putI32le(16, blockSize)
        header[20] = format == .cso2 ? 2 : 1
        header[21] = UInt8(shift)
        return header
    }
}

extension CompressedIso {
    /// Tools that one thread at a time can use. A thread that needs one takes one that is free, or a new one.
    fileprivate final class Pool<T: Closeable>: @unchecked Sendable {
        private let create: () -> T
        private let free = Atomic<[T]>([])

        init(_ create: @escaping () -> T) { self.create = create }

        func lend<R>(_ block: (T) throws -> R) rethrows -> R {
            let tool = free.run { $0.popLast() } ?? create()
            defer { free.run { $0.append(tool) } }
            return try block(tool)
        }

        func close() {
            free.value.forEach { $0.close() }
            free.value = []
        }
    }

    /// Writes the table with the positions of the blocks in large parts, while the blocks are written behind it.
    fileprivate struct TableWriter {
        private static let numbers = 1 << 16
        private let target: RandomTarget
        private var page = bytes(4 * numbers)
        private var filled = 0
        private var position = CompressedIsoSource.headerSize

        init(_ target: RandomTarget) { self.target = target }

        mutating func add(_ value: Int) throws {
            page.putI32le(filled, value)
            filled += 4
            if filled == page.count { try flush() }
        }

        mutating func flush() throws {
            try target.write(position, page, offset: 0, count: filled)
            position += filled
            filled = 0
        }
    }

    /// Several blocks on their way into a compressed image.
    fileprivate final class PlainPiece {
        var plain: [UInt8]
        var packed: [UInt8]
        /// Length of each compressed block, or 0 when it stays as it is, and whether it uses LZ4.
        var blocks: [(length: Int, isLz4: Bool)]
        var count = 0

        init(_ size: Int, _ most: Int) {
            plain = bytes(size)
            packed = bytes(size)
            blocks = [(length: Int, isLz4: Bool)](repeating: (0, false), count: most)
        }
    }

    /// Several blocks on their way out of a compressed image.
    fileprivate final class PackedPiece {
        var plain: [UInt8]
        var places: [CompressedIsoSource.StoredBlock] = []
        private(set) var packed: [UInt8] = []
        /// Where the blocks are in the packed bytes.
        private(set) var positions: [Int] = []

        init(_ size: Int) { plain = bytes(size) }

        /// Reads all blocks at once when they stand together, which is the normal case.
        func load(_ file: RandomSource) throws {
            if places.isEmpty { return }
            var first = Int.max
            var end = 0
            var total = 0
            for place in places {
                first = min(first, place.offset)
                end = max(end, place.offset + place.length)
                total += place.length
            }
            if end > file.size { throw EOFException() }
            if end - first <= max(total, plain.count) * 2 {
                reserve(end - first)
                try file.readFully(first, &packed, offset: 0, count: end - first)
                positions = places.map { $0.offset - first }
                return
            }
            reserve(total)
            positions = []
            var position = 0
            for place in places {
                try file.readFully(place.offset, &packed, offset: position, count: place.length)
                positions.append(position)
                position += place.length
            }
        }

        private func reserve(_ count: Int) {
            if packed.count < count { packed = bytes(count) }
        }
    }

    /// Compresses blocks on one thread.
    fileprivate final class BlockPacker: Closeable {
        private let blockSize: Int
        private let deflater: Deflater?
        private let lz4: Lz4Encoder?
        private var second: [UInt8]

        init(_ blockSize: Int, _ level: Int, _ format: CompressedIsoFormat) {
            self.blockSize = blockSize
            deflater = format == .zso ? nil : Deflater(level: level, raw: true)
            lz4 = format == .cso ? nil : Lz4Encoder(maxBlock: blockSize, level: level)
            second = format == .cso ? [] : bytes(blockSize)
        }

        /// Length of the compressed block, or 0 when compressing does not save space.
        func pack(_ plain: [UInt8], _ offset: Int, _ target: inout [UInt8], _ targetOffset: Int, _ align: Int) -> (length: Int, isLz4: Bool) {
            var length = 0
            var isLz4 = false
            if let deflater {
                deflater.reset()
                deflater.setInput(plain, offset: offset, count: blockSize)
                deflater.finish()
                let count = deflater.deflate(&target, offset: targetOffset, count: blockSize)
                if deflater.isFinished && count < blockSize { length = count }
            }
            if let lz4 {
                let other = lz4.compress(plain, offset, blockSize, &second, 0, blockSize)
                // LZ4 is faster to read, so it wins when both have the same size.
                if other > 0 && (length == 0 || other <= length) {
                    target.put(targetOffset, second, count: other)
                    length = other
                    isLz4 = true
                }
            }
            // With the alignment the block may be as large as the original. Version 2 even relies on the size to find plain blocks.
            return length > 0 && CompressedIso.aligned(length, align) < blockSize ? (length, isLz4) : (0, false)
        }

        /// Lets go of the data. Otherwise it would be copied when somebody changes it.
        func release() { deflater?.setInput([]) }

        func close() { deflater?.close() }
    }
}
