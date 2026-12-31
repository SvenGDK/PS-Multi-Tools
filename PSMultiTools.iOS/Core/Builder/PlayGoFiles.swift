// From LibProsperoPkg, a library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GNU General Public License, version 3
import Foundation

/// Makes the PlayGo files of a package and has the library right.sprx, which is the same in every package.
///
/// playgo-chunk.dat of an application has one chunk with two parts: the files, and the tables of the file system. Only the content ID and the two sizes differ
/// between packages. Add-ons have no labels, and a package without data has only one part.
enum PlayGoFiles {
    /// The library that every application gets.
    static func rightSprx() throws -> [UInt8] { try BuilderFiles.read("right.sprx") }

    /// Makes playgo-chunk.dat with one chunk and one scenario.
    /// - Parameters:
    ///   - parts: The sizes of the parts of the chunk. Together they are everything in front of the container.
    ///   - hasLabels: False for add-ons, which have no names for the chunk and the scenario.
    static func createChunks(_ contentId: String, _ parts: [Int], _ hasLabels: Bool) -> [UInt8] {
        let chunkLabel = hasLabels ? "Chunk #0" : ""
        let scenarioLabel = hasLabels ? "Scenario #0" : ""
        let chunk = 0x100
        let numbers = 0x120
        let chunkLabels = 0x130
        let sizes = 0x140
        let groups = sizes + parts.count * 16
        let scenario = groups + 0x20
        let scenarioLabels = groups + 0x30

        var data = bytes(scenarioLabels + 0x10)
        put(&data, 0x00, "plgx")
        data.putU16le(0x04, 0x1000) // version
        data.putU16le(0x08, 1) // number of images
        data.putU16le(0x0A, 1) // number of chunks
        data.putU16le(0x0E, 1) // number of scenarios
        data.putI32le(0x10, data.count)
        data.putU16le(0x16, 1)
        data[0x1E] = 0x85
        data[0x20] = UInt8(parts.count)
        data[0x24] = 1
        data[0x30] = 0x11
        data.putI64le(0x38, -1)
        put(&data, 0x40, contentId)

        // Place and size of every section.
        let sections = [
            (chunk, 0x20), (numbers, parts.count * 4), (chunkLabels, chunkLabel.utf8.count + 1), (sizes, parts.count * 16), (groups, 0x20), (scenario, 2),
            (scenarioLabels, scenarioLabel.utf8.count + 1),
        ]
        for (i, section) in sections.enumerated() {
            data.putI32le(0xC0 + i * 8, section.0)
            data.putI32le(0xC4 + i * 8, section.1)
        }

        data[chunk] = 0x80
        data[chunk + 0x02] = 3
        data[chunk + 0x04] = UInt8(parts.count)
        data[chunk + 0x08] = 0x11
        data.putI64le(chunk + 0x10, -1) // all languages
        put(&data, chunkLabels, chunkLabel)
        var place = 0
        for (i, size) in parts.enumerated() {
            data.putI32le(numbers + i * 4, i)
            data.putI64le(sizes + i * 16, place)
            data.putI64le(sizes + i * 16 + 8, size)
            place += size
        }
        data.putI64le(groups, 0x21)
        data[groups + 0x14] = 1
        data[groups + 0x16] = 1
        put(&data, scenarioLabels, scenarioLabel)
        return data
    }

    /// Makes playgo-ficm.dat, the chunk of every file: a header and two bytes for each file. All files are in chunk 0.
    static func createFileChunks(_ files: Int) -> [UInt8] {
        var data = bytes(16 + files * 2)
        data.putI32le(0x00, 1)
        data.putI32le(0x08, 16)
        data.putI32le(0x0C, files * 2)
        return data
    }

    /// Makes playgo-hash-table.dat, the sorted hashes of the paths of all files. They are the same as in the tables of the image.
    static func createHashTable(_ paths: [String]) -> [UInt8] {
        let hashes = paths.map(PathTable.hash).sorted()
        let header = 0x38
        var data = bytes(header + hashes.count * 8)
        data.putI32le(0x00, 1)
        data.putI32le(0x04, 0x0800_0000)
        data.putI32le(0x08, header)
        data.putI32le(0x0C, hashes.count * 8)
        data.putI32le(0x18, PathTable.magic)
        data.putI32le(0x24, hashes.count)
        PathTable.writeSeed(&data, 0x28)
        for (i, hash) in hashes.enumerated() { data.putI64le(header + i * 8, Int(bitPattern: UInt(hash))) }
        return data
    }

    private static func put(_ data: inout [UInt8], _ place: Int, _ text: String) { data.put(place, FileSystem.bytesOf(text)) }
}
