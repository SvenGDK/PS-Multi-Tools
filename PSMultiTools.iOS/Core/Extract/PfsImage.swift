// The file system of PS4 and PS5 packages.
//
// Based on LibOrbisPkg, Copyright (c) 2018-2020 Maxton. License: LGPL-3.0
// Based on LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GPL-3.0
import Foundation

/// The first bytes of an image. They tell where its nodes are and whether it is encrypted.
struct PfsSuperblock {
    static let ps4 = 1
    static let ps5 = 2

    /// Place and size of the seed in the superblock.
    static let seedPlace = 0x370
    static let seedSize = 16
    private static let magic = 20_130_315

    let isPs4: Bool
    let isSigned: Bool
    let isEncrypted: Bool
    let hasLargeNumbers: Bool
    let blockSize: Int
    let nodeCount: Int
    let nodeBlocks: Int

    /// Blocks between the superblock and the nodes. They have the signatures of the nodes.
    let listBlocks: Int

    /// The bytes that the keys of the image are made of.
    let seed: [UInt8]

    private init(_ head: [UInt8]) {
        let mode = head.u16le(0x1C)
        isPs4 = head.i64le(0) == Self.ps4
        isSigned = mode & 1 != 0
        isEncrypted = mode & 4 != 0
        hasLargeNumbers = mode & 2 != 0
        blockSize = head.u32le(0x20)
        nodeCount = head.i64le(0x30)
        nodeBlocks = head.i64le(0x40)
        listBlocks = (0..<5).filter { head.i32le(0x50 + 0x248 + $0 * 40 + 32) > 0 }.count
        seed = head.part(Self.seedPlace, Self.seedSize)
    }

    /// Fails when there is no superblock of this version at the place.
    static func read(_ image: RandomSource, _ place: Int, _ version: Int) throws -> PfsSuperblock {
        var head = bytes(0x400)
        try image.readPadded(place, &head)
        if head.i64le(0) != version || head.i64le(8) != magic { throw DamagedImageException(t(mark("LibProsperoPkg", "This is not a PFS image."))) }
        return PfsSuperblock(head)
    }
}

/// What the nodes of an image tell about the place of the files.
enum PfsLayout {
    /// The numbers of all blocks.
    case blocks

    /// The number of the first block. The next ones always follow it, whatever the lists in the image say.
    case firstBlock

    /// The place in bytes.
    case places
}

/// A file of an image.
struct PfsFile {
    /// Path below the root of the application, for example "data/level.bin".
    let path: String

    /// Bytes that the image holds for it.
    let size: Int

    /// Size after decompression, when the file is compressed on its own.
    let plainSize: Int
    let isCompressed: Bool

    /// Place of its first byte in the image.
    let start: Int
    fileprivate let blocks: [Int32]?
    fileprivate let blockSize: Int

    var name: String { path.substringAfterLast("/") }

    /// Size of the file after it was extracted.
    var contentSize: Int { isCompressed ? plainSize : size }

    /// The bytes as they are in the image.
    func open(_ image: RandomSource, size: Int? = nil) -> RandomSource {
        let size = size ?? self.size
        guard let blocks else { return ImageRange(image: image, start: start, size: size) }
        return ImageBlocks(image: image, numbers: blocks, blockSize: blockSize, size: size)
    }
}

/// The files and folders of an image.
struct PfsImage {
    /// The files of the application: first the ones of a folder, then the ones of the folders in it.
    let files: [PfsFile]

    /// All folders below the root of the application.
    let folders: [String]

    /// The folders without files and other folders.
    let emptyFolders: [String]

    /// More nodes than any game has, so a damaged number does not take all the memory.
    private static let mostNodes = 1 << 22

    /// A file by its path.
    func file(_ path: String) -> PfsFile? { files.first { $0.path == path } }

