// From LibProsperoPkg, a library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GNU General Public License, version 3
import Foundation

/// The description of a package in the installation data (common/etc/pfsimage.xml): the values of param.json, all digests and sizes, the files of the container,
/// the PlayGo chunk, and the outer and the inner file system with every file.
struct ImageDescription {
    private static let blockSize = FileSystem.blockSize

    // Flags of the nodes in the inner file system.
    private static let tableFlags = 0x20010
    private static let systemFileFlags = 0x20030
    private static let systemModuleFlags = 0x20050
    private static let moduleFlags = 0x50

    private let settings: PackageSettings
    private let layout: ImageLayout
    private let image: ImageResult
    private let container: Container
    private let param: PackageParam
    private let playGoSize: Int
    private let isApplication: Bool

    /// Number of the first block of every file, by the number of its node.
    private let firstBlocks: [Int]

    init(settings: PackageSettings, layout: ImageLayout, image: ImageResult, container: Container, param: PackageParam, playGoSize: Int) {
        self.settings = settings
        self.layout = layout
        self.image = image
        self.container = container
        self.param = param
        self.playGoSize = playGoSize
        isApplication = !settings.isAddOn
        var firstBlocks = [Int](repeating: 0, count: layout.nodes.count)
        for i in (0..<layout.firstTable).reversed() { if let file = layout.blocks[i].file { firstBlocks[file.number] = i } }
        self.firstBlocks = firstBlocks
    }

    func write(_ target: ByteOutput) throws {
        let xml = XmlOutput(stream: target)
        try xml.group("package-configuration", [("version", "1.0"), ("type", "package-info")]) {
            try describeConfig(xml)
            try describeDigests(xml)
            try describeParam(xml)
            try describeContainer(xml)
            try describeMountImage(xml)
            try xml.group("entries", [("nth-of-image", 1), ("num", container.files.count)]) {
                for file in container.files { try xml.empty("entry", [("offset", hex8(file.offset)), ("size", hex8(file.size)), ("name", file.name)]) }
            }
            try describeChunks(xml)
            try describeOuterImage(xml)
            try describeInnerImage(xml)
        }
        try xml.finish()
    }

    private func describeConfig(_ xml: XmlOutput) throws {
        let type = isApplication ? "GD" : "AC"
        let version = isApplication ? param.packedContentVersion : 0
        try xml.group("config", [("version", param.contentVersion), ("metadata", 0), ("primary", "yes")]) {
            try xml.text("content-id", settings.contentId)
            try xml.text("primary-id", settings.contentId)
            try xml.text("longname", settings.contentId + "-C" + digits(version, 8) + "-M" + digits(0, 16) + "-" + type)
            try xml.text("required-system-version", param.displaySystemVersion)
            try xml.text("drm-type", "none")
            try xml.text("content-type", "PS5" + type)
            if isApplication { try xml.text("application-type", param.drmType) }
            try xml.text("num-of-images", 1)
            try xml.text("package-size", container.start + container.size)
            try xml.text("version-date", hex8(Container.versionDate))
            try xml.text("version-hash", hex8(Container.versionHash))
        }
    }

    private func describeDigests(_ xml: XmlOutput) throws {
        try xml.group("digests", [("version", "1.2"), ("major-param-version", 0)]) {
            let names = [
                ("content", PackageDigest.content), ("game", PackageDigest.game), ("header", PackageDigest.header), ("system", PackageDigest.system),
                ("param", PackageDigest.param), ("trophy", PackageDigest.trophy),
            ]
            for (name, number) in names { if let digest = container.digests[number] { try describe(xml, name + "-digest", digest) } }
            try describe(xml, "package-digest", container.packageDigest)
        }
    }

    private func describeParam(_ xml: XmlOutput) throws {
        try xml.group("params") {
            if isApplication { try xml.text("applicationDrmType", param.drmType) }
            try xml.text("contentId", settings.contentId)
            try xml.text("contentVersion", param.contentVersion)
            try xml.text("masterVersion", param.masterVersion)
            try xml.text("requiredSystemSoftwareVersion", param.requiredSystemVersion)
            if !param.sdkVersion.isEmpty { try xml.text("sdkVersion", param.sdkVersion) }
            try xml.text("titleName", param.titleName)
        }
    }

    private func describeContainer(_ xml: XmlOutput) throws {
        try xml.group("container", [("nth-of-image", 1)]) {
            try xml.text("container-size", hex16(container.size))
            try xml.text("mandatory-size", hex16(container.mandatorySize))
            try xml.text("body-offset", hex16(Container.body))
            try xml.text("body-size", hex16(container.size - Container.body))
            try describe(xml, "body-digest", container.bodyDigest)
            if isApplication { try xml.text("promote-size", hex8(container.size)) }
        }
    }

