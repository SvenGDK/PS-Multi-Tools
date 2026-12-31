// From LibProsperoPkg, a library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GNU General Public License, version 3
import Foundation

/// A file or folder of the inner image. The tables beside the application and the root of the application have no folder above.
class ImageNode {
    let name: String
    /// The layout keeps all nodes.
    unowned let parent: ImageFolder?
    /// Path from the root of the application, empty for the root itself.
    let path: String
    /// True for sce_sys and everything in it.
    let isSystem: Bool

    /// Number of the node.
    var number = 0

    /// Place in the plain image.
    var start = 0

    /// Place of the entry in the list of the folder above.
    var entryOffset = 0

    init(name: String, parent: ImageFolder?) {
        self.name = name
        self.parent = parent
        path = parent.map { $0.path.isEmpty ? name : $0.path + "/" + name } ?? ""
        isSystem = path == SourceTree.systemFolder || path.hasPrefix(SourceTree.systemFolder + "/")
    }
}

final class ImageFolder: ImageNode {
    fileprivate(set) var folders: [ImageFolder] = []
    fileprivate(set) var files: [ImageFile] = []

    /// A folder is named by itself, by the folder above and by every folder in it. The root counts once more.
    var links: Int { 2 + folders.count + (parent == nil ? 1 : 0) }
}

final class ImageFile: ImageNode {
    let source: SourceFile

    /// Number of the file in the order of the data.
    var id = 0

    init(name: String, parent: ImageFolder?, source: SourceFile) {
        self.source = source
        super.init(name: name, parent: parent)
    }

    var size: Int { source.size }

    /// Modules are stored as they are, in areas of 64 KB without other files.
    var isModule: Bool { source.isModule }
}

/// What a block of the inner image contains.
enum BlockContent {
    /// A file or a part of it.
    case file

    /// The unused area between the last file and the tables.
    case empty

    /// The tables of the file system.
    case tables
}

/// A block of at most 256 KB: its place in the plain image and, after packing, its place in the package. A large package has several hundred thousand of them, so
/// the small numbers need little space.
struct ImageBlock {
    let content: BlockContent

    /// The block table gets a record with the full place in front of this block.
    var hasPosition = false

    /// The block does not directly follow the one in front of it, see ``PackedBlock/bytesInFront(_:)``.
    var isMoved = false

    /// How both halves are stored, see ``PackedBlock/kinds``.
    var kinds: UInt8 = 0
    private let plainBytes: Int32
    private var packedBytes: Int32 = 0
    private var firstPackedBytes: Int32 = 0
    let file: ImageFile?

    /// Place in the plain image.
    var start = 0

    /// Place in the packed image.
    var offset = 0

    /// Checksum of the plain data.
    var checksum = 0

    /// Checksum of the first 64 KB.
    var shortChecksum = 0

    init(content: BlockContent, file: ImageFile?, size: Int) {
        self.content = content
        self.file = file
        plainBytes = Int32(size)
    }

    var size: Int { Int(plainBytes) }

    var packedSize: Int {
        get { Int(packedBytes) }
        set { packedBytes = Int32(newValue) }
    }

    /// Packed size of the first 128 KB.
    var firstPackedSize: Int {
        get { Int(firstPackedBytes) }
        set { firstPackedBytes = Int32(newValue) }
    }

    /// End in the packed image.
    var end: Int { offset + packedSize }

    /// The block belongs to an executable module.
    var isModule: Bool { file?.isModule ?? false }

    /// Number of records in the block table.
    var records: Int { hasPosition ? 2 : 1 }

    /// Modules, other files, the empty area and the tables have areas of their own. Each one starts at a multiple of 64 KB in the package.
    func isInAreaOf(_ other: ImageBlock) -> Bool { content == other.content && isModule == other.isModule }

    /// True when the block can take the place of another one with the same data.
    var canBeShared: Bool { !isModule && content != .tables }

    /// Takes the place of a block with the same data.
    mutating func shareWith(_ other: ImageBlock) {
        offset = other.offset
        isMoved = other.isMoved
        packedBytes = other.packedBytes
        firstPackedBytes = other.firstPackedBytes
        kinds = other.kinds
        checksum = other.checksum
        shortChecksum = other.shortChecksum
    }
}

/// The arrangement of the inner image (pfs_image.dat): the order of the files, their places, the tables of the file system and the list of blocks. It
/// follows the packages of the publishing tools.
///
/// The image is written in one go. The order of the files and their blocks are known at the start. The places in the plain image depend a little on
/// the ones in the package, so they are given after the last file was packed: first all blocks of the files and of the empty area have to be packed, then
/// ``arrange()`` gives them their places and adds the tables. At the end ``complete()`` finishes the list of blocks.
///
/// Layout of the plain image:
///
///     files        sce_sys first, then all others in the order of their upper-case paths, folder by folder
///     empty area   up to the next multiple of 256 KB, at least 3.75 MB. Images without data have none
///     tables       superblock, nodes, list of the root, three tables, one list for every folder
final class ImageLayout {
    /// The blocks of the image have at most this size. The block table counts in units of it.
    static let unitSize = KrakenFormat.blockSize

