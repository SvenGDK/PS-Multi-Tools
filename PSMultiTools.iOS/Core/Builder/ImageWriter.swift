// From LibProsperoPkg, a library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GNU General Public License, version 3
import Foundation

/// What the other parts of a package need to know about the finished image.
struct ImageResult {
    /// SHA3-256 of every 64 KB of the image.
    let digests: DigestList
    /// CRC-32C of every 64 KB of the image.
    let checksums: [UInt32]
    /// SHA3-256 of every block of the plain inner image.
    let blockDigests: DigestList
    /// Number of 64 KB blocks of the packed inner image.
    let packedBlocks: Int
    /// Place of the tables of the file system in the packed inner image.
    let tablesOffset: Int
    /// The content of naps_pkg_layout.dat.
    let blockTable: [UInt8]
    /// Number of the 64 KB block with the superblock.
    let superblock: Int
    /// The hash in the superblock.
    let superblockSeal: [UInt8]

    /// Size of the image.
    var size: Int { checksums.count * FileSystem.blockSize }

    /// The sizes of the parts of the only PlayGo chunk, which is everything in front of the container. The first part ends with the first 64 KB of the inner
    /// tables, even if these tables need more. An image without data has only one part.
    var parts: [Int] {
        let first = tablesOffset + FileSystem.blockSize
        let total = FileSystem.blockSize + size
        return tablesOffset > 0 ? [first, total - first] : [total]
    }
}

/// Writes the image of a package. Several blocks are read and packed at the same time and written in their order, so the size of a package does not matter for
/// the memory. Blocks with the same data are in the package only once. The image of a fake-signed package is not encrypted.
final class ImageWriter {
    /// Blocks that wait for their turn keep the threads busy when some blocks take longer than others.
    private static let piecesPerThread = 3

    // What a thread and its blocks need.
    private static let memoryToPack = 30 << 20
    private static let memoryToStore = 6 << 20
    private static let packersToStore = 2

    /// All threads together never need more than this, because the system ends apps that take too much memory.
    private static let mostMemory = 200 << 20

    /// Bytes that the lists of all blocks need for each one.
    private static let listsForBlock = 320

    /// A block on its way through the threads.
    private final class Piece {
        let packed = PackedBlock()
        var number = 0
        var block = ImageBlock(content: .empty, file: nil, size: 0)

        /// The file of the block, and the place of the block in it. Nil for the empty area and the tables.
        var file: OpenFile?
        var position = 0

        /// The hash and the checksums of the plain data, see ``ImageBlock``.
        var digest: [UInt8] = []
        var checksum = 0
        var shortChecksum = 0
        var work: Future<Void>?
    }

    private let layout: ImageLayout
    private let isPacked: Bool
    private let operation: Operation
    private let workers: Workers
    private let output: ImageOutput
    private let known: KnownBlocks

    /// Packers that may be in use. Without packing only the tables and the empty area need one, so there are fewer than threads.
    private let freePackers: DispatchSemaphore
    private let packers = Atomic<[BlockPacker]>([])
    private let openFiles = Atomic<[ObjectIdentifier: OpenFile]>([:])
    private var freePieces: [Piece] = []

    /// The last block that was added to the image.
    private var last: ImageBlock?

    /// - Parameters:
    ///   - start: Place of the image in `target`.
    ///   - isPacked: False to store all files as they are.
    init(layout: ImageLayout, target: RandomTarget, start: Int, isPacked: Bool, operation: Operation) {
        func countThreads(_ memory: Int) -> Int {
            min(Workers.countFor(memory, memoryOfCaller: layout.blocks.count * Self.listsForBlock), max(1, Self.mostMemory / memory))
        }
        self.layout = layout
        self.isPacked = isPacked
        self.operation = operation
        workers = Workers(threads: countThreads(isPacked ? Self.memoryToPack : Self.memoryToStore))
        output = ImageOutput(target: target, start: start, workers: workers)
        known = KnownBlocks(blocks: layout.blocks.count)
        freePackers = DispatchSemaphore(value: isPacked ? workers.threads : min(Self.packersToStore, countThreads(Self.memoryToPack)))
    }

