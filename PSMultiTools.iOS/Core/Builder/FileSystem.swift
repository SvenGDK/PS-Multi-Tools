// From LibProsperoPkg, a library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GNU General Public License, version 3
// The library names LibOrbisPkg as the source of this part, Copyright (c) 2018-2020 Maxton. License: LGPL-3.0
import Foundation

/// The structures that both images have in common: superblock, the node of the list of nodes, and the entries of folders. The times of all files are zero.
enum FileSystem {
    /// Size of the blocks of both file systems.
    static let blockSize = 0x10000

    static let fileEntry = 2
    static let folderEntry = 3
    static let dotEntry = 4
    static let dotsEntry = 5

    static let readOnly = 0x10
    static let `internal` = 0x20000

    /// Place of the node of the list of nodes in a superblock.
    private static let listNode = 0x50

    /// Place of the first block of the list. It has a hash (32) and a number (8).
    static let listBlocks = listNode + 0x68

    /// Writes a superblock without the first blocks of the list of nodes.
    /// - Parameters:
    ///   - mode: 0x18 for the inner image and 0x0D for the outer one.
    ///   - blocks: Number of the block behind the image.
    ///   - nodeBlocks: Number of blocks with nodes.
    ///   - listFlags: Flags of the node of the list.
    static func writeSuperblock(_ target: inout [UInt8], _ mode: Int, _ nodes: Int, _ blocks: Int, _ nodeBlocks: Int, _ listFlags: Int) {
        target.putI64le(0x00, 2)
        target.putI64le(0x08, 20130315)
        target[0x1A] = 1 // read only
        target.putU16le(0x1C, mode)
        target.putI32le(0x20, blockSize)
        target.putI64le(0x28, 1)
        target.putI64le(0x30, nodes)
        target.putI64le(0x38, blocks)
        target.putI64le(0x40, nodeBlocks)
        writeNode(&target, listNode, 0, 1, listFlags, nodeBlocks * blockSize, nodeBlocks * blockSize)
        target.putI32le(listNode + 0x60, nodeBlocks)
    }

    /// Writes the beginning of a node. The numbers of its blocks differ between the images.
    static func writeNode(_ target: inout [UInt8], _ offset: Int, _ mode: Int, _ links: Int, _ flags: Int, _ size: Int, _ plainSize: Int) {
        target.putU16le(offset, mode)
        target.putU16le(offset + 0x02, links)
        target.putI32le(offset + 0x04, flags)
        target.putI64le(offset + 0x08, size)
        target.putI64le(offset + 0x10, plainSize)
    }

    /// Size of the entry of a name in the list of a folder.
    static func entrySize(_ name: String) -> Int { (name.utf8.count + 17 + 7) & ~7 }

    /// Writes an entry. `size` is larger than needed when the next entry is in the next block.
    static func writeEntry(_ target: inout [UInt8], _ offset: Int, _ node: Int, _ type: Int, _ name: String, size: Int? = nil) {
        let text = bytesOf(name)
        target.putI32le(offset, node)
        target.putI32le(offset + 0x04, type)
        target.putI32le(offset + 0x08, text.count)
        target.putI32le(offset + 0x0C, size ?? entrySize(name))
        target.put(offset + 0x10, text)
    }

    /// Names have one byte for every character. All others than ASCII become a question mark.
    static func bytesOf(_ text: String) -> [UInt8] { text.unicodeScalars.map { $0.isASCII ? UInt8($0.value) : 63 } }
}
