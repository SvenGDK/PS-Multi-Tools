// From LibProsperoPkg, a library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GNU General Public License, version 3
import Foundation

/// The tables of the file system behind the files, whole blocks of 64 KB. Every folder has a block of its own, so all of them together can be larger than
/// the memory. A block is made when it is needed.
final class ImageTables {
    private static let nodeSize = 0xA8
    private static let nodesPerBlock = FileSystem.blockSize / nodeSize

    /// Place of the first entry behind "." and "..".
    private static let firstEntry = 48

    private unowned let layout: ImageLayout

    /// Place of the tables in the plain image.
    let start: Int

    // The parts behind the superblock and the nodes: the list of the root, both tables of paths, the table of the files, and one list for every folder.
    private let rootList: [ImageNode]
    private let pathTable: [UInt8]
    private let sizeTable: [UInt8]
    private let ownerTable: [UInt8]

    /// Size of each part. The part with a number belongs to the node with the same number.
    private let sizes: [Int]

    /// Number of the first block of each part, and the number of blocks as the last one.
    private let firstBlocks: [Int]

    /// Number of blocks with nodes.
    let nodeBlocks: Int

    /// Size of all tables. The number of blocks is even.
    let size: Int

    /// - Parameter owners: The number of the node of every file by its number in the order of the data, -1 for gaps.
    init(layout: ImageLayout, start: Int, owners: [Int]) {
        self.layout = layout
        self.start = start
        rootList = [layout.nodes[1], layout.nodes[2], layout.nodes[3], layout.root]
        nodeBlocks = (layout.nodes.count + Self.nodesPerBlock - 1) / Self.nodesPerBlock

        var paths = PathTable()
        for node in layout.nodes[(ImageLayout.fixedNodes + 1)...] {
            let file = node as? ImageFile
            paths.addNode(node.path, node.number, file == nil, node.isSystem, file?.id ?? 0, isEmpty: file?.size == 0)
        }
        pathTable = paths.toBytes()

        // Files in sce_sys have no size here.
        var fileSizes = PathTable()
        for case let file as ImageFile in layout.nodes[(ImageLayout.fixedNodes + layout.folders.count)...] where !file.isSystem {
            fileSizes.addSize(file.path, file.size, file.id)
        }
        sizeTable = fileSizes.toBytes()

        var ownerTable = bytes((owners.count + 1) * 4)
        ownerTable.putI32le(0, owners.count)
        for (i, owner) in owners.enumerated() { ownerTable.putI32le((i + 1) * 4, owner) }
        self.ownerTable = ownerTable

        var sizes = [Self.placeEntries(rootList, 0), pathTable.count, sizeTable.count, ownerTable.count]
        for folder in layout.folders { sizes.append(Self.placeEntries(Self.entriesOf(folder), Self.firstEntry)) }
        self.sizes = sizes

        // Each part has blocks of its own.
        var firstBlocks = [1 + nodeBlocks]
        for (i, size) in sizes.enumerated() {
            layout.nodes[i].start = start + firstBlocks[i] * FileSystem.blockSize
            firstBlocks.append(firstBlocks[i] + max(1, (size + FileSystem.blockSize - 1) / FileSystem.blockSize))
        }
        self.firstBlocks = firstBlocks
        size = (firstBlocks.last! + 1) / 2 * 2 * FileSystem.blockSize
    }

    /// Size of the list of a folder or of one of the tables.
    func sizeOf(_ node: ImageNode) -> Int { sizes[node.number] }

    /// The bytes from a place on that is a multiple of 64 KB. Several threads can read at the same time.
    func read(_ position: Int, _ count: Int) -> [UInt8] {
        var target = bytes(count)
        for done in stride(from: 0, to: count, by: FileSystem.blockSize) { writeBlock((position + done) / FileSystem.blockSize, &target, done) }
        return target
    }

    private func writeBlock(_ block: Int, _ target: inout [UInt8], _ offset: Int) {
        if block == 0 {
            writeSuperblock(&target, offset)
        } else if block <= nodeBlocks {
            let first = (block - 1) * Self.nodesPerBlock
            for i in first..<min(first + Self.nodesPerBlock, layout.nodes.count) { writeNode(layout.nodes[i], &target, offset + (i - first) * Self.nodeSize) }
        } else if block < firstBlocks.last! {
            let part = Self.firstIndex(firstBlocks.count) { firstBlocks[$0] > block } - 1
            let from = (block - firstBlocks[part]) * FileSystem.blockSize
            switch part {
            case 0: Self.writeEntries(rootList, from, &target, offset)
            case 1: Self.copy(pathTable, from, &target, offset)
            case 2: Self.copy(sizeTable, from, &target, offset)
            case 3: Self.copy(ownerTable, from, &target, offset)
            default: Self.writeFolder(layout.folders[part - ImageLayout.fixedNodes], from, &target, offset)
            }
        }
    }