    /// Writes the complete image and gives the layout its places.
    func write() throws -> ImageResult {
        defer {
            workers.close()
            for file in openFiles.value.values { file.close() }
        }
        try writeFiles()
        layout.arrange()
        try writeBlocks(layout.firstTable) { _ in }
        layout.complete()
        let packedSize = output.position
        try output.finish()
        try ImageOutput.checkSize(output.position)

        let packedBlocks = output.checksums.count
        let blockTable = BlockTableWriter.write(layout, packedBlocks)
        try output.append(blockTable)
        try output.finish()
        let superblock = output.checksums.count
        let seal = try OuterTables(output: output, imageBlocks: packedBlocks, imageSize: packedSize, plainSize: layout.end, tableSize: blockTable.count).write()
        return ImageResult(
            digests: output.digests, checksums: output.checksums, blockDigests: known.digests, packedBlocks: packedBlocks,
            tablesOffset: layout.blocks[layout.firstTable].offset, blockTable: blockTable, superblock: superblock, superblockSeal: seal
        )
    }

    /// Packs all files and the empty area.
    private func writeFiles() throws {
        let total = layout.data.reduce(0) { $0 + $1.size }
        var done = 0
        var tenth = 1
        try writeBlocks(0) { size in
            done += size
            try operation.report(min(done, total), max(1, total))
            try ImageOutput.checkSize(output.position)
            while tenth < 10 && done * 10 >= total * tenth {
                operation.log(t(mark("LibProsperoPkg", "Packed {0} % of the files."), tenth * 10))
                tenth += 1
            }
        }
    }

    /// Packs all blocks from the one with the number `first` on and writes them in their order. `onBlock` gets the size of every block.
    private func writeBlocks(_ first: Int, _ onBlock: (Int) throws -> Void) throws {
        var waiting: [Piece] = []
        var next = first
        var file: OpenFile?
        var position = 0
        while true {
            while next < layout.blocks.count && waiting.count < workers.threads * Self.piecesPerThread {
                try operation.throwIfCancelled()
                let block = layout.blocks[next]
                if block.file == nil {
                    file = nil
                } else if file?.file !== block.file {
                    file = open(block.file!)
                    position = 0
                }
                let piece = freePieces.popLast() ?? Piece()
                piece.number = next
                piece.block = block
                piece.file = file
                piece.position = position
                position += block.size
                next += 1
                // Without a pool of its own the calling thread keeps the work of all blocks, and with it this object, until it ends.
                piece.work = autoreleasepool { workers.start { [self] in try pack(piece) } }
                waiting.append(piece)
            }
            if waiting.isEmpty { return }
            let piece = waiting.removeFirst()
            try piece.work!.await()
            try operation.throwIfCancelled()
            try place(piece)
            try onBlock(piece.block.size)
            piece.file = nil
            piece.work = nil
            freePieces.append(piece)
        }
    }

    private func open(_ file: ImageFile) -> OpenFile {
        let open = OpenFile(file) { [openFiles] file in openFiles.run { $0[ObjectIdentifier(file)] = nil } }
        openFiles.run { $0[ObjectIdentifier(open)] = open }
        return open
    }

    /// Reads and packs a block, and notes what the tables need to know about its data.
    private func pack(_ piece: Piece) throws {
        let block = piece.block
        // Modules stay as they are, because the console maps them into memory. The empty area and the tables are always packed.
        if block.isModule || (!isPacked && block.file != nil) {
            let isNew = try piece.packed.bytes.withUnsafeMutableBytes { try fill(piece, $0.baseAddress!) }
            if isNew { piece.packed.store(block.size) }
            return
        }
        freePackers.wait()
        defer { freePackers.signal() }
        let packer = packers.run { $0.popLast() } ?? BlockPacker()
        defer { packers.run { $0.append(packer) } }
        if try fill(piece, packer.data) { packer.pack(block.size, piece.packed) }
    }