    /// Reads the nodes and folders of an image that is not encrypted, or not any more.
    /// - Parameter place: Place of the superblock. It is 0 for most images, but it can also be behind the files.
    static func read(_ image: RandomSource, _ superblock: PfsSuperblock, _ operation: Operation, place: Int = 0, layout: PfsLayout = .blocks) throws -> PfsImage {
        let size = superblock.blockSize
        let isFine = size >= 0x1000 && size <= 0x100_0000 && size & (size - 1) == 0 && superblock.nodeCount >= 1 && superblock.nodeCount <= mostNodes
        if !isFine || layout != .places && (superblock.nodeCount - 1) / (size / Reader.nodeSizeOf(superblock, layout)) >= superblock.nodeBlocks {
            throw DamagedImageException(t(mark("LibProsperoPkg", "The superblock of the image is damaged.")))
        }
        let reader = Reader(image, superblock, layout)
        try reader.readNodes(place)

        // The root of the image has the tables of the file system and the root of the application.
        guard let root = try reader.readFolder(Folder(node: 0, path: "", level: 0), true).first(where: { $0.path == "uroot/" }) else {
            throw DamagedImageException(t(mark("LibProsperoPkg", "The image has no root folder.")))
        }
        var folders: [String] = []
        var waiting = [Folder(node: root.node, path: "", level: 1)]
        while let folder = waiting.popLast() {
            try operation.throwIfCancelled()
            if !folder.path.isEmpty { folders.append(String(folder.path.dropLast())) }
            waiting.append(contentsOf: try reader.readFolder(folder, false).reversed())
        }
        return PfsImage(files: reader.files, folders: folders, emptyFolders: reader.emptyFolders)
    }
}

/// A folder that has to be read. Its path ends with "/".
private struct Folder {
    let node: Int
    let path: String
    let level: Int
}

/// Reads the nodes and folders.
private final class Reader {
    private static let file = 2
    private static let folder = 3

    // Sizes of a node. Signed images have larger ones.
    private static let nodeSize = 0xA8
    private static let signedNodeSize = 0x2C8
    private static let largeNodeSize = 0x310

    /// An entry of a folder has 16 bytes and its name.
    private static let entrySize = 16
    private static let direct = 12
    private static let signature = 32
    private static let listEntry = signature + 4

    /// Folders of a damaged image can be endless.
    private static let mostLevels = 250

    private struct Node {
        let flags: Int
        let size: Int
        let plainSize: Int
        let blockCount: Int
        /// Place in bytes.
        let start: Int
        var isVisited = false
    }

    private let image: RandomSource
    private let superblock: PfsSuperblock
    private let layout: PfsLayout
    private let blockSize: Int
    private var block: [UInt8]
    private var nodes: [Node] = []

    /// The numbers of the first 12 blocks and of two lists, for files whose blocks may not follow each other.
    private var lists: [Int: [Int32]] = [:]

    private(set) var files: [PfsFile] = []
    private(set) var emptyFolders: [String] = []

    init(_ image: RandomSource, _ superblock: PfsSuperblock, _ layout: PfsLayout) {
        self.image = image
        self.superblock = superblock
        self.layout = layout
        blockSize = superblock.blockSize
        block = bytes(blockSize)
    }

    static func nodeSizeOf(_ superblock: PfsSuperblock, _ layout: PfsLayout) -> Int {
        layout == .places || !superblock.isSigned ? nodeSize : superblock.hasLargeNumbers ? largeNodeSize : signedNodeSize
    }

    /// Reads all nodes. They are behind the superblock.
    func readNodes(_ place: Int) throws {
        let nodeSize = Self.nodeSizeOf(superblock, layout)
        let perBlock = blockSize / nodeSize
        let count = superblock.nodeCount
        var position = place + blockSize * (1 + (layout == .places ? 0 : superblock.listBlocks))
        // A damaged number does not take the memory for nodes that the image does not have.
        if (count - 1) / perBlock * blockSize >= image.size - position { throw EOFException() }
        nodes.reserveCapacity(count)
        while nodes.count < count {
            try image.readPadded(position, &block)
            for i in 0..<min(perBlock, count - nodes.count) { readNode(i * nodeSize, nodeSize) }
            position += blockSize
        }
    }

    private func readNode(_ at: Int, _ nodeSize: Int) {
        let flags = block.i32le(at + 4)
        let size = block.i64le(at + 8)
        let plainSize = block.i64le(at + 0x10)
        if layout == .places {
            // Large numbers get negative here, and no folder has a negative count.
            nodes.append(Node(flags: flags, size: size, plainSize: plainSize, blockCount: (size &+ (blockSize - 1)) / blockSize, start: block.i64le(at + 0x60)))
            return
        }
        let blockCount = block.u32le(at + 0x60)
        // Signed nodes have a signature with 32 bytes in front of every number. The large ones use 64 bits for a number.
        let first: Int
        let step: Int
        switch nodeSize {
        case Self.nodeSize: (first, step) = (at + 0x64, 4)
        case Self.signedNodeSize: (first, step) = (at + 0x64 + Self.signature, Self.signature + 4)
        default: (first, step) = (at + 0x68 + Self.signature, Self.signature + 8)
        }
        if layout == .blocks && blockCount > 1 && block.i32le(first + step) != -1 && (superblock.isSigned || superblock.isPs4) {
            lists[nodes.count] = (0..<Self.direct + 2).map { Int32(block.i32le(first + $0 * step)) }
        }
        nodes.append(Node(flags: flags, size: size, plainSize: plainSize, blockCount: blockCount, start: block.i32le(first) * blockSize))
    }