    private static func copy(_ table: [UInt8], _ from: Int, _ target: inout [UInt8], _ offset: Int) {
        target.put(offset, table, from: from, count: min(FileSystem.blockSize, table.count - from))
    }

    /// The first number for which the answer is true, when it is false for all in front of it and true for all behind it.
    private static func firstIndex(_ count: Int, _ isBehind: (Int) -> Bool) -> Int {
        var low = 0
        var high = count
        while low < high {
            let middle = (low + high) / 2
            if isBehind(middle) { high = middle } else { low = middle + 1 }
        }
        return low
    }

    // MARK: Lists of folders

    /// All folders and files of a folder in the order of its list.
    private static func entriesOf(_ folder: ImageFolder) -> [ImageNode] { folder.folders as [ImageNode] + folder.files as [ImageNode] }

    /// Gives the entries their places in the list of a folder. An entry never reaches the border of a block. When it would, it moves to the next block,
    /// and the entry in front of it takes the rest of the old one. Returns the size of the list, which is a multiple of 64 KB.
    private static func placeEntries(_ entries: [ImageNode], _ start: Int) -> Int {
        var end = start
        for entry in entries {
            let size = FileSystem.entrySize(entry.name)
            let free = FileSystem.blockSize - end % FileSystem.blockSize
            if size >= free { end += free }
            entry.entryOffset = end
            end += size
        }
        return (end + FileSystem.blockSize - 1) / FileSystem.blockSize * FileSystem.blockSize
    }

    private static func writeFolder(_ folder: ImageFolder, _ from: Int, _ target: inout [UInt8], _ offset: Int) {
        if from == 0 {
            FileSystem.writeEntry(&target, offset, folder.number, FileSystem.dotEntry, ".")
            FileSystem.writeEntry(&target, offset + firstEntry / 2, (folder.parent ?? folder).number, FileSystem.dotsEntry, "..")
        }
        writeEntries(entriesOf(folder), from, &target, offset)
    }

    /// Writes the entries of one block of a list.
    private static func writeEntries(_ entries: [ImageNode], _ from: Int, _ target: inout [UInt8], _ offset: Int) {
        var i = firstIndex(entries.count) { entries[$0].entryOffset >= from }
        while i < entries.count && entries[i].entryOffset < from + FileSystem.blockSize {
            let entry = entries[i]
            let size = i + 1 < entries.count ? entries[i + 1].entryOffset - entry.entryOffset : FileSystem.entrySize(entry.name)
            let type = entry is ImageFolder ? FileSystem.folderEntry : FileSystem.fileEntry
            FileSystem.writeEntry(&target, offset + entry.entryOffset - from, entry.number, type, entry.name, size: size)
            i += 1
        }
    }

    // MARK: Nodes

    private func writeNode(_ node: ImageNode, _ target: inout [UInt8], _ offset: Int) {
        let isFixed = node.number < ImageLayout.fixedNodes
        let isRoot = node === layout.root
        let folder = node as? ImageFolder
        let file = isFixed ? nil : node as? ImageFile
        let size = file?.size ?? sizes[node.number]
        let isSystem = !isFixed && node.isSystem
        var flags = FileSystem.readOnly
        if isFixed || isSystem { flags |= FileSystem.internal }
        if let file { flags |= file.isModule ? 0x40 : 0x20 }

        // Everything below sce_sys cannot be read by others.
        let mode = (folder == nil ? 0x8000 : 0x4000) | (isSystem ? 0x168 : 0x16D)

        FileSystem.writeNode(&target, offset, mode, isFixed ? 1 : folder?.links ?? 1, flags, size, size)
        target.putI64le(offset + 0x60, node.start)
        target.putI32le(offset + 0x68, file?.id ?? -1)
        target.putI32le(offset + 0x6C, isFixed ? -1 : node.parent?.number ?? -1)
        target.putI32le(offset + 0x70, isFixed || isRoot ? -1 : node.entryOffset)
    }

    private func writeSuperblock(_ target: inout [UInt8], _ offset: Int) {
        var block = bytes(FileSystem.blockSize)
        FileSystem.writeSuperblock(&block, 0x18, layout.nodes.count, (start + size) / FileSystem.blockSize, nodeBlocks, FileSystem.readOnly)
        // Only the first block of the list of nodes is given, the others follow it.
        block.putI64le(FileSystem.listBlocks + 32, start / FileSystem.blockSize + 1)
        for i in 1..<max(1, min(nodeBlocks, 12)) { block.putI64le(FileSystem.listBlocks + i * 40 + 32, -1) }
        block.putI32le(0x368, 1)
        target.put(offset, block)
    }
}
