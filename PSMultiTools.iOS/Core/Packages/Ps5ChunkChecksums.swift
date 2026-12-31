// Comes from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
import Foundation

/// The file with a CRC-32C for every 64 KiB of a package: app.crc of a disc backup and playgo-chunk.crc of a package.
enum Ps5ChunkChecksums {
    static let chunkSize = 0x10000
    private static let chunksAtOnce = 64

    static func parse(_ data: [UInt8]) throws -> [Int] {
        if data.count % 4 != 0 { throw FormatException(t(mark("LibProsperoPkg", "The file with the checksums is damaged. Its size is not a multiple of 4."))) }
        return stride(from: 0, to: data.count, by: 4).map { data.u32le($0) }
    }

    /// Compares a package with its checksums and copies it on the way. Chunks that are missing are damaged.
    /// - Parameters:
    ///   - output: Gets everything in front of the first damaged chunk, or nil.
    ///   - damaged: Gets the numbers of the damaged chunks in their order. It may end the work with an error.
    static func compare(_ source: RandomSource, _ checksums: [Int], _ output: ByteOutput?, _ operation: Operation, _ damaged: (Int) throws -> Void) throws {
        var data = bytes(chunksAtOnce * chunkSize)
        var copy = output
        for first in stride(from: 0, to: checksums.count, by: chunksAtOnce) {
            let count = min(chunksAtOnce, checksums.count - first)
            let start = first * chunkSize
            let size = min(max(0, source.size - start), count * chunkSize)
            try source.readFully(start, &data, offset: 0, count: size)
            let isRight = compareAll(count) { i in
                let part = i * chunkSize..<max(i * chunkSize, min(size, (i + 1) * chunkSize))
                return !part.isEmpty && data.withUnsafeBytes { Crc32C.of(UnsafeRawBufferPointer(rebasing: $0[part])) } == checksums[first + i]
            }
            let right = isRight.firstIndex(of: false) ?? count
            try copy?.write(data, 0, min(right * chunkSize, size))
            if right < count { copy = nil }
            for i in right..<count where !isRight[i] { try damaged(first + i) }
            try operation.report(start + size, source.size)
        }
    }

    /// Checks several blocks on all cores.
    static func compareAll(_ count: Int, _ isRight: (Int) -> Bool) -> [Bool] {
        [Bool](unsafeUninitializedCapacity: count) { results, filled in
            let place = results.baseAddress
            DispatchQueue.concurrentPerform(iterations: count) { place?.advanced(by: $0).initialize(to: isRight($0)) }
            filled = count
        }
    }
}
