import XCTest
@testable import Core

final class PfsImageTests: XCTestCase {
    private static let block = 0x1000

    private enum Kind {
        case small, signed, large

        var nodeSize: Int {
            switch self {
            case .small: 0xA8
            case .signed: 0x2C8
            case .large: 0x310
            }
        }
    }

    private struct File {
        let path: String
        let data: [UInt8]
        var isSpread = true
        var isShort = false
    }

    /// Writes images by hand with files whose blocks lie in a mixed order. The libraries only write files in one piece, but the publishing tools can also spread them.
    private struct Writer {
        private struct Entry {
            let node: Int
            let type: Int
            let name: String
            var size: Int

            init(_ node: Int, _ type: Int, _ name: String) {
                self.node = node
                self.type = type
                self.name = name
                size = (16 + name.utf8.count + 1 + 7) / 8 * 8
            }
        }

        private let kind: Kind
        private let version: Int
        private let listBlocks: Int
        private var blocks: [[UInt8]] = []
        private var nodes: [[UInt8]] = []
        private var random = JavaRandom(12)

        init(_ kind: Kind, _ version: Int, _ listBlocks: Int = 0) {
            self.kind = kind
            self.version = version
            self.listBlocks = listBlocks
        }

        mutating func write(_ files: [File], _ emptyFolder: String? = nil) -> [UInt8] {
            var names = [""]
            for path in files.map({ $0.path.substringBeforeLast("/", "") }) + (emptyFolder.map { [$0] } ?? []) {
                let parts = path.split(separator: "/")
                for i in stride(from: 1, through: parts.count, by: 1) {
                    let name = parts.prefix(i).joined(separator: "/")
                    if !names.contains(name) { names.append(name) }
                }
            }
            // Node 0 is the root of the image, then come the folders and the files.
            let fileNode = names.count + 1
            let perBlock = block / kind.nodeSize
            let nodeBlocks = (fileNode + files.count + perBlock - 1) / perBlock
            blocks = [[UInt8]](repeating: bytes(block), count: 1 + listBlocks + nodeBlocks)

            addNode(Self.toBytes([Entry(0, 4, "."), Entry(0, 5, ".."), Entry(99, 2, "flat_path_table"), Entry(1, 3, "uroot")]), false, false)
            for folder in names {
                func isInside(_ path: String) -> Bool { !path.isEmpty && path.substringBeforeLast("/", "") == folder }
                let folders = names.enumerated().filter { isInside($0.element) }.map { Entry($0.offset + 1, 3, $0.element.substringAfterLast("/")) }
                let others = files.enumerated().filter { isInside($0.element.path) }.map { Entry(fileNode + $0.offset, 2, $0.element.path.substringAfterLast("/")) }
                addNode(Self.toBytes([Entry(0, 4, "."), Entry(0, 5, "..")] + folders + others), false, false)
            }
            for file in files { addNode(file.data, file.isSpread, file.isShort) }

            for (i, node) in nodes.enumerated() { blocks[1 + listBlocks + i / perBlock].put(i % perBlock * kind.nodeSize, node) }
            blocks[0].putI64le(0, version)
            blocks[0].putI64le(8, 20_130_315)
            blocks[0][0x1C] = kind == .small ? 0 : kind == .signed ? 1 : 3
            blocks[0].putI32le(0x20, block)
            blocks[0].putI64le(0x30, nodes.count)
            blocks[0].putI64le(0x40, nodeBlocks)
            for i in 0..<listBlocks { blocks[0].putI32le(0x50 + 0x248 + i * 40 + 32, 1 + i) }
            return Array(blocks.joined())
        }

        private mutating func addNode(_ data: [UInt8], _ isSpread: Bool, _ isShort: Bool) {
            let count = max(1, (data.count + block - 1) / block)
            // Some other blocks lie between the files.
            var places = (0..<count + (isSpread ? 3 : 0)).map { blocks.count + $0 }
            blocks += places.map { _ in [UInt8](repeating: 0x33, count: block) }
            if isSpread { for i in (1..<places.count).reversed() { places.swapAt(i, random.nextInt(i + 1)) } }
            places = Array(places.prefix(count))
            for (i, place) in places.enumerated() {
                let part = data[min(data.count, i * block)..<min(data.count, (i + 1) * block)]
                blocks[place] = part + bytes(block - part.count)
            }

            var node = bytes(kind.nodeSize)
            node.putI64le(8, data.count)
            node.putI64le(0x10, data.count)
            node.putI32le(0x60, count)
            let (first, step) = kind == .small ? (0x64, 4) : kind == .signed ? (0x64 + 32, 36) : (0x68 + 32, 40)
            if isShort {
                node.putI32le(first, places[0])
                for i in 1..<17 { node.putI32le(first + i * step, -1) }
            } else {
                for i in 0..<min(12, count) { node.putI32le(first + i * step, places[i]) }
                let perList = block / 36
                if count > 12 { node.putI32le(first + 12 * step, addList(Array(places.dropFirst(12).prefix(perList)))) }
                if count > 12 + perList {
                    let lists = Array(places.dropFirst(12 + perList)).chunked(perList).map { addList($0) }
                    node.putI32le(first + 13 * step, addList(lists))
                }
            }
            nodes.append(node)
        }

