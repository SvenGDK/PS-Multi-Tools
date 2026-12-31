// From LibProsperoPkg, a library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GNU General Public License, version 3
import Foundation

/// The tables of the outer file system. It has two files, the packed inner image and the table of its blocks, and keeps a hash of every block of 64 KB.
///
/// Order of the blocks: both files, superblock, nodes, list of the root, table of paths, lists of further blocks, list of the folder with the files.
///
/// A node has room for the hashes and numbers of 12 blocks. The next 1,820 are in a list of their own, all others in lists that are found through one more
/// list:
///
///     node     12 blocks, list, list of lists
///     list     1,820 entries of 36 bytes: hash (32) and number (4) of a block
final class OuterTables {
    /// A list with the hashes and numbers of blocks. The list of lists names other lists, which follow it.
    private struct BlockList {
        let first: Int
        let count: Int
        let namesLists: Bool
    }

    /// kstuff only accepts an image with this seed, and it is never encrypted.
    static let plainImageSeed = "PPRPLAIN-NOAUTH!"

    static let imageName = "pfs_image.dat"
    private static let pathTableName = "inode_flat_path_table"
    private static let folderName = "uroot"

    private static let entrySize = Sha3.size + 4
    private static let entriesPerList = FileSystem.blockSize / entrySize
    private static let directBlocks = 12

    /// The largest file a node can describe.
    static let mostBlocks = directBlocks + entriesPerList + entriesPerList * entriesPerList

    private static let rootNode = 0
    private static let pathTableNode = 1
    private static let folderNode = 2
    private static let imageNode = 3
    private static let tableNode = 4
    private static let nodeCount = 5
    private static let nodeSize = 0x2C8

    /// Place of the first block in a node.
    private static let firstBlock = 0x64

    /// Place of the hash in the superblock.
    private static let seal = 0x380

    private static let folderMode = 0x416D
    private static let fileMode = 0x816D
    private static let internalFlags = 0x2000C
    private static let folderFlags = 0x000C
    private static let fileFlags = 0x000D

    private let output: ImageOutput
    private let imageBlocks: Int
    private let imageSize: Int
    private let plainSize: Int
    private let tableSize: Int
    private let superblock: Int
    private let firstList: Int
    private var lists: [BlockList] = []

    /// - Parameters:
    ///   - output: Has both files, and gets the tables.
    ///   - imageBlocks: Number of blocks of the packed inner image.
    ///   - imageSize: Size of the packed inner image.
    ///   - plainSize: Size of the plain inner image.
    ///   - tableSize: Size of the table with the blocks of the image.
    init(output: ImageOutput, imageBlocks: Int, imageSize: Int, plainSize: Int, tableSize: Int) {
        self.output = output
        self.imageBlocks = imageBlocks
        self.imageSize = imageSize
        self.plainSize = plainSize
        self.tableSize = tableSize
        superblock = output.checksums.count
        firstList = superblock + 4
    }

    /// Writes all blocks behind both files. The first one is the superblock. Returns its own hash, which is a part of it.
    func write() throws -> [UInt8] {
        var nodes = bytes(FileSystem.blockSize)
        writeFile(&nodes, Self.imageNode, 0, imageBlocks, imageSize, plainSize)
        writeFile(&nodes, Self.tableNode, imageBlocks, superblock - imageBlocks, tableSize, tableSize)

        let rootList = Self.listOf([
            (Self.pathTableNode, FileSystem.fileEntry, Self.pathTableName),
            (Self.folderNode, FileSystem.folderEntry, Self.folderName),
        ])
        let folderList = Self.listOf([
            (Self.folderNode, FileSystem.dotEntry, "."),
            (Self.folderNode, FileSystem.dotsEntry, ".."),
            (Self.imageNode, FileSystem.fileEntry, Self.imageName),
            (Self.tableNode, FileSystem.fileEntry, BlockTableWriter.fileName),
        ])
        var paths = PathTable()
        paths.addNode(Self.imageName, Self.imageNode, false, false, 0)
        paths.addNode(BlockTableWriter.fileName, Self.tableNode, false, false, 1)
        let pathTable = paths.toBytes()
        var pathBlock = bytes(FileSystem.blockSize)
        pathBlock.put(0, pathTable)

        // The lists of blocks are between the table of paths and the list of the folder.
        let folder = firstList + lists.count
        Self.writeSmall(&nodes, Self.rootNode, Self.folderMode, 1, Self.internalFlags, FileSystem.blockSize, rootList, superblock + 2)
        Self.writeSmall(&nodes, Self.pathTableNode, Self.fileMode, 1, Self.internalFlags, pathTable.count, pathBlock, superblock + 3)
        Self.writeSmall(&nodes, Self.folderNode, Self.folderMode, 3, Self.folderFlags, FileSystem.blockSize, folderList, folder)

        let first = createSuperblock(nodes, folder + 1)
        try output.append(first)
        try output.append(nodes)
        try output.append(rootList)
        try output.append(pathBlock)
        for list in lists { try output.append(blockOf(list)) }
        try output.append(folderList)
        try output.finish()
        return first.part(Self.seal, Sha3.size)
    }

