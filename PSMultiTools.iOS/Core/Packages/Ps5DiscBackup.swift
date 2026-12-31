// The parts of a package in app.json are read as in LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
import Foundation

/// The list of a disc backup.
struct Ps5DiscList: CustomStringConvertible {
    /// Its path in the folder that was searched, for example "app/PPSA00000/app.json".
    let path: String
    /// The file app.json.
    let file: StorageFile
    /// The folder with the list, the parts and the checksums.
    let folder: StorageFolder

    var description: String { path }
}

/// The copy of a PS5 disc: the parts of a package, the list app.json and the checksums app.crc.
///
/// The package of a disc ends with its container. The list has the SHA3-256 of the header of this container, which has the hashes of all entries, and the
/// SHA-256 of app.crc. This file has a CRC-32C for every 64 KiB of the package. Only this one finds damage in the files of the app.
final class Ps5DiscBackup {
    private struct Piece {
        let file: StorageFile
        let size: Int
    }

    private struct ManifestPiece {
        let disc: Int
        let offset: Int
        let size: Int
        let path: [String]
        /// Some lists have the address that the file came from instead of its name.
        let name: String

        init(disc: Int, offset: Int, size: Int, url: String) {
            self.disc = disc
            self.offset = offset
            self.size = size
            let parts = url.replacingOccurrences(of: "\\", with: "/").components(separatedBy: "/")
            path = parts.filter { !$0.isEmpty }
            name = parts[parts.count - 1]
        }
    }

    private struct Manifest {
        let size: Int
        let digest: String
        let pieces: [ManifestPiece]
        let checksumsHash: String
        let checksumsUrl: String
    }

    private static let listName = "app.json"
    /// The copy of a complete disc has the list in app/PPSA00000.
    private static let mostFolders = 3
    private static let largestList = 1 << 20
    private static let headerSize = 0xFE0

    private let manifest: Manifest
    private let pieces: [Piece]
    private let checksumsFile: StorageFile?

    private init(_ manifest: Manifest, _ pieces: [Piece], _ checksumsFile: StorageFile?) {
        self.manifest = manifest
        self.pieces = pieces
        self.checksumsFile = checksumsFile
    }

    /// The parts of the package in their order.
    var parts: [StorageFile] { pieces.map(\.file) }

    /// Size of the complete package.
    var size: Int { pieces.reduce(0) { $0 + $1.size } }

    /// False when app.crc is missing. Then nothing tells whether the parts are right.
    var hasChecksums: Bool { checksumsFile != nil }

    /// All parts as one package. Nothing is copied.
    func openPackage() throws -> RandomSource {
        var files: [RandomSource] = []
        do {
            let parts = try pieces.map { piece in
                let file = try piece.file.open()
                files.append(file)
                return try file.slice(0, piece.size)
            }
            return PiecesSource(JoinedSource(parts), files)
        } catch {
            files.forEach { $0.close() }
            throw error
        }
    }

    /// The content ID of the app, "" when it cannot be read.
    func readContentId() throws -> String { try readContainer { $1.header?.contentId } ?? "" }

    /// Compares every part with the checksums.
    func check(_ operation: Operation) throws -> CheckReport {
        var lines: [CheckLine] = []
        if let checksums = try readChecksums() {
            var damaged = [[Int]](repeating: [], count: pieces.count)
            try operation.report(0, size, text: t("Comparing the checksums"))
            try use(openPackage()) { source in
                try Ps5ChunkChecksums.compare(source, checksums, nil, operation) { chunk in
                    let (piece, place) = locate(chunk)
                    damaged[piece].append(place)
                }
            }
            for (i, piece) in pieces.enumerated() { lines.append(describe(piece.file, damaged[i])) }
        } else {
            lines.append(CheckLine(state: .unknown, name: "app.crc", text: t("The file with the checksums is missing.")))
        }
        let isDamaged = lines.contains { $0.state == .wrong }
        // In a damaged package the list cannot be compared.
        if !isDamaged {
            if try isOwnList() {
                lines.insert(CheckLine(state: .right, name: Self.listName, text: t("The list belongs to this package.")), at: 0)
            } else {
                let text = hasChecksums ? t("The list belongs to another package.") : t("The list belongs to another package, or a part is damaged.")
                lines.insert(CheckLine(state: .wrong, name: Self.listName, text: text), at: 0)
            }
        }

        for line in lines { operation.log(Texts.titled(line.name, line.text)) }
        if isDamaged { return CheckReport(state: .wrong, summary: t("The backup is damaged."), lines: lines) }
        if lines[0].state == .wrong { return CheckReport(state: .wrong, summary: t("app.json does not match the parts."), lines: lines) }
        if hasChecksums { return CheckReport(state: .right, summary: t("The backup is complete and undamaged."), lines: lines) }
        return CheckReport(state: .warning, summary: t("All parts are there. Without app.crc there is no way to tell whether they are undamaged."), lines: lines)
    }