        /// An entry never crosses the border of a block. The one in front of it takes the rest of the block.
        private static func toBytes(_ entries: [Entry]) -> [UInt8] {
            var entries = entries
            var end = 0
            for i in entries.indices {
                let free = block - end % block
                if entries[i].size >= free {
                    entries[i - 1].size += free
                    end += free
                }
                end += entries[i].size
            }
            var list = bytes((end + block - 1) / block * block)
            var at = 0
            for entry in entries {
                list.putI32le(at, entry.node)
                list.putI32le(at + 4, entry.type)
                list.putI32le(at + 8, entry.name.utf8.count)
                list.putI32le(at + 12, entry.size)
                list.put(at + 16, entry.name.utf8Bytes)
                at += entry.size
            }
            return list
        }

        private mutating func addList(_ places: [Int]) -> Int {
            var list = bytes(block)
            for (i, place) in places.enumerated() { list.putI32le(i * 36 + 32, place) }
            blocks.append(list)
            return blocks.count - 1
        }
    }

    private static let spread = [
        File(path: "a.bin", data: TestPackages.random(5 * block - 7)),
        File(path: "b/list.bin", data: TestPackages.random(30 * block, place: 800)),
        File(path: "b/c/lists.bin", data: TestPackages.random(250 * block + 1, place: 1600)),
        File(path: "b/c/one.bin", data: TestPackages.random(12 * block, place: 80)),
        File(path: "b/piece.bin", data: TestPackages.random(20 * block, place: 2400), isSpread: false),
        File(path: "b/short.bin", data: TestPackages.random(9 * block, place: 3200), isSpread: false, isShort: true),
        File(path: "empty", data: []),
    ]

    private func write(_ kind: Kind, _ version: Int, _ files: [File], _ listBlocks: Int = 0, _ emptyFolder: String? = nil) -> [UInt8] {
        var writer = Writer(kind, version, listBlocks)
        return writer.write(files, emptyFolder)
    }

    private func read(_ data: [UInt8], _ version: Int = PfsSuperblock.ps5) throws -> PfsImage {
        let image = MemorySource(data)
        return try PfsImage.read(image, PfsSuperblock.read(image, 0, version), Operation())
    }

    private func check(_ files: [File], _ data: [UInt8], _ version: Int) throws {
        let tree = try read(data, version)
        XCTAssertEqual(tree.files.map(\.path).sorted(), files.map(\.path).sorted())
        var random = JavaRandom(2)
        for file in files {
            let found = try XCTUnwrap(tree.file(file.path))
            XCTAssertEqual(found.size, file.data.count)
            let content = found.open(MemorySource(data))
            XCTAssertTrue(try content.readWhole() == file.data, file.path)
            for _ in 0..<(file.data.isEmpty ? 0 : 20) {
                let position = random.nextInt(file.data.count)
                let count = 1 + random.nextInt(file.data.count - position)
                XCTAssertTrue(try content.readAt(position, count) == file.data.part(position, count), file.path)
            }
        }
    }

    func testReadsFilesWhoseBlocksAreSpread() throws {
        for kind in [Kind.signed, .large] {
            for version in [PfsSuperblock.ps4, PfsSuperblock.ps5] {
                for listBlocks in [0, 2] { try check(Self.spread, write(kind, version, Self.spread, listBlocks), version) }
            }
        }
        // Files of images without signatures are always in one piece.
        let few = [Self.spread[5], Self.spread[6], File(path: "tiny", data: [UInt8](repeating: 5, count: 100))]
        try check(few, write(.small, PfsSuperblock.ps4, few), PfsSuperblock.ps4)
        XCTAssertEqual(userMessage { try read(write(.small, PfsSuperblock.ps4, [Self.spread[0]]), PfsSuperblock.ps4) }, "The file system of the package is damaged.")
    }

    func testReadsFolders() throws {
        let files = (0..<700).map { File(path: "many/file \($0)", data: [7], isSpread: false) } + [File(path: "x/y/z", data: bytes(3), isSpread: false)]
        let tree = try read(write(.signed, PfsSuperblock.ps5, files, 0, "x/nothing/here"))
        XCTAssertEqual(tree.files.count, 701)
        XCTAssertEqual(Set(tree.folders), ["many", "x", "x/y", "x/nothing", "x/nothing/here"])
        XCTAssertEqual(tree.emptyFolders, ["x/nothing/here"])
        XCTAssertEqual(tree.file("x/y/z")?.name, "z")
        XCTAssertNil(tree.file("x/y"))
    }

