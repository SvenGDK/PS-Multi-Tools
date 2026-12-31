import Foundation

/// Reads UDF (ECMA-167), for images without ISO 9660. Knows normal partitions and the metadata partition of Blu-ray discs.
final class UdfFiles: DiscFileSystem {
    private static let maxFolderSize = 64 << 20
    private static let markDeleted = 4
    private static let markParent = 8

    private let volume: Volume

    private init(_ volume: Volume) {
        self.volume = volume
        super.init(volume.label, DiscEntry(path: "", isFolder: true, size: 0, firstSector: -1, parts: volume.root))
    }

    override func read(_ folder: DiscEntry) throws -> [DiscEntry] {
        let source = folder.openIn(volume.data)
        let content = try source.readAt(0, min(Self.maxFolderSize, source.size))
        var folders: [DiscEntry] = []
        var files: [DiscEntry] = []
        var position = 0
        while position + 38 <= content.count {
            let marks = content.u8(position + 18)
            let nameLength = content.u8(position + 19)
            let nameStart = position + 38 + content.u16le(position + 36)
            // Leaving out the rest of the folder without a word would be worse than an error.
            if nameStart + nameLength > content.count { throw Volume.damaged() }
            if marks & (Self.markDeleted | Self.markParent) == 0 {
                if nameLength == 0 { break } // Zeros behind the last entry.
                let name = Volume.text(content, nameStart, nameLength)
                let info = try volume.readFile(Volume.placeAt(content, position + 20))
                let path = folder.path.isEmpty ? name : folder.path + "/" + name
                let entry = DiscEntry(path: path, isFolder: info.isFolder, size: info.isFolder ? 0 : info.size, firstSector: -1, parts: info.parts)
                if info.isFolder { folders.append(entry) } else { files.append(entry) }
            }
            position = (nameStart + nameLength + 3) & ~3
        }
        return folders + files
    }

    /// Nil when there is no UDF file system that can be read.
    static func read(_ data: RandomSource) throws -> UdfFiles? {
        do {
            return try Volume.detect(data) ? UdfFiles(Volume(data)) : nil
        } catch let error where error is UserException || error is EOFException {
            return nil
        }
    }
}