    private func describeMountImage(_ xml: XmlOutput) throws {
        try xml.group("mount-image", [("nth-of-image", 1), ("nested-image", "yes")]) {
            try xml.text("pfs-offset-align", hex16(Self.blockSize))
            try xml.text("pfs-size-align", hex16(Self.blockSize))
            try xml.text("pfs-image-offset", hex16(Self.blockSize))
            try xml.text("pfs-image-size", hex16(image.size))
            try xml.text("fixed-info-size", hex8(FirstBlock.size))
            try describe(xml, "pfs-image-seed", Array(OuterTables.plainImageSeed.utf8))
            try describe(xml, "sblock-digest", image.digests[image.superblock])
            try describe(xml, "fixed-info-digest", container.firstBlockDigest)
            try xml.text("mount-image-offset", hex16(0))
            try xml.text("mount-image-size", hex16(container.start + container.size))
            try xml.text("container-offset", hex16(container.start))
            try xml.text("supplemental-offset", hex16(container.size))
        }
    }

    /// Everything is in one chunk, see ``ImageResult/parts``.
    private func describeChunks(_ xml: XmlOutput) throws {
        let all = "0xffffffffffffffff"
        let places = "0x0011"
        let total = container.start
        let parts = image.parts
        try xml.group("chunkinfo", [("size", playGoSize), ("nested", "true"), ("sdk", "0x00850000"), ("disps", places)]) {
            try xml.text("contentid", settings.contentId)
            try xml.text("languages", all, [("default", 1)])
            try xml.group("scenarios", [("num", 1), ("default", 0), ("groups", 0)]) {
                try xml.group("scenario", [("id", 0), ("type", 33), ("name", isApplication ? "Scenario #0" : "")]) {
                    for name in ["overall", "default"] { try xml.text(name, 0, [("initials", 1), ("num", 1), ("init-size", total), ("total", total)]) }
                }
            }
            try xml.group("chunks", [("num", 1), ("default", all)]) {
                let numbers = parts.indices.map(String.init).joined(separator: " ")
                try xml.text("chunk", numbers, [
                    ("id", 0), ("flag", "0x80"), ("locus", "0x03"), ("language", all), ("disps", places), ("num", parts.count), ("size", total),
                    ("name", isApplication ? "Chunk #0" : ""),
                ])
            }
            try xml.group("outers", [("num", parts.count), ("overlapped", 0), ("language-overlapped", 0)]) {
                for (i, size) in parts.enumerated() {
                    try xml.empty("outer", [("id", i), ("image", 0), ("offset", hex16(i == 0 ? 0 : parts[0])), ("size", hex16(size)), ("chunks", 1)])
                }
            }
        }
    }

    private func describeOuterImage(_ xml: XmlOutput) throws {
        let superblock = image.superblock
        let packedSize = layout.blocks.last!.end
        let seed = Array(OuterTables.plainImageSeed.utf8)
        let metadata = container.start - image.tablesOffset - Self.blockSize
        try xml.group("pfs-image", [("version", 2), ("readonly", "true"), ("offset", Self.blockSize), ("metadata", metadata)]) {
            try xml.group("sblock", [("signed", "true"), ("encrypted", "true"), ("ignore-case", "true"), ("index-size", 32), ("blocks", 1), ("backups", 0)]) {
                try describeSize(xml, image.size)
                try describeNodeList(xml, 1, 5, superblock + 1, 0)
                try xml.text("seed", "0x" + seed.toHex())
                try xml.text("icv", "0x" + image.superblockSeal.toHex())
            }
            let root: XmlOutput.Attributes = [("size", Self.blockSize), ("links", 1), ("imode", hex8(0x2000C)), ("index", superblock + 2), ("inode", 0), ("name", "")]
            try xml.group("root", root) {
                try xml.empty("file", [("size", 96), ("imode", hex8(0x2000C)), ("index", superblock + 3), ("inode", 1), ("name", "inode_flat_path_table")])
                let folder: XmlOutput.Attributes = [
                    ("size", Self.blockSize), ("links", 3), ("imode", hex8(0x0C)), ("index", image.digests.count - 1), ("inode", 2), ("name", "uroot"),
                ]
                try xml.group("dir", folder) {
                    try xml.empty("file", [
                        ("size", packedSize), ("plain", layout.end), ("comp", ratio(packedSize, layout.end, 0, layout.blocks.count)), ("imode", hex8(0x0D)),
                        ("index", range(0, image.packedBlocks)), ("inode", 3), ("name", OuterTables.imageName),
                    ])
                    try xml.empty("file", [
                        ("size", image.blockTable.count), ("imode", hex8(0x0D)), ("index", range(image.packedBlocks, superblock - image.packedBlocks)), ("inode", 4),
                        ("name", BlockTableWriter.fileName),
                    ])
                }
            }
        }
    }

