import Foundation

/// A table with details of a package. Each row has one text for each column.
struct Ps5PackageTable: Hashable {
    let title: String
    let columns: [String]
    let rows: [[String]]
}

/// The tables of a package. The entries come from the package itself. All others are in the configuration of the publishing tools (pfsimage.xml), which only
/// packages for debug mode have in a readable form.
enum Ps5PackageTables {
    static let configurationPath = "common/etc/pfsimage.xml"

    /// The title of a column and the attribute with its value.
    private struct Column {
        let title: String
        let attribute: String

        init(_ title: String, _ attribute: String) {
            self.title = title
            self.attribute = attribute
        }
    }

    private static let fileColumns = [
        Column(mark("Size"), "size"), Column(mark("Unpacked"), "plain"), Column(mark("Compression"), "comp"), Column(mark("Mode"), "imode"),
        Column(mark("Index"), "index"), Column(mark("Node"), "inode"), Column(mark("Name"), "name"),
    ]
    private static let folderColumns = [
        Column(mark("Size"), "size"), Column(mark("Links"), "links"), Column(mark("Mode"), "imode"),
        Column(mark("Index"), "index"), Column(mark("Node"), "inode"), Column(mark("Name"), "name"),
    ]

    /// The parts of the configuration with simple values, in the order of the table.
    private static let detailParts = ["config", "params", "digests", "container", "mount-image"]

    /// The text of the configuration, nil when the package has none.
    static func readConfiguration(_ package: Ps5Package) throws -> String? { try package.readSupplement(configurationPath)?.text().trimMarks() }

    /// All tables that have content. The entries are always the first one.
    static func read(_ package: Ps5Package, _ configuration: String?) throws -> [Ps5PackageTable] {
        let rows = package.entries.map { ["0x" + hex($0.offset, digits: 8), String($0.size), $0.isEncrypted ? t("Yes") : "", $0.name] }
        let entries = Ps5PackageTable(title: t("Entries"), columns: [t("Offset"), t("Size"), t("Encrypted"), t("Name")], rows: rows)
        return try [entries] + (configuration.map { try parse($0) } ?? [])
    }

    /// Reads the configuration. Missing parts and values are left out, they never stop the others.
    static func parse(_ configuration: String) throws -> [Ps5PackageTable] {
        let scenarios = Collector(t("Scenarios"), [Column(mark("ID"), "id"), Column(mark("Type"), "type"), Column(mark("Name"), "name")])
        let chunks = Collector(t("Chunks"), [
            Column(mark("ID"), "id"), Column(mark("Flag"), "flag"), Column("Locus", "locus"), Column(mark("Language"), "language"), Column("Disps", "disps"),
            Column(mark("Count"), "num"), Column(mark("Size"), "size"), Column(mark("Name"), "name"), Column(mark("Value"), ""),
        ])
        let outers = Collector("Outers", [
            Column(mark("ID"), "id"), Column(mark("Image"), "image"), Column(mark("Offset"), "offset"), Column(mark("Size"), "size"), Column(mark("Chunks"), "chunks"),
        ])
        let files = Collector(t("Files in the image"), fileColumns)
        let folders = Collector(t("Folders in the image"), folderColumns)
        let nestedFiles = Collector(t("Files in the nested image"), fileColumns)
        let nestedFolders = Collector(t("Folders in the nested image"), folderColumns)
        var details: [String: [[String]]] = [:]

        try XmlText.read(configuration, { t("The configuration in the package is damaged.") }, start: { element in
            switch element.name {
            case "scenario": if element.isAt("chunkinfo", "scenarios", "scenario") { scenarios.add(element) }
            case "outer": if element.isAt("chunkinfo", "outers", "outer") { outers.add(element) }
            case "file": if isInImage(element, "pfs-image") { files.add(element) } else if isInImage(element, "nested-image") { nestedFiles.add(element) }
            case "dir": if isInImage(element, "pfs-image") { folders.add(element) } else if isInImage(element, "nested-image") { nestedFolders.add(element) }
            default: break
            }
            if element.isAt("chunkinfo", "chunks", "chunk") || partOf(element) != nil { element.keepsText = true }
        }, end: { element in
            if element.isAt("chunkinfo", "chunks", "chunk") { chunks.add(element) }
            if !element.hasElements, let part = partOf(element) { details[part, default: []].append([part, element.name, compact(element.text)]) }
        })
        let values = Ps5PackageTable(title: t("Details"), columns: [t("Part"), t("Name"), t("Value")], rows: detailParts.flatMap { details[$0] ?? [] })
        return ([scenarios, chunks, outers, files, folders, nestedFiles, nestedFolders].map(\.table) + [values]).filter { !$0.rows.isEmpty }
    }

    private final class Collector {
        private let title: String
        private let columns: [Column]
        private var rows: [[String]] = []

        init(_ title: String, _ columns: [Column]) {
            self.title = title
            self.columns = columns
        }

        func add(_ element: XmlElement) {
            rows.append(columns.map { column in
                switch column.attribute {
                case "": element.text.trim()
                case "name": pathOf(element)
                default: element.attribute(column.attribute)
                }
            })
        }

        var table: Ps5PackageTable { Ps5PackageTable(title: title, columns: columns.map { t($0.title) }, rows: rows) }
    }

    /// The part of the configuration that has the element as one of its values. Nil for all other elements.
    private static func partOf(_ element: XmlElement) -> String? {
        guard let part = element.parent, part.level == 2, detailParts.contains(part.name) else { return nil }
        return part.name
    }

    private static func isInImage(_ element: XmlElement, _ image: String) -> Bool {
        var parent = element.parent
        while let folder = parent {
            if folder.isAt(image, "root") { return true }
            parent = folder.parent
        }
        return false
    }

    /// Name with all folders above it.
    private static func pathOf(_ element: XmlElement) -> String {
        var names = [element.attribute("name")]
        var parent = element.parent
        while let folder = parent, folder.name == "dir" {
            names.append(folder.attribute("name"))
            parent = folder.parent
        }
        return names.reversed().joined(separator: "/")
    }

    /// Checksums are written as "0x8e 0xcf ..." over two lines.
    private static func compact(_ value: String) -> String {
        let text = oneLine(value)
        let parts = text.components(separatedBy: " ")
        return parts.count > 4 && parts.allSatisfy { $0.utf8.count == 4 && $0.hasPrefix("0x") } ? parts.map { $0.dropFirst(2) }.joined().uppercased() : text
    }
}