    /// The first nodes are the root of the image and its three tables.
    static let fixedNodes = 4
    private static let tableNames = ["inode_flat_path_table", "apr_flat_path_table", "afid_to_ino_table"]

    /// The largest number of records for 256 KB of the plain image.
    private static let recordsPerUnit = 32

    /// The first of so many records is always a full place.
    private static let recordsPerGroup = 16

    private static let emptyAreaSize = 0x400000
    private static let keystone = "sce_sys/keystone"

    /// The blocks in the order of their place: the files and the empty area, after ``arrange()`` also the tables.
    var blocks: [ImageBlock] = []

    /// Number of the first block of the tables, after ``arrange()``.
    private(set) var firstTable = 0

    /// The root of the application.
    let root = ImageFolder(name: "uroot", parent: nil)

    /// All folders from the top.
    private(set) var folders: [ImageFolder] = []

    /// All nodes by their number. The first ones are the root of the image and its three tables. All folders follow, then the files.
    private(set) var nodes: [ImageNode] = []

    /// All files with content, in the order of their place.
    private(set) var data: [ImageFile] = []
    private(set) var emptyFiles: [ImageFile] = []

    /// The tables of the file system, after ``arrange()``.
    private(set) var tables: ImageTables!

    /// Size of the plain image.
    var end: Int { tables.start + tables.size }

    /// Number of gaps between small files.
    private(set) var gaps = 0

    /// Start of every file, every gap, the empty area and the tables, and the end of the image.
    private(set) var starts: [Int] = []

    /// The number of the node of each start, -1 for gaps and areas. The empty files follow.
    private var owners: [Int] = []

    /// Number of records in the block table without the two at its end.
    private(set) var records = 0

    init(files: [SourceFile], emptyFolders: [String]) throws {
        // Two spellings of a folder are one folder. The first one is used.
        var known = ["": root]
        var names: [String: String] = [:]
        for file in files {
            try Self.checkName(file.path, &names)
            let parts = SourceTree.split(file.path)
            let folder = try Self.folderOf(parts.folder, &known, &names)
            folder.files.append(ImageFile(name: parts.name, parent: folder, source: file))
        }
        for path in emptyFolders { _ = try Self.folderOf(path, &known, &names) }

        collectFolders(root)
        nodes.append(ImageFolder(name: "", parent: nil))
        for name in Self.tableNames { nodes.append(ImageFile(name: name, parent: nil, source: SourceFile(path: name, data: []))) }
        nodes += folders as [ImageNode]
        var all: [ImageFile] = []
        collectFiles(root, &all)
        nodes += all as [ImageNode]
        for (i, node) in nodes.enumerated() { node.number = i }

        data = Self.inOrder(all.filter { $0.size > 0 })
        emptyFiles = Self.inOrder(all.filter { $0.size == 0 })
        blocks.reserveCapacity(data.reduce(0) { $0 + ($1.size + Self.unitSize - 1) / Self.unitSize })
        for file in data {
            for done in stride(from: 0, to: file.size, by: Self.unitSize) { blocks.append(ImageBlock(content: .file, file: file, size: min(Self.unitSize, file.size - done))) }
        }
        addEmptyArea()
    }

    private static func folderOf(_ path: String, _ known: inout [String: ImageFolder], _ names: inout [String: String]) throws -> ImageFolder {
        try checkCharacters(path)
        let key = path.lowercased()
        if let folder = known[key] { return folder }
        try checkName(path, &names)
        let parts = SourceTree.split(path)
        let parent = try folderOf(parts.folder, &known, &names)
        let folder = ImageFolder(name: parts.name, parent: parent)
        parent.folders.append(folder)
        known[key] = folder
        return folder
    }

    /// The file system ignores upper and lower case, and its names have one byte for every character.
    private static func checkName(_ path: String, _ names: inout [String: String]) throws {
        try checkCharacters(path)
        guard let other = names.updateValue(path, forKey: path.lowercased()) else { return }
        throw UserException(t(mark("LibProsperoPkg", "'{0}' and '{1}' cannot be packed together. Upper and lower case are the same in a package."), path, other))
    }

    private static func checkCharacters(_ path: String) throws {
        if path.utf8.contains(where: { $0 < 32 || $0 > 126 }) {
            throw UserException(t(mark("LibProsperoPkg", "'{0}' cannot be packed. The names in a package can only have printable ASCII characters."), path))
        }
    }