    private func blockOf(_ list: BlockList) -> [UInt8] {
        var block = bytes(FileSystem.blockSize)
        for i in 0..<list.count {
            let number = list.first + i
            if list.namesLists { block.put(i * Self.entrySize, Sha3.hash(blockOf(lists[number]))) } else { output.digests.copyTo(number, &block, i * Self.entrySize) }
            block.putI32le(i * Self.entrySize + Sha3.size, list.namesLists ? firstList + number : number)
        }
        return block
    }

    /// A list of a folder: number of the node, kind and name of each entry.
    private static func listOf(_ entries: [(node: Int, type: Int, name: String)]) -> [UInt8] {
        var block = bytes(FileSystem.blockSize)
        var at = 0
        for entry in entries {
            FileSystem.writeEntry(&block, at, entry.node, entry.type, entry.name)
            at += FileSystem.entrySize(entry.name)
        }
        return block
    }

    private static func writeNode(_ target: inout [UInt8], _ node: Int, _ mode: Int, _ links: Int, _ flags: Int, _ size: Int, _ plainSize: Int, _ blocks: Int) {
        FileSystem.writeNode(&target, node * nodeSize, mode, links, flags, size, plainSize)
        target.putI32le(node * nodeSize + 0x60, blocks)
    }

    /// Names a block in a node. The places behind the direct ones are for the lists.
    private static func nameBlock(_ target: inout [UInt8], _ node: Int, _ place: Int, _ digest: [UInt8], _ block: Int) {
        let entry = node * nodeSize + firstBlock + place * entrySize
        target.put(entry, digest)
        target.putI32le(entry + Sha3.size, block)
    }

    /// Writes the node of something that has only one block.
    private static func writeSmall(
        _ target: inout [UInt8], _ node: Int, _ mode: Int, _ links: Int, _ flags: Int, _ size: Int, _ block: [UInt8], _ number: Int
    ) {
        writeNode(&target, node, mode, links, flags, size, size, 1)
        nameBlock(&target, node, 0, Sha3.hash(block), number)
    }

    /// Names all blocks of a file in its node and in as many lists as needed.
    private func writeFile(_ target: inout [UInt8], _ node: Int, _ first: Int, _ count: Int, _ size: Int, _ plainSize: Int) {
        Self.writeNode(&target, node, Self.fileMode, 1, Self.fileFlags, size, plainSize, count)
        for i in 0..<min(count, Self.directBlocks) { Self.nameBlock(&target, node, i, output.digests[first + i], first + i) }

        var next = first + Self.directBlocks
        let end = first + count
        if next >= end { return }
        let direct = lists.count
        lists.append(BlockList(first: next, count: min(Self.entriesPerList, end - next), namesLists: false))
        Self.nameBlock(&target, node, Self.directBlocks, Sha3.hash(blockOf(lists[direct])), firstList + direct)
        next += Self.entriesPerList
        if next >= end { return }

        // The list of lists is in front of the lists it names.
        let number = lists.count
        lists.append(BlockList(first: number + 1, count: (end - next + Self.entriesPerList - 1) / Self.entriesPerList, namesLists: true))
        while next < end {
            lists.append(BlockList(first: next, count: min(Self.entriesPerList, end - next), namesLists: false))
            next += Self.entriesPerList
        }
        Self.nameBlock(&target, node, Self.directBlocks + 1, Sha3.hash(blockOf(lists[number])), firstList + number)
    }

    /// The hash of the superblock covers its first 0x5A0 bytes. The place of the hash itself counts as zeros.
    private func createSuperblock(_ nodes: [UInt8], _ blocks: Int) -> [UInt8] {
        var block = bytes(FileSystem.blockSize)
        FileSystem.writeSuperblock(&block, 0x0D, Self.nodeCount, blocks, 1, 0)
        block.put(FileSystem.listBlocks, Sha3.hash(nodes))
        block.putI64le(FileSystem.listBlocks + Sha3.size, superblock + 1)
        block.putI32le(0x36C, 1)
        block.put(0x370, Array(Self.plainImageSeed.utf8))
        block.put(Self.seal, Sha3.hash(block, offset: 0, count: 0x5A0))
        return block
    }
}