    func testTellsWhatIsWrongWithAnImage() throws {
        let good = write(.signed, PfsSuperblock.ps5, Self.spread)
        let root = folderOf(good, 1)
        func messageOf(line: UInt = #line, _ change: (inout [UInt8]) -> Void) -> String {
            var data = good
            change(&data)
            var message = ""
            XCTAssertThrowsError(try read(data), line: line) {
                XCTAssertTrue($0 is DamagedImageException, "\($0)", line: line)
                message = describe($0)
            }
            return message
        }
        XCTAssertEqual(messageOf { $0[0] = 1 }, "This is not a PFS image.")
        XCTAssertEqual(messageOf { $0[9] = 1 }, "This is not a PFS image.")
        for size in [0, 0x800, 0x1001, 0x200_0000] { XCTAssertEqual(messageOf { $0.putI32le(0x20, size) }, "The superblock of the image is damaged.") }
        for count in [0, -1, 1 << 40, 60] { XCTAssertEqual(messageOf { $0.putI64le(0x30, count) }, "The superblock of the image is damaged.") }
        XCTAssertEqual(messageOf { $0.putI32le(root + entryOf(good, root, "a.bin"), 200) }, "The image is damaged. It has no node 200.")
        XCTAssertEqual(messageOf { $0.putI32le(root + entryOf(good, root, "a.bin"), -1) }, "The image is damaged. It has no node 4294967295.")
        XCTAssertEqual(messageOf { $0[folderOf(good, 0) + entryOf(good, folderOf(good, 0), "uroot") + 16] = 0x78 }, "The image has no root folder.")
        // A folder that contains itself, and one behind the end of the image.
        XCTAssertEqual(messageOf { $0.putI32le(root + entryOf(good, root, "b"), 1) }, "The image is damaged. The folder with the node 1 cannot be read.")
        XCTAssertEqual(messageOf { $0.putI32le(Self.block + 2 * 0x2C8 + 0x64 + 32, 1_000_000) }, "The image is damaged. The folder with the node 2 cannot be read.")
        XCTAssertEqual(messageOf { $0[root + entryOf(good, root, "empty") + 16] = 0 }, "The file system of the package is damaged.")
        XCTAssertEqual(messageOf { $0.putI64le(Self.block + 4 * 0x2C8 + 8, -1) }, "The file system of the package is damaged.")

        // A list with a place outside of the image only matters when the file is read.
        var data = good
        data.putI32le(Self.block + 4 * 0x2C8 + 0x64 + 32 + 3 * 36, 1_000_000)
        let file = try XCTUnwrap(read(data).file("a.bin")).open(MemorySource(data))
        XCTAssertEqual(try file.readAt(0, 3 * Self.block).count, 3 * Self.block)
        assertThrows(EOFException.self) { try file.readAt(0, 4 * Self.block) }

        // More nodes than the image can have do not take the memory for them.
        var many = good
        many.putI64le(0x30, 1 << 22)
        many.putI64le(0x40, 1 << 22)
        assertThrows(EOFException.self) { try read(many) }
    }

    func testNeverFailsInAnUnclearWayWhenAnImageIsDamaged() throws {
        var random = JavaRandom(1)
        var images = [Kind.small, .signed, .large].map { write($0, PfsSuperblock.ps4, $0 == .small ? Array(Self.spread.suffix(2)) : Self.spread, $0 == .small ? 0 : 1) }
        for number in 0..<6000 {
            // Changing the bytes back is faster than copying the image.
            let places = (0..<1 + random.nextInt(4)).map { _ in random.nextInt(random.nextInt(3) == 0 ? images[number % 3].count : 7 * Self.block) }
            let old = places.map { images[number % 3][$0] }
            for place in places { images[number % 3][place] = UInt8(random.nextInt(256)) }
            do {
                let source = MemorySource(images[number % 3])
                let tree = try read(source.data, PfsSuperblock.ps4)
                for file in tree.files { _ = try file.open(source).readAt(0, min(file.size, 50_000)) }
            } catch where error is DamagedImageException || error is EOFException {
                // The messages are checked above. The extraction tells which file is not complete.
            }
            for (place, value) in zip(places, old).reversed() { images[number % 3][place] = value }
        }
    }

    /// Place of the content of a folder in an image with signatures.
    private func folderOf(_ data: [UInt8], _ node: Int) -> Int { Self.block * data.u8(Self.block + node * 0x2C8 + 0x64 + 32) }

    /// Place of an entry in a folder.
    private func entryOf(_ data: [UInt8], _ folder: Int, _ name: String) -> Int { stride(from: 0, to: Self.block, by: 8).first { data.hasAt(folder + $0 + 16, name) }! }
}