    /// Writes the complete package. With app.crc every part is checked on the way, and a damaged one stops the work.
    func join(_ target: StorageFolder, _ name: String, _ operation: Operation) throws -> StorageFile {
        if let existing = try target.find(name), pieces.contains(where: { $0.file.identity == existing.identity }) {
            throw UserException(t("The new package cannot have the name of a part. Choose another name."))
        }
        try target.requireSpace(size)
        for piece in pieces { operation.log(Texts.listOf([piece.file.name, ByteSize.format(piece.file.size)])) }
        let checksums = try readChecksums()
        try operation.report(0, size, text: t("Joining the parts"))
        return try use(openPackage()) { source in
            try target.write(name) { output in
                guard let checksums else { return try source.copyTo(output, operation) }
                try Ps5ChunkChecksums.compare(source, checksums, output, operation) { chunk in
                    let (piece, place) = locate(chunk)
                    throw FormatException(t(mark("LibProsperoPkg", "{0} is damaged at 0x{1}. Copy it from the disc again."), pieces[piece].file.name, hex(place)))
                }
            }
        }
    }

    private func describe(_ part: StorageFile, _ places: [Int]) -> CheckLine {
        if places.isEmpty { return CheckLine(state: .right, name: part.name, text: t("Undamaged ({0}).", ByteSize.format(part.size))) }
        let count = Texts.number(places.count)
        let first = ByteSize.format(places[0])
        let text: String
        if places.count == 1 {
            text = places[0] == 0 ? t("Damaged at the start.") : t("Damaged after {0}.", first)
        } else if places[0] == 0 {
            text = t(places.count, "Damaged in {0} place. The first one is at the start.", "Damaged in {0} places. The first one is at the start.", count)
        } else {
            text = t(places.count, "Damaged in {0} place, the first one after {1}.", "Damaged in {0} places, the first one after {1}.", count, first)
        }
        return CheckLine(state: .wrong, name: part.name, text: Texts.sentences(text, t("Copy this file from the disc again.")))
    }

    /// The number of the part with a chunk, and the place of the chunk in this file.
    private func locate(_ chunk: Int) -> (piece: Int, place: Int) {
        var place = chunk * Ps5ChunkChecksums.chunkSize
        var piece = 0
        while place >= pieces[piece].size {
            place -= pieces[piece].size
            piece += 1
        }
        return (piece, place)
    }

    private func isOwnList() throws -> Bool {
        let digest = try readContainer { source, container in container.header == nil ? nil : Sha3.hash(try source.part(container.offset, Self.headerSize)).toHex() }
        return digest?.equalsIgnoreCase(manifest.digest) == true
    }

    /// Nil when the container is damaged or missing.
    private func readContainer(_ block: (RandomSource, Ps5Container) throws -> String?) throws -> String? {
        do {
            return try use(openPackage()) { source in
                let source = ReadAheadSource.of(source)
                return try block(source, Ps5Container.read(source))
            }
        } catch let error where error is UserException || error is EOFException {
            return nil
        }
    }

    private func readChecksums() throws -> [Int]? {
        guard let file = checksumsFile else { return nil }
        let data = try file.readAll()
        if !manifest.checksumsHash.isEmpty && !sha256(data).toHex().equalsIgnoreCase(manifest.checksumsHash) {
            throw FormatException(t(mark("LibProsperoPkg", "{0} is damaged. Copy it from the disc again."), file.name))
        }
        let checksums = try Ps5ChunkChecksums.parse(data)
        let needed = (size + Ps5ChunkChecksums.chunkSize - 1) / Ps5ChunkChecksums.chunkSize
        if checksums.count != needed {
            throw FormatException(t(mark("LibProsperoPkg", "{0} belongs to another package. It has {1} checksums instead of {2}."),
                                    file.name, Texts.number(checksums.count), Texts.number(needed)))
        }
        return checksums
    }

    /// The lists of all backups in a folder, for example in the copy of a disc.
    static func find(_ folder: StorageFolder, operation: Operation? = nil) throws -> [Ps5DiscList] {
        var found: [Ps5DiscList] = []
        try collect(folder, "", 0, &found, operation)
        return found.sortedBy { $0.path.lowercased() }
    }

    private static func collect(_ folder: StorageFolder, _ path: String, _ depth: Int, _ found: inout [Ps5DiscList], _ operation: Operation?) throws {
        try operation?.throwIfCancelled()
        for entry in try folder.list() {
            if let entry = entry as? StorageFolder, depth < mostFolders { try collect(entry, path + entry.name + "/", depth + 1, &found, operation) }
            if let entry = entry as? StorageFile, entry.name.equalsIgnoreCase(listName), isList(entry) {
                found.append(Ps5DiscList(path: path + entry.name, file: entry, folder: folder))
            }
        }
    }

