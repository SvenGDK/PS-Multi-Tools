// Based on LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GPL-3.0
import Foundation

/// The inner image of a PS5 package that has a block table. It begins with the packed files, and the tables of its file system are packed at its end. Several
/// threads can read at the same time.
final class InnerImage {
    /// A block cannot be read. The message says why, nil for a wrong place in the table.
    private struct BlockException: Error {
        var message: String?
        var cause: Error?
    }

    /// The bytes of the image without compression. The gaps between the files cannot be read.
    private final class Plain: RandomSource {
        /// Extraction reads whole blocks. The cache is for the tables of the file system and for the start of a file.
        private static let cachedBlocks = 4

        private let image: RandomSource
        private let table: BlockTable
        private let blocks: KrakenBlocks
        private let cache = BlockCache(places: Plain.cachedBlocks, blockSize: KrakenDecoder.blockSize)
        let size: Int

        init(_ image: RandomSource, _ table: BlockTable, _ works: Pool<KrakenWork>) {
            self.image = image
            self.table = table
            blocks = KrakenBlocks(source: image, works: works)
            size = table.imageSize
        }

        func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
            if position >= size { return -1 }
            if position < 0 { throw EOFException() }
            let wanted = min(count, size - position)
            var number = table.find(position)
            var done = 0
            while done < wanted {
                let inside = number < table.count ? position + done - table.start(number) : -1
                if inside < 0 { throw EOFException() }
                let blockSize = table.size(number)
                let part = min(blockSize - inside, wanted - done)
                if part == blockSize { try readBlock(number, buffer + done) } else { try cache.copy(number, inside, buffer + done, part) { try readBlock($0, $1) } }
                done += part
                number += 1
            }
            return wanted
        }

        private func readBlock(_ number: Int, _ target: UnsafeMutableRawPointer) throws {
            let place = table.place(number)
            let packedSize = table.packedSize(number)
            let firstSize = table.firstPackedSize(number)
            let size = table.size(number)
            let pattern = table.pattern(number)
            if packedSize > image.size - place { throw BlockException() }
            let result: KrakenResult?
            do {
                // The file system has no difference literals. A wrong guess would be noticed when it is read.
                result = table.isOld
                    ? try blocks.readOld(place, packedSize, firstSize, table.start(number) >= table.tablesStart, target, size, pattern)
                    : try blocks.read(place, packedSize, firstSize, table.flags(number), target, size, pattern: pattern)
            } catch let error as DamagedImageException {
                throw BlockException(message: error.message, cause: error)
            }
            guard let result else { throw UnreadableFileException() }
            if result != .success { throw BlockException(message: t(mark("LibProsperoPkg", "A packed block is damaged."))) }
        }
    }

    /// A file of the image. Its errors have its name.
    private final class Content: RandomSource {
        private let part: ImageRange
        private let path: String

        init(_ plain: Plain, _ file: PfsFile) {
            part = ImageRange(image: plain, start: file.start, size: file.size)
            path = file.path
        }

        var size: Int { part.size }

        func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
            do {
                return try part.read(position, buffer, count)
            } catch let error as BlockException {
                let name = "'\(path)'"
                let message = error.message.map { t(mark("LibProsperoPkg", "{0} is damaged. {1}"), name, $0) }
                    ?? t(mark("LibProsperoPkg", "{0} is damaged. The block table points outside of the image."), name)
                throw DamagedImageException(message, cause: error)
            }
        }
    }

    private let table: BlockTable
    private let plain: Plain

    /// All files and folders. The sizes and places are the ones of the image without compression.
    let tree: PfsImage

    /// - Parameter image: The packed image.
    init(image: RandomSource, table: BlockTable, works: Pool<KrakenWork>, operation: Operation) throws {
        self.table = table
        let plain = Plain(image, table, works)
        self.plain = plain
        do {
            tree = try PfsImage.read(plain, PfsSuperblock.read(plain, table.tablesStart, PfsSuperblock.ps5), operation, place: table.tablesStart, layout: .places)
        } catch let error as BlockException {
            let reason = error.message ?? t(mark("LibProsperoPkg", "The package is damaged or not complete."))
            throw DamagedImageException(Texts.sentences(t(mark("LibProsperoPkg", "The file system of the package is damaged.")), reason), cause: error)
        } catch let error as UnreadableFileException {
            throw DamagedImageException(
                t(mark("LibProsperoPkg", "The package was built with an old version of LibProsperoPkg that did not store how its data is packed.")), cause: error
            )
        }
    }

    /// Opens a file. Every block belongs to one file only. When the blocks do not fit to the file, it cannot be read.
    func open(_ file: PfsFile) throws -> RandomSource {
        if !table.hasPart(file.start, file.size) { throw UnreadableFileException() }
        return Content(plain, file)
    }
}
