import Foundation

/// A file in a firmware file.
struct Ps3PupEntry: Hashable {
    /// Number that tells what the file is.
    let id: Int
    /// Usual name, or the number with the ending .bin.
    let name: String
    let offset: Int
    let size: Int
}

/// PS3 firmware file (PS3UPDAT.PUP): a plain list of files. The packages inside are encrypted and stay as they are.
final class Ps3PupFile: Closeable {
    private static let headerSize = 0x30
    private static let entrySize = 0x20
    private static let maxEntries = 1024

    private let source: RandomSource
    let packageVersion: Int
    /// Build number.
    let imageVersion: Int
    let entries: [Ps3PupEntry]
    /// Text of version.txt, for example "4.92", or "".
    let version: String

    private init(_ source: RandomSource, _ name: String) throws {
        let head = try source.readUpTo(0, Self.headerSize)
        if !head.hasAt(0, "SCEUF\u{0}\u{0}\u{0}") || head.count < Self.headerSize { throw UserException(t("{0} is not a PS3 firmware file.", name)) }
        let count = head.i64be(24)
        if !(1...Self.maxEntries).contains(count) || Self.headerSize + count * Self.entrySize > source.size { throw Self.damaged() }
        let table = try source.readAt(Self.headerSize, count * Self.entrySize)
        let entries = try (0..<count).map { i in
            let at = i * Self.entrySize
            let entry = Ps3PupEntry(id: table.i64be(at), name: Self.nameOf(table.i64be(at)), offset: table.i64be(at + 8), size: table.i64be(at + 16))
            if entry.offset < 0 || entry.offset > source.size || entry.size < 0 || entry.size > source.size - entry.offset { throw Self.damaged() }
            return entry
        }
        self.source = source
        self.entries = entries
        packageVersion = head.i64be(8)
        imageVersion = head.i64be(16)
        guard let file = entries.first(where: { $0.id == 0x100 }), (1...255).contains(file.size) else {
            version = ""
            return
        }
        let text = try source.readAt(file.offset, file.size).text(encoding: .ascii).replacingOccurrences(of: "\u{FFFD}", with: "?")
        version = text.lines()[0].trimmingCharacters(in: CharacterSet(charactersIn: "\u{0} "))
    }

    static func open(_ file: StorageFile) throws -> Ps3PupFile {
        let source = try file.open()
        do {
            return try Ps3PupFile(source, file.name)
        } catch {
            source.close()
            throw error
        }
    }

    /// Writes all files into a folder.
    /// - Parameter extractArchives: Also extracts the TAR archives into folders with their name.
    func extract(_ folder: StorageFolder, _ extractArchives: Bool, _ operation: Operation) throws {
        let total = entries.reduce(0) { $0 + $1.size }
        try folder.requireSpace(extractArchives ? total * 2 : total)
        let copying = extractArchives ? operation.part(0, 0.6) : operation
        var done = 0
        for entry in entries {
            try folder.write(entry.name) {
                try source.copyTo($0, copying, position: entry.offset, count: entry.size, doneBefore: done, total: max(1, total), status: t("Unpacking {0}", entry.name))
            }
            operation.log("\(hex(entry.id, digits: 3).lowercased())  \(entry.name), \(ByteSize.format(entry.size))")
            done += entry.size
        }
        if !extractArchives { return }
        let archives = entries.filter { FileNames.ending($0.name) == ".tar" && $0.size > 0 }
        for (i, archive) in archives.enumerated() {
            let name = FileNames.stem(archive.name)
            let step = operation.part(0.6 + 0.4 * Double(i) / Double(archives.count), 0.6 + 0.4 * Double(i + 1) / Double(archives.count))
            let files = try TarArchive.extract(source.slice(archive.offset, archive.size), archive.name, folder.folder(name), step)
            operation.log(t(files, "{0}: {1} file extracted into the folder {2}", "{0}: {1} files extracted into the folder {2}", archive.name, files, name))
        }
    }

    func close() { source.close() }

    private static func nameOf(_ id: Int) -> String {
        switch id {
        case 0x100: "version.txt"
        case 0x101: "license.txt"
        case 0x102: "promo_flags.txt"
        case 0x103: "update_flags.txt"
        case 0x104: "patch_build.txt"
        case 0x200: "ps3swu.self"
        case 0x201: "vsh.tar"
        case 0x202: "dots.txt"
        case 0x203: "patch_data.pkg"
        case 0x300: "update_files.tar"
        case 0x501: "spkg_hdr.tar"
        case 0x601: "ps3swu2.self"
        default: hex(id).lowercased() + ".bin"
        }
    }

    private static func damaged() -> UserException { UserException(t("The firmware file is damaged or incomplete.")) }
}

/// Extracts firmware files of the PS3.
enum Ps3PupExtractor {
    /// Version, size and number of files, for example "Firmware 4.92, 197.3 MB, 9 files". Fails for other files.
    static func describe(_ file: StorageFile) throws -> String {
        try use(Ps3PupFile.open(file)) { Texts.listOf([t("Firmware {0}", $0.version), ByteSize.format(file.size), Counts.files($0.entries.count)]) }
    }

    /// Writes all files of the firmware into a folder.
    /// - Parameter extractArchives: Also extracts the TAR archives inside. The packages of the firmware, such as CORE_OS_PACKAGE.pkg, are in update_files.tar.
    static func extract(_ file: StorageFile, _ folder: StorageFolder, _ extractArchives: Bool, _ operation: Operation) throws -> Outcome {
        try use(Ps3PupFile.open(file)) { pup in
            try pup.extract(folder, extractArchives, operation)
            let count = pup.entries.count
            return Outcome(message: t(count, "Firmware {0} was unpacked: {1} file.", "Firmware {0} was unpacked: {1} files.", pup.version, count), files: [folder])
        }
    }
}