extension UdfFiles {
    /// The partitions of a UDF disc and the descriptions of its files.
    fileprivate final class Volume {
        /// Where the blocks of a partition are. The metadata partition is a file with its own list of parts.
        private struct Partition {
            let start: Int
            var metadata: [DiscPart]?
        }

        /// A place on the disc: partition and block in it.
        struct Place {
            let partition: Int
            let block: Int
        }

        struct FileInfo {
            let isFolder: Bool
            let size: Int
            let parts: [DiscPart]
        }

        private static let sectorSize = DiscImage.sectorSize
        private static let anchorSector = 256
        private static let maxDescriptors = 256
        private static let maxParts = 1 << 16

        // Numbers of the structures on the disc.
        private static let tagAnchor = 2
        private static let tagPartition = 5
        private static let tagVolume = 6
        private static let tagEnd = 8
        private static let tagFileSet = 256
        private static let tagMoreParts = 258
        private static let tagFile = 261
        private static let tagExtendedFile = 266
        private static let typeFolder = 4

        let data: RandomSource
        let label: String
        /// The parts of the root folder.
        private(set) var root: [DiscPart] = []
        private let blockSize: Int
        private var partitions: [Partition?] = []

        init(_ data: RandomSource) throws {
            self.data = data
            let anchor = try data.readAt(Self.anchorSector * Self.sectorSize, Self.sectorSize)
            if anchor.u16le(0) != Self.tagAnchor { throw Self.damaged() }
            let length = anchor.u32le(16)
            let first = anchor.u32le(20)

            var starts: [Int: Int] = [:]
            var found: [UInt8]?
            for i in 0..<min(length / Self.sectorSize, Self.maxDescriptors) {
                let descriptor = try data.readAt((first + i) * Self.sectorSize, Self.sectorSize)
                let tag = descriptor.u16le(0)
                if tag == Self.tagPartition { starts[descriptor.u16le(22)] = descriptor.u32le(188) * Self.sectorSize }
                if tag == Self.tagVolume { found = descriptor }
                if tag == Self.tagEnd { break }
            }
            guard let volume = found else { throw Self.damaged() }
            label = Self.shortText(volume, 84, 128)
            blockSize = volume.u32le(212)
            if !(512...65536).contains(blockSize) || blockSize % 512 != 0 { throw Self.damaged() }
            try readPartitionMaps(volume, starts)

            let set = try readBlock(Self.placeAt(volume, 248))
            if set.u16le(0) != Self.tagFileSet { throw Self.damaged() }
            let info = try readFile(Self.placeAt(set, 400))
            if !info.isFolder { throw Self.damaged() }
            root = info.parts
        }

        private func readPartitionMaps(_ volume: [UInt8], _ starts: [Int: Int]) throws {
            var position = 440
            for _ in 0..<volume.u32le(268) {
                if position + 6 > volume.count { throw Self.damaged() }
                let type = volume.u8(position)
                let size = volume.u8(position + 1)
                if size < 6 || position + size > volume.count { throw Self.damaged() }
                if type == 1 {
                    partitions.append(starts[volume.u16le(position + 4)].map { Partition(start: $0) })
                } else if type == 2 && size >= 64 && volume.hasAt(position + 5, "*UDF Metadata Partition") {
                    // The file with the metadata is described in a normal partition.
                    guard let start = starts[volume.u16le(position + 38)] else { throw Self.damaged() }
                    partitions.append(Partition(start: start))
                    let parts = try readFile(Place(partition: partitions.count - 1, block: volume.u32le(position + 40))).parts
                    partitions[partitions.count - 1] = Partition(start: 0, metadata: parts)
                } else {
                    throw Self.damaged()
                }
                position += size
            }
        }

        /// Size and parts of a file or folder from its file entry.
        func readFile(_ place: Place) throws -> FileInfo {
            let entry = try readBlock(place)
            let tag = entry.u16le(0)
            if tag != Self.tagFile && tag != Self.tagExtendedFile { throw Self.damaged() }
            let isExtended = tag == Self.tagExtendedFile
            let size = entry.i64le(56)
            let length = entry.u32le(isExtended ? 212 : 172)
            let start = (isExtended ? 216 : 176) + entry.u32le(isExtended ? 208 : 168)
            if size < 0 || start + length > entry.count { throw Self.damaged() }
            let kind = entry.u16le(34) & 7
            let parts: [DiscPart]
            do {
                if kind == 3 {
                    // The content of a small file stands in its description.
                    parts = [DiscPart(offset: try resolve(place.partition, place.block, blockSize)[0].offset + start, length: length)]
                } else {
                    parts = try readParts(entry, start, length, kind, place, size)
                }
            } catch let error where error is UserException || error is EOFException {
                parts = [] // This file cannot be read, but the others of its folder can.
            }
            return FileInfo(isFolder: entry.u8(27) == Self.typeFolder, size: size, parts: cut(parts, size))
        }

        /// The first bytes of the parts. The last block of a file is not used completely. Bytes that are in no part cannot be read.
        private func cut(_ parts: [DiscPart], _ size: Int) -> [DiscPart] {
            var result: [DiscPart] = []
            var left = size
            for part in parts {
                if left <= 0 { break }
                result.append(part.length <= left ? part : DiscPart(offset: part.offset, length: left))
                left -= part.length
            }
            if left > 0 { result.append(DiscPart(offset: data.size, length: left)) }
            return result
        }

        /// The list of parts of a file. It continues in other blocks when it is long.
        /// - Parameter fileSize: Size of the whole file.
        private func readParts(_ first: [UInt8], _ firstStart: Int, _ firstLength: Int, _ kind: Int, _ place: Place, _ fileSize: Int) throws -> [DiscPart] {
            if kind > 1 { throw Self.damaged() }
            let entrySize = kind == 0 ? 8 : 16
            var parts: [DiscPart] = []
            var block = first
            var position = firstStart
            var end = firstStart + firstLength
            var steps = 0
            while position + entrySize <= end {
                let value = block.u32le(position)
                let length = value & 0x3FFF_FFFF
                let target = Place(partition: kind == 0 ? place.partition : block.u16le(position + 8), block: block.u32le(position + 4))
                // PS2 discs have files over 1 GB in one part. The upper two bits, which tell the kind of a part, belong to the size there.
                if value > length && value == fileSize { return try resolve(target.partition, target.block, fileSize) }
                if length == 0 { break }
                position += entrySize
                switch value >> 30 {
                case 0: parts += try resolve(target.partition, target.block, length)
                // Space that was reserved or left out reads as zeros.
                case 1, 2: parts.append(DiscPart(offset: -1, length: length))
                default:
                    block = try readBlock(target)
                    if block.u16le(0) != Self.tagMoreParts { throw Self.damaged() }
                    position = 24
                    end = min(24 + block.u32le(20), block.count)
                }
                // A list that continues in itself has no end.
                steps += 1
                if steps > Self.maxParts { throw Self.damaged() }
            }
            return parts
        }

        /// The place of a number of bytes in the image.
        private func resolve(_ partition: Int, _ block: Int, _ length: Int) throws -> [DiscPart] {
            guard let space = partitions.at(partition) ?? nil else { throw Self.damaged() }
            let start = block * blockSize
            guard let metadata = space.metadata else { return [DiscPart(offset: space.start + start, length: length)] }
            var found: [DiscPart] = []
            var before = 0
            var position = start
            let end = start + length
            for part in metadata {
                if position >= end { break }
                if position < before + part.length {
                    let count = min(end, before + part.length) - position
                    found.append(DiscPart(offset: part.offset < 0 ? -1 : part.offset + position - before, length: count))
                    position += count
                }
                before += part.length
            }
            if position < end { throw Self.damaged() }
            return found
        }

        private func readBlock(_ place: Place) throws -> [UInt8] {
            try PartsSource(source: data, parts: resolve(place.partition, place.block, blockSize)).readAt(0, blockSize)
        }

        /// The names of all file systems of a disc stand in the sectors from 16 on.
        static func detect(_ data: RandomSource) throws -> Bool {
            var isFound = false
            for sector in 16..<anchorSector {
                let mark = try data.readUpTo(sector * sectorSize + 1, 5).text(encoding: .isoLatin1)
                if mark == "NSR02" || mark == "NSR03" { isFound = true } else if !["BEA01", "BOOT2", "CD001", "CDW02", "TEA01"].contains(mark) { break }
            }
            return isFound
        }

        static func placeAt(_ data: [UInt8], _ offset: Int) -> Place { Place(partition: data.u16le(offset + 8), block: data.u32le(offset + 4)) }

        static func damaged() -> UserException { UserException(t("The disc is damaged.")) }

        /// A text in a field of fixed size. The last byte tells the used length.
        private static func shortText(_ data: [UInt8], _ offset: Int, _ size: Int) -> String { text(data, offset, min(data.u8(offset + size - 1), size - 1)) }

        /// The first byte tells how the letters are stored: 8 or 16 bits for each.
        static func text(_ data: [UInt8], _ offset: Int, _ length: Int) -> String {
            length < 2 ? "" : DiscFileSystem.text(data, offset + 1, length - 1, isWide: data.u8(offset) == 16).trimEnd("\0")
        }
    }
}
