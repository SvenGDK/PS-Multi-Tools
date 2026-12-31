// From LibProsperoPkg, a library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GNU General Public License, version 3
import Foundation

/// Builds the first block of a debug package. A package has four parts:
///
///     first block     64 KB with the places, sizes and hashes of the other parts (little-endian)
///     image           the outer file system with the packed inner image
///     container       param.json, pictures, PlayGo data and all hashes (big-endian)
///     installation    ZIP archive with a description of the package and the checksums of its blocks
///
///     0x10, 0x18   place and size of the image
///     0x20, 0x28   place and size of the superblock of the outer file system
///     0x30         SHA3-256 of the superblock, again at 0x70 and 0xD0
///     0x50, 0x60   place of the superblock in the plain inner image, in blocks of the size at 0x60
///     0x58         place of the container
///     0x90         number of blocks of the packed inner image
///     0x94         number of entries in the block table: files with content, gaps, empty area, tables
///     0x98         the same with the files without content
///     0x9C         content version, "01.002.003" is 0x01002003
///     0xA0         size of the packed inner image in whole blocks
///     0xA8, 0xB0   size and SHA3-256 of the block table
///     0xF0         number of files outside of sce_sys
///     0xF4         number of gaps between small files
///     0xF8         number of parts of the PlayGo chunk
///     0xFC         number of files without content
enum FirstBlock {
    static let size = FileSystem.blockSize

    /// - Parameter contentVersion: Content version as four bytes, see above.
    static func create(_ layout: ImageLayout, _ image: ImageResult, _ contentVersion: Int) -> [UInt8] {
        var block = bytes(size)
        block.putI32le(0x00, 0x4849_467F) // 0x7F and "FIH"
        block[0x04] = 1
        block.putU16le(0x06, 3) // version of the format
        block.putI32le(0x08, 1)
        block.putI64le(0x10, size)
        block.putI64le(0x18, image.size)
        block.putI64le(0x20, (image.superblock + 1) * size)
        block.putI64le(0x28, size)
        block.putI64le(0x50, layout.tables.start / size)
        block.putI64le(0x58, size + image.size)
        block.putI64le(0x60, size)
        block.putI64le(0x68, 0x8000_0000_0000)
        for place in [0x30, 0x70, 0xD0] { image.digests.copyTo(image.superblock, &block, place) }

        let starts = layout.starts.count - 1
        block.putI32le(0x90, image.packedBlocks)
        block.putI32le(0x94, starts)
        block.putI32le(0x98, starts + layout.emptyFiles.count)
        block.putI32le(0x9C, contentVersion)
        block.putI64le(0xA0, image.packedBlocks * size)
        block.putI64le(0xA8, image.blockTable.count)
        block.put(0xB0, Sha3.hash(image.blockTable))

        block.putI32le(0xF0, (layout.data + layout.emptyFiles).reduce(0) { $1.isSystem ? $0 : $0 + 1 })
        block.putI32le(0xF4, layout.gaps)
        block.putI32le(0xF8, image.parts.count)
        block.putI32le(0xFC, layout.emptyFiles.count)
        return block
    }
}