    private func describeInnerImage(_ xml: XmlOutput) throws {
        let tables = layout.tables!
        let tableBlocks = layout.blocks.count - layout.firstTable
        let packedSize = packedSizeOf(layout.firstTable, tableBlocks)
        try xml.group("nested-image", [("version", 2), ("readonly", "true"), ("offset", 0)]) {
            try xml.group("sblock", [("ignore-case", "true"), ("index-size", 32), ("blocks", 1), ("backups", 0)]) {
                try describeSize(xml, layout.end)
                try describeNodeList(xml, tables.nodeBlocks, layout.nodes.count, tables.start / Self.blockSize + 1, 0x10)
            }
            try xml.empty("metadata", [
                ("size", packedSize), ("plain", tables.size), ("comp", ratio(packedSize, tables.size, layout.firstTable, tableBlocks)), ("offset", image.tablesOffset),
                ("poffset", tables.start), ("afid", layout.starts.count - 2),
            ])
            let root: XmlOutput.Attributes = [
                ("plain", Self.blockSize), ("poffset", layout.nodes[0].start), ("links", 1), ("imode", hex8(Self.tableFlags)), ("inode", 0), ("name", ""),
            ]
            try xml.group("root", root) {
                for table in layout.nodes[1..<ImageLayout.fixedNodes] {
                    try xml.empty("file", [
                        ("plain", tables.sizeOf(table)), ("poffset", table.start), ("imode", hex8(Self.tableFlags)), ("inode", table.number), ("name", table.name),
                    ])
                }
                try describeFolder(xml, layout.root)
            }
        }
    }

    private func describeFolder(_ xml: XmlOutput, _ folder: ImageFolder) throws {
        var attributes: XmlOutput.Attributes = [("plain", layout.tables.sizeOf(folder)), ("poffset", folder.start), ("links", folder.links)]
        if folder.isSystem { attributes += [("mode", "0x4168"), ("imode", hex8(Self.tableFlags))] }
        attributes += [("inode", folder.number), ("name", folder.name)]
        if folder.folders.isEmpty && folder.files.isEmpty {
            try xml.empty("dir", attributes)
            return
        }
        try xml.group("dir", attributes) {
            for child in folder.folders { try describeFolder(xml, child) }
            for file in folder.files { try describeFile(xml, file) }
        }
    }

    private func describeFile(_ xml: XmlOutput, _ file: ImageFile) throws {
        var attributes: XmlOutput.Attributes = []
        if file.size == 0 {
            attributes += [("plain", 0), ("poffset", file.start)]
        } else {
            let first = firstBlocks[file.number]
            let count = (file.size + ImageLayout.unitSize - 1) / ImageLayout.unitSize
            let size = packedSizeOf(first, count)
            attributes += [("size", size), ("plain", file.size)]
            if !file.isModule { attributes.append(("comp", ratio(size, file.size, first, count))) }
            attributes.append(("offset", layout.blocks[first].offset))
        }
        // Only sce_sys and everything below it is described with its mode.
        if file.isSystem {
            attributes += [("mode", "0x8168"), ("imode", hex8(file.isModule ? Self.systemModuleFlags : Self.systemFileFlags))]
        } else if file.isModule {
            attributes.append(("imode", hex8(Self.moduleFlags)))
        }
        attributes += [("inode", file.number), ("afid", file.id)]
        if file.size > 0 { attributes.append(("chunk", 0)) }
        attributes.append(("name", file.name))
        try xml.empty("file", attributes)
    }

    private func describeSize(_ xml: XmlOutput, _ size: Int) throws {
        try xml.text("image-size", hex16(size), [("block-size", Self.blockSize), ("num", size / Self.blockSize)])
    }

    private func describeNodeList(_ xml: XmlOutput, _ blocks: Int, _ nodes: Int, _ first: Int, _ flags: Int) throws {
        try xml.group("super-inode", [("blocks", blocks), ("inodes", nodes), ("root", 0)]) {
            try xml.empty("inode", [("size", blocks * Self.blockSize), ("links", 1), ("mode", "0x0000"), ("imode", hex8(flags)), ("index", range(first, blocks))])
        }
    }

    private func packedSizeOf(_ first: Int, _ count: Int) -> Int { layout.blocks[first..<first + count].reduce(0) { $0 + $1.packedSize } }

    /// The packed size in percent and how many of the blocks are packed.
    private func ratio(_ packed: Int, _ plain: Int, _ first: Int, _ count: Int) -> String {
        let smaller = layout.blocks[first..<first + count].reduce(0) { $1.packedSize < $1.size ? $0 + 1 : $0 }
        return "\(packed * 100 / plain)% (\(smaller)/\(count))"
    }

    private func range(_ first: Int, _ count: Int) -> String { count > 1 ? "\(first)-\(first + count - 1)" : "\(first)" }

    /// A digest has 16 bytes in every line.
    private func describe(_ xml: XmlOutput, _ name: String, _ digest: [UInt8]) throws {
        let lines = digest.chunked(16).map { line in line.map { "0x" + digits(Int($0), 2) }.joined(separator: " ") }
        try xml.text(name, "\n      " + lines.joined(separator: "\n      ") + "\n    ")
    }

    private func hex16(_ value: Int) -> String { "0x" + digits(value, 16) }

    private func hex8(_ value: Int) -> String { "0x" + digits(value, 8) }

    private func digits(_ value: Int, _ count: Int) -> String { String(value, radix: 16).padStart(count, "0") }
}
