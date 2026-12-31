// Based on LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
import Foundation

/// Creates the DDS files of the pictures in sce_sys: icon0.dds, pic0.dds, pic1.dds and pic2.dds have the same content as the PNG files with these names. The console
/// shows the DDS files. They have one picture in the texture format BC7 without smaller copies: 148 bytes for the header, then 16 bytes for every 4 x 4 pixels.
enum DdsEncoder {
    private static let headerSize = 148

    /// Every part of the work has so many lines of blocks.
    private static let linesAtOnce = 4

    /// Size of the file for a picture.
    static func sizeOf(_ width: Int, _ height: Int) -> Int { headerSize + (width + 3) / 4 * ((height + 3) / 4) * Bc7Encoder.blockSize }

    /// The size of the picture does not have to be a multiple of 4. The pixels at the end are repeated then.
    /// - Parameter onProgress: Gets the finished part of the work, from 0 to 1.
    static func encode(_ picture: Picture, _ workers: Workers, _ operation: Operation, onProgress: (Double) throws -> Void = { _ in }) throws -> [UInt8] {
        let blocksX = (picture.width + 3) / 4
        let blocksY = (picture.height + 3) / 4
        var file = bytes(sizeOf(picture.width, picture.height))
        writeHeader(&file, picture)
        try file.withUnsafeMutableBytes { file in
            try picture.argb.withUnsafeBufferPointer { pixels in
                let source = pixels.baseAddress!
                let target = file.baseAddress! + headerSize
                let parts = stride(from: 0, to: blocksY, by: linesAtOnce).map { first in
                    workers.start {
                        let encoder = Bc7Encoder()
                        for y in first..<min(first + linesAtOnce, blocksY) {
                            try operation.throwIfCancelled()
                            for x in 0..<blocksX {
                                encoder.encode(block(source, picture.width, picture.height, x * 4, y * 4), target + (y * blocksX + x) * Bc7Encoder.blockSize)
                            }
                        }
                    }
                }
                // After an error the other parts still use the memory until they end.
                defer { for part in parts { _ = try? part.await() } }
                for (i, part) in parts.enumerated() {
                    try part.await()
                    try onProgress(Double(i + 1) / Double(parts.count))
                }
            }
        }
        return file
    }

    private static func writeHeader(_ file: inout [UInt8], _ picture: Picture) {
        file.putI32le(0x00, 0x2053_4444) // "DDS "
        file.putI32le(0x04, 124) // size of the header
        file.putI32le(0x08, 0x000A_1007) // used fields: size, pixel format, number of copies, size of the data
        file.putI32le(0x0C, picture.height)
        file.putI32le(0x10, picture.width)
        file.putI32le(0x14, file.count - headerSize)
        file.putI32le(0x1C, 1) // number of copies
        file.putI32le(0x4C, 32) // size of the pixel format
        file.putI32le(0x50, 4) // it is a name
        file.putI32le(0x54, 0x3031_5844) // "DX10"
        file.putI32le(0x6C, 0x1000) // texture
        file.putI32le(0x80, 98) // BC7
        file.putI32le(0x84, 3) // two dimensions
        file.putI32le(0x8C, 1) // number of pictures
    }

    /// The 4 x 4 pixels from a place on.
    private static func block(_ pixels: UnsafePointer<UInt32>, _ width: Int, _ height: Int, _ left: Int, _ top: Int) -> SIMD16<UInt32> {
        var block = SIMD16<UInt32>.zero
        for y in 0..<4 {
            let row = pixels + min(top + y, height - 1) * width
            for x in 0..<4 { block[y * 4 + x] = row[min(left + x, width - 1)] }
        }
        return block
    }
}