    /// Adds the files of a folder to ``files`` and returns the folders in it.
    func readFolder(_ folder: Folder, _ isTable: Bool) throws -> [Folder] {
        let node = try nodeOf(folder.node)
        let most = image.size / blockSize
        // Folders with places can have no content at all. The first block of all images is the superblock.
        let isInside = layout == .places
            ? node.start >= 0 && node.blockCount >= 0 && node.blockCount <= most
            : node.start >= blockSize && node.blockCount >= 1 && node.blockCount <= most + 1 - node.start / blockSize
        if !isInside || folder.level > Self.mostLevels || node.isVisited {
            throw DamagedImageException(t(mark("LibProsperoPkg", "The image is damaged. The folder with the node {0} cannot be read."), folder.node))
        }
        nodes[folder.node].isVisited = true
        var inside: [Folder] = []
        let filesBefore = files.count
        for i in 0..<node.blockCount {
            try image.readPadded(node.start &+ i * blockSize, &block)
            var at = 0
            while blockSize - at > Self.entrySize {
                let size = block.i32le(at + 12)
                if size <= Self.entrySize { break }
                let type = block.i32le(at + 4)
                if type == Self.folder || type == Self.file && !isTable {
                    let child = block.u32le(at)
                    let name = block.zeroTerminated(at + Self.entrySize, min(max(block.i32le(at + 8), 0), blockSize - at - Self.entrySize))
                    if name.allSatisfy({ $0 == "/" || $0 == "\\" }) { throw damaged() }
                    let path = folder.path + name
                    if type == Self.folder { inside.append(Folder(node: child, path: path + "/", level: folder.level + 1)) } else { files.append(try fileOf(child, path)) }
                }
                at += min(size, blockSize - at)
            }
        }
        if inside.isEmpty && files.count == filesBefore && !folder.path.isEmpty { emptyFolders.append(String(folder.path.dropLast())) }
        return inside
    }

    private func nodeOf(_ number: Int) throws -> Node {
        if number >= nodes.count { throw DamagedImageException(t(mark("LibProsperoPkg", "The image is damaged. It has no node {0}."), number)) }
        return nodes[number]
    }

    private func fileOf(_ number: Int, _ path: String) throws -> PfsFile {
        let node = try nodeOf(number)
        let isCompressed = layout != .places && node.flags & 1 != 0
        if node.size < 0 || isCompressed && node.plainSize < 0 { throw damaged() }
        let blocks = try lists[number].flatMap { try readBlocks($0, node.blockCount) }
        return PfsFile(path: path, size: node.size, plainSize: node.plainSize, isCompressed: isCompressed, start: node.start, blocks: blocks, blockSize: blockSize)
    }

    /// The numbers of the blocks of a file, or nil when they follow each other. The first 12 numbers are in the node, the next ones in a list, and the rest in a
    /// list of lists. Each number is behind a signature with 32 bytes.
    private func readBlocks(_ list: [Int32], _ count: Int) throws -> [Int32]? {
        let perList = blockSize / Self.listEntry
        // Lists without signatures are not known. An image with them is damaged, like a file with more blocks than there are.
        if !superblock.isSigned || count > image.size / blockSize + 1 || count > Self.direct + perList + perList * perList { throw damaged() }
        var numbers = Array(list.prefix(min(Self.direct, count)))
        numbers.reserveCapacity(count)
        if numbers.count < count { try readList(list[Self.direct], count, &numbers) }
        if numbers.count < count {
            var outer = bytes(blockSize)
            try image.readPadded(Int(list[Self.direct + 1]) * blockSize, &outer)
            var at = Self.signature
            while numbers.count < count {
                try readList(Int32(outer.i32le(at)), count, &numbers)
                at += Self.listEntry
            }
        }
        return (1..<numbers.count).allSatisfy { Int(numbers[$0]) == Int(numbers[$0 - 1]) + 1 } ? nil : numbers
    }

    private func readList(_ place: Int32, _ count: Int, _ numbers: inout [Int32]) throws {
        var entries = bytes(blockSize)
        try image.readPadded(Int(place) * blockSize, &entries)
        for i in 0..<min(blockSize / Self.listEntry, count - numbers.count) { numbers.append(Int32(entries.i32le(i * Self.listEntry + Self.signature))) }
    }

    private func damaged() -> DamagedImageException { DamagedImageException(t(mark("LibProsperoPkg", "The file system of the package is damaged."))) }
}