    private func collectFolders(_ folder: ImageFolder) {
        folder.folders.sort { $0.name < $1.name }
        folder.files.sort { $0.name < $1.name }
        folders.append(folder)
        for child in folder.folders { collectFolders(child) }
    }

    /// The files begin with the ones in the deepest folder.
    private func collectFiles(_ folder: ImageFolder, _ all: inout [ImageFile]) {
        for child in folder.folders { collectFiles(child, &all) }
        all += folder.files
    }

    /// The keystone is the first file, then the rest of sce_sys and all others by their upper-case path. The paths are compared folder by folder, so the
    /// content of "Resources" is in front of "resources.assets".
    private static func inOrder(_ files: [ImageFile]) -> [ImageFile] {
        files.sortedBy { file -> String in
            let rank = file.path == keystone ? "0" : file.isSystem ? "1" : "2"
            return rank + String(decoding: file.path.uppercased().utf8.map { $0 == UInt8(ascii: "/") ? 0 : $0 }, as: UTF8.self)
        }
    }

    /// The empty area ends at a multiple of 256 KB. Gaps between the files are complete units, so its size is known without them.
    private func addEmptyArea() {
        if data.isEmpty { return }
        var rest = Self.emptyAreaSize - data.reduce(0) { $0 + $1.size } % Self.unitSize
        while rest > 0 {
            blocks.append(ImageBlock(content: .empty, file: nil, size: min(Self.unitSize, rest)))
            rest -= Self.unitSize
        }
    }

    /// True for the starts that no block belongs to: gaps between files and the end of the image.
    func isUnused(_ start: Int) -> Bool { start == starts.count - 1 || (start < starts.count - 3 && owners[start] < 0) }

    /// Gives every file its place in the plain image and adds the tables. All blocks have to be packed.
    func arrange() {
        for i in blocks.indices { countRecords(i, i > 0 && blocks[i].offset == blocks[i - 1].end) }
        let tablesStart = placeFiles()
        tables = ImageTables(layout: self, start: tablesStart, owners: owners)
        starts.append(end)

        firstTable = blocks.count
        for done in stride(from: 0, to: tables.size, by: Self.unitSize) {
            var block = ImageBlock(content: .tables, file: nil, size: min(Self.unitSize, tables.size - done))
            block.start = tablesStart + done
            blocks.append(block)
        }
    }

    /// Counts the records of the tables. All blocks have to be packed.
    func complete() {
        for i in firstTable..<blocks.count { countRecords(i, i > firstTable && blocks[i].offset == blocks[i - 1].end) }
        // The block table ends with a full place.
        makeRoom(blocks.count)
    }

    /// Files follow each other without gaps. Only when too many of them would start in the same 256 KB, the next one goes to the same place of the
    /// following 256 KB. The same is true for the empty area. Returns the start of the tables.
    private func placeFiles() -> Int {
        var position = 0
        var unit = 0
        var unitRecords = 0
        var block = 0

        func addStart(_ owner: Int) {
            starts.append(position)
            owners.append(owner)
        }

        func leaveGap() {
            if position / Self.unitSize != unit || unitRecords + blocks[block].records <= Self.recordsPerUnit { return }
            addStart(-1)
            position += Self.unitSize
            gaps += 1
        }

        func place() {
            if position / Self.unitSize != unit {
                unit = position / Self.unitSize
                unitRecords = 0
            }
            unitRecords += blocks[block].records
            blocks[block].start = position
            position += blocks[block].size
            block += 1
        }

        for file in data {
            leaveGap()
            file.id = starts.count
            file.start = position
            addStart(file.number)
            let end = position + file.size
            while position < end { place() }
        }

        let filesEnd = position
        if block < blocks.count {
            leaveGap()
            addStart(-1)
            while block < blocks.count { place() }
        }
        addStart(-1)

        for file in emptyFiles {
            file.start = filesEnd
            file.id = owners.count
            owners.append(file.number)
        }
        return position
    }

    /// Counts the records of a block. A block that does not directly follow the one in front of it needs a full place, and every 16th record is a full place, too.
    private func countRecords(_ block: Int, _ isBehindPrevious: Bool) {
        if !isBehindPrevious { makeRoom(block) }
        blocks[block].hasPosition = !isBehindPrevious || records % Self.recordsPerGroup == 0
        records += blocks[block].records
    }

    /// Two full places never follow each other. When a block needs one at the last position of a group, an earlier block of the group gets one, so that
    /// everything behind it moves by one.
    private func makeRoom(_ block: Int) {
        if records % Self.recordsPerGroup != Self.recordsPerGroup - 1 { return }
        var earlier = block - 1
        while blocks[earlier].hasPosition { earlier -= 1 }
        blocks[earlier].hasPosition = true
        records += 1
    }
}