    /// True for a list with the parts of a package. Other programs have files with this name, too.
    static func isList(_ file: StorageFile) -> Bool { file.size <= largestList && (try? readManifest(file))?.pieces.isEmpty == false }

    static func open(_ list: Ps5DiscList) throws -> Ps5DiscBackup { try open(list.file, list.folder) }

    /// - Parameters:
    ///   - list: The file app.json.
    ///   - folder: The folder with the list and the parts.
    static func open(_ list: StorageFile, _ folder: StorageFolder) throws -> Ps5DiscBackup {
        let manifest = try readManifest(list)
        if manifest.pieces.isEmpty { throw FormatException(t(mark("LibProsperoPkg", "app.json names no parts."))) }

        // The pieces must follow each other without a gap, and every file must have all of its bytes. Otherwise the data behind it would be at the wrong place.
        var offset = 0
        var pieces: [Piece] = []
        for piece in manifest.pieces.sortedBy(\.offset) {
            guard let file = try findFile(folder, piece.path, piece.name) else { throw missing(piece, manifest) }
            let length = file.size
            let size = piece.size > 0 ? piece.size : length
            if length < size {
                throw FormatException(t(mark("LibProsperoPkg", "{0} is not complete. It has {1} of {2} bytes."), piece.name, Texts.number(length), Texts.number(size)))
            }
            if piece.offset != offset {
                throw FormatException(t(mark("LibProsperoPkg", "The parts in app.json do not follow each other. {0} starts at {1} instead of {2}."),
                                        piece.name, Texts.number(piece.offset), Texts.number(offset)))
            }
            offset += size
            pieces.append(Piece(file: file, size: size))
        }
        if manifest.size > 0 && offset != manifest.size {
            throw FormatException(t(mark("LibProsperoPkg", "All parts together have {0} bytes, but the package needs {1}. app.json is not complete."),
                                    Texts.number(offset), Texts.number(manifest.size)))
        }
        let checksums = ManifestPiece(disc: 0, offset: 0, size: 0, url: manifest.checksumsUrl)
        return Ps5DiscBackup(manifest, pieces, try findFile(folder, checksums.path, checksums.name))
    }

    /// Finds a file next to app.json. Some copies of a disc have all names in capital letters.
    private static func findFile(_ folder: StorageFolder, _ path: [String], _ name: String) throws -> StorageFile? {
        if name.isEmpty || name == "." || name == ".." { return nil }
        if !path.contains("."), !path.contains(".."), let exact = try folder.fileAt(path.joined(separator: "/")) { return exact }
        return try folder.find(name) as? StorageFile
    }

    private static func missing(_ piece: ManifestPiece, _ manifest: Manifest) -> UserException {
        if piece.name.isEmpty { return FormatException(t(mark("LibProsperoPkg", "A part in app.json has no name."))) }
        // The first disc has the number 0.
        if manifest.pieces.contains(where: { $0.disc != piece.disc }) {
            return UserException(t(mark("LibProsperoPkg", "{0} is missing. It is on disc {1}."), piece.name, piece.disc + 1))
        }
        return UserException(t(mark("LibProsperoPkg", "{0} is missing."), piece.name))
    }

    private static func readManifest(_ file: StorageFile) throws -> Manifest {
        let text = try file.readAll(maxSize: largestList).text()
        let value = try JsonText.parse(text) { FormatException(t(mark("LibProsperoPkg", "{0} is damaged. {1}"), file.name, t("Check line {0}.", $0))) }
        guard let root = value.object else { throw FormatException(t(mark("LibProsperoPkg", "app.json has no values."))) }
        let pieces = root.list("pieces").compactMap(\.object).map { piece in
            // A damaged number must not lead to one that is too large to count on.
            let disc = Int(Int32(truncatingIfNeeded: number(piece, "discNumber")))
            return ManifestPiece(disc: disc, offset: number(piece, "fileOffset"), size: number(piece, "fileSize"), url: string(piece, "url"))
        }
        return Manifest(size: number(root, "originalFileSize"), digest: string(root, "packageDigest"), pieces: pieces,
                        checksumsHash: string(root, "playgoChunkCrcHashValue"), checksumsUrl: string(root, "playgoChunkCrcUrl"))
    }

    private static func number(_ object: JsonObject, _ key: String) -> Int {
        if case let .word(word)? = object[key] { Int(word) ?? 0 } else { 0 }
    }

    private static func string(_ object: JsonObject, _ key: String) -> String {
        if case let .text(text)? = object[key] { text } else { "" }
    }
}

/// The joined parts of a package. Closing it closes their files.
private final class PiecesSource: RandomSource {
    private let source: RandomSource
    private let files: [RandomSource]

    init(_ source: RandomSource, _ files: [RandomSource]) {
        self.source = source
        self.files = files
    }

    var size: Int { source.size }

    func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int { try source.read(position, buffer, count) }

    func close() { files.forEach { $0.close() } }
}