    /// Reads the plain data of a block. Returns false when an earlier block has the same data, so this one does not have to be packed.
    private func fill(_ piece: Piece, _ data: UnsafeMutableRawPointer) throws -> Bool {
        let block = piece.block
        switch block.content {
        case .file: try piece.file!.read(piece.position, data, block.size)
        case .empty: data.initializeMemory(as: UInt8.self, repeating: 0, count: block.size)
        case .tables: layout.tables.read(block.start - layout.tables.start, block.size).withUnsafeBytes { data.copyMemory(from: $0.baseAddress!, byteCount: block.size) }
        }
        piece.digest = Sha3.hash(UnsafeRawBufferPointer(start: data, count: block.size))
        if block.canBeShared && known.contains(piece.digest) { return false }
        setChecksums(piece, data)
        return true
    }

    /// Gives a block its place behind the last one, or the place of an earlier block with the same data.
    private func place(_ piece: Piece) throws {
        var block = piece.block
        if let earlier = known.add(piece.digest, block.canBeShared) {
            layout.blocks[piece.number].shareWith(layout.blocks[earlier])
            return
        }

        let packed = piece.packed
        if let last, !block.isInAreaOf(last) { try output.fillBlock() }
        let free = packed.bytesInFront(output.position)
        try output.appendZeros(free)
        block.isMoved = free > 0
        block.offset = output.position
        block.packedSize = packed.size
        block.firstPackedSize = packed.firstSize
        block.kinds = packed.kinds
        block.checksum = piece.checksum
        block.shortChecksum = piece.shortChecksum
        try output.append(packed.bytes, offset: 0, count: packed.size)
        layout.blocks[piece.number] = block
        last = block
    }

    /// The checksums of a plain block: the one of all its data and the one of its first 64 KB. Data that is shorter than 64 KB counts for the second one
    /// as if zeros were behind it.
    private func setChecksums(_ piece: Piece, _ data: UnsafeRawPointer) {
        let size = piece.block.size
        let length = min(size, FileSystem.blockSize)
        var sum = 0
        var sums = 0
        for i in 0..<length {
            sum &+= Int(data.load(fromByteOffset: i, as: UInt8.self))
            sums &+= sum
        }
        piece.shortChecksum = (sums + sum * (FileSystem.blockSize - length)) << 25 ^ sum
        for i in length..<size {
            sum &+= Int(data.load(fromByteOffset: i, as: UInt8.self))
            sums &+= sum
        }
        piece.checksum = (sums + size) << 32 | sum & 0xFFFF_FFFF
    }

    /// A file that is opened for its first block and closed after its last one. Several threads read it at the same time.
    private final class OpenFile: @unchecked Sendable {
        let file: ImageFile
        private let onClose: (OpenFile) -> Void
        private let lock = Lock()
        private var source: RandomSource?
        private var blocks: Int

        init(_ file: ImageFile, _ onClose: @escaping (OpenFile) -> Void) {
            self.file = file
            self.onClose = onClose
            blocks = (file.size + ImageLayout.unitSize - 1) / ImageLayout.unitSize
        }

        func read(_ position: Int, _ target: UnsafeMutableRawPointer, _ count: Int) throws {
            let source = try lock.run {
                let source = try source ?? file.source.open()
                self.source = source
                return source
            }
            do {
                try source.readFully(position, target, count)
            } catch let error as EOFException {
                throw UserException(t(mark("LibProsperoPkg", "'{0}' got smaller during the build."), file.path), cause: error)
            }
            lock.run {
                blocks -= 1
                if blocks == 0 { close() }
            }
        }

        func close() {
            lock.run {
                source?.close()
                source = nil
            }
            onClose(self)
        }
    }
}
