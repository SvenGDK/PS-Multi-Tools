import Foundation

/// What ``Ps3IsoTools/patch(_:_:_:)`` has changed.
struct Ps3PatchResult {
    let parametersChanged: Bool
    let programs: [String]
}

/// Extracts PS3 disc images and changes the firmware they ask for.
enum Ps3IsoTools {
    /// Firmware versions a disc can be changed to.
    static let patchVersions = ["4.21", "4.25", "4.30", "4.31", "4.40", "4.41", "4.46", "4.50", "4.53", "4.55", "4.60"]

    /// Programs up to this version can be changed.
    private static let highestVersion = 49_000

    /// Smaller files are read together with their neighbours.
    private static let smallFile = 1 << 20

    /// Extracts all files and returns their number.
    /// - Parameters:
    ///   - folder: Folder for the content.
    ///   - splitLargeFiles: Writes files over 4 GB in parts (.66600, .66601 ...) for FAT32 drives. Backup managers read such games.
    static func extract(_ iso: Ps3Iso, _ folder: StorageFolder, _ splitLargeFiles: Bool, _ operation: Operation) throws -> Int {
        try operation.begin(t("Reading the file list"))
        let entries = try iso.allEntries()
        let total = entries.reduce(0) { $0 + $1.size }
        try folder.requireSpace(total)
        let oldParts = try findOldParts(folder, entries, operation)
        let writer = FolderWriter(folder)
        for entry in entries where entry.isFolder {
            try operation.throwIfCancelled()
            try writer.folder(entry.path)
        }

        var done = 0
        var count = 0
        let small = CachedSource(source: iso.data, blockSize: smallFile, mostBlocks: 2)
        // Reading in the order of the disc is faster than in the order of the names.
        for entry in entries.filter({ !$0.isFolder }).sortedBy(\.firstSector) {
            let source = entry.size < smallFile ? entry.openIn(small) : iso.openFile(entry)
            let place = try placeOf(entry)
            var parts = 0
            if splitLargeFiles && entry.size >= SplitFiles.gameFileLimit {
                parts = try extractInParts(source, writer, entry, operation, done, total)
                // An earlier extraction may have written the complete file.
                try folder.fileAt(place)?.delete()
            } else {
                try writer.write(entry.path) {
                    try source.copyTo($0, operation, count: entry.size, doneBefore: done, total: max(1, total), status: t("Extracting {0}", entry.name))
                }
            }
            for old in oldParts[place.lowercased()] ?? [] where old.number >= parts { try old.file.delete() }
            operation.log(Texts.listOf([entry.path, ByteSize.format(entry.size)]))
            done += entry.size
            count += 1
        }
        try operation.report(1, 1)
        return count
    }

    /// The parts of split files that an earlier extraction has left in a folder, by the place of the complete file in small letters. Backup managers would read them
    /// together with the new files. Files of the image itself can have such a name, too, and are no old parts.
    private static func findOldParts(_ folder: StorageFolder, _ entries: [DiscEntry], _ operation: Operation) throws -> [String: [(number: Int, file: StorageFile)]] {
        let own = Set(try entries.map { try placeOf($0).lowercased() })
        var parts: [String: [(number: Int, file: StorageFile)]] = [:]
        func search(_ folder: StorageFolder, _ prefix: String) throws {
            try operation.throwIfCancelled()
            for entry in try folder.list() {
                let place = prefix + entry.name.lowercased()
                if let folder = entry as? StorageFolder {
                    // Nothing is written into other folders, so they do not matter.
                    if own.contains(place) { try search(folder, place + "/") }
                } else if let file = entry as? StorageFile, !own.contains(place), let part = SplitFiles.gamePartOf(place) {
                    parts[part.whole, default: []].append((part.number, file))
                }
            }
        }
        try search(folder, "")
        return parts
    }

    /// The path of a file below the target folder. Names that a drive cannot store look different there.
    private static func placeOf(_ entry: DiscEntry) throws -> String { try FileNames.partsInside(entry.path).joined(separator: "/") }

    /// Returns the number of parts.
    private static func extractInParts(
        _ source: RandomSource, _ writer: FolderWriter, _ entry: DiscEntry, _ operation: Operation, _ done: Int, _ total: Int
    ) throws -> Int {
        var count = 0
        for (part, position) in stride(from: 0, to: entry.size, by: SplitFiles.gameFilePartSize).enumerated() {
            let length = min(SplitFiles.gameFilePartSize, entry.size - position)
            let status = t("Extracting {0}, part {1}", entry.name, part + 1)
            try writer.write("\(entry.path).666\(two(part))") {
                try source.copyTo($0, operation, position: position, count: length, doneBefore: done + position, total: total, status: status)
            }
            count += 1
        }
        return count
    }

    /// Changes the required firmware in PARAM.SFO and in the plain header of all programs when it is higher than `version`.
    /// Nothing is written when one of the programs cannot be changed.
    /// - Parameters:
    ///   - iso: An image that was opened for writing.
    ///   - version: One of ``patchVersions``, for example "4.21".
    static func patch(_ iso: Ps3Iso, _ version: String, _ operation: Operation) throws -> Ps3PatchResult {
        if iso.isEncrypted == true { throw UserException(t("The image is encrypted. Decrypt it first, then change the firmware version.")) }
        let numbers = version.split(separator: ".").map { Int($0)! }
        let firmware = numbers[0] * 10_000 + numbers[1] * 100
        let text = "\(two(numbers[0])).\(two(numbers[1]))00"

        try operation.begin(t("Reading the programs"))
        var changes: [Change] = []
        var programs: [String] = []
        var parameters = false
        let entries = try iso.allEntries().filter { !$0.isFolder }
        for (i, entry) in entries.enumerated() {
            try operation.report(i, entries.count, text: entry.path)
            if entry.name.equalsIgnoreCase("PARAM.SFO") {
                guard let field = try findVersionField(iso, entry, text) else { continue }
                changes.append(Change(position: field.position, data: text.utf8Bytes, message: t("{0}: {1} becomes {2}", entry.path, field.old, text)))
                parameters = true
            } else if isProgram(entry.name) {
                guard let program = try readFirmware(iso, entry), program.firmware > firmware else { continue }
                if program.firmware > highestVersion {
                    throw UserException(t("{0} needs firmware {1}. Programs for firmware above 4.90 cannot be changed.", entry.path, program.firmwareText))
                }
                var data = bytes(8)
                data.putI64be(0, firmware)
                let message = t("{0}: {1} becomes {2}", entry.path, program.firmwareText, version)
                changes.append(Change(position: try positionOf(entry, program.position), data: data, message: message))
                programs.append(entry.path)
            }
        }

        try operation.throwIfCancelled()
        for change in changes {
            try iso.write(change.position, change.data)
            operation.log(change.message)
        }
        try operation.report(1, 1)
        return Ps3PatchResult(parametersChanged: parameters, programs: programs)
    }

    private struct Change {
        let position: Int
        let data: [UInt8]
        let message: String
    }

    private static func isProgram(_ name: String) -> Bool { name.equalsIgnoreCase("EBOOT.BIN") || [".self", ".sprx"].contains(FileNames.ending(name)) }

    /// The position of PS3_SYSTEM_VER in the image when its value is higher than the wanted one.
    private static func findVersionField(_ iso: Ps3Iso, _ entry: DiscEntry, _ wanted: String) throws -> (position: Int, old: String)? {
        if entry.size > 1 << 20 { return nil }
        let data = try entry.readFrom(iso.data, entry.size)
        guard let field = SfoFile.tryParse(data)?.find("PS3_SYSTEM_VER"), !field.isNumber, field.text > wanted, field.maxLength >= wanted.utf8.count else { return nil }
        // The value table is searched, so everything else in the file stays as it is.
        return (try positionOf(entry, offsetOf(data, "PS3_SYSTEM_VER")), field.text)
    }

    /// Position of a value in PARAM.SFO. The file was read before, so its tables are not damaged.
    private static func offsetOf(_ sfo: [UInt8], _ key: String) throws -> Int {
        let keys = sfo.u32le(8)
        for i in 0..<sfo.u32le(16) {
            let index = 20 + i * 16
            if sfo.zeroTerminated(keys + sfo.u16le(index), 64) == key { return sfo.u32le(12) + sfo.u32le(index + 12) }
        }
        throw UserException(t("The PARAM.SFO file is damaged."))
    }

    private static func readFirmware(_ iso: Ps3Iso, _ entry: DiscEntry) throws -> ProgramFirmware? {
        let source = iso.openFile(entry)
        // Unsigned programs and other files with these names have nothing to change.
        if try entry.size < 0x70 || !source.readAt(0, 4).hasAt(0, "SCE\u{0}") { return nil }
        return try ProgramFirmware.read(CachedSource(source: source))
    }

    private static func positionOf(_ entry: DiscEntry, _ offset: Int) throws -> Int {
        var left = offset
        for part in entry.parts {
            if left < part.length { return part.offset + left }
            left -= part.length
        }
        throw EOFException()
    }
}

/// The firmware that a signed PS3 program (SELF, SPRX, EBOOT.BIN) asks for. It is in the readable header, encrypted parts are not touched.
private struct ProgramFirmware {
    private static let maxHeaders = 512

    /// Required firmware as decimal number: 42100 for 4.21.
    let firmware: Int
    /// Position of its 8 bytes in the program.
    let position: Int

    var firmwareText: String { (10_000..<100_000).contains(firmware) ? "\(firmware / 10_000).\(two(firmware % 10_000 / 100))" : "" }

    /// Nil when the program states no firmware. Fails for damaged programs, because nothing may be changed in them.
    static func read(_ file: RandomSource) throws -> ProgramFirmware? {
        do {
            try check(file)
            return try find(file)
        } catch let error as EOFException {
            throw UserException(t("The program is damaged or incomplete: its header points outside of the file."), cause: error)
        }
    }

    private static func check(_ file: RandomSource) throws {
        let head = try file.readAt(0, 0x70)
        try SelfFile.checkKind(head)
        _ = try file.readAt(head.i64be(0x28), 0x18)
        let elf = try file.readAt(head.i64be(0x30), 0x40)
        if !elf.hasAt(0, "\u{7F}ELF") { throw UserException(t("The program is damaged: it has no ELF header.")) }
        let is64Bit = elf[4] == 2
        let count = min(elf.u16be(is64Bit ? 56 : 44), maxHeaders)
        let size = max(is64Bit ? 0x38 : 0x20, elf.u16be(is64Bit ? 54 : 42))
        try requireInside(file, head.i64be(0x38), count * size)
        if head.i64be(0x48) != 0 { try requireInside(file, head.i64be(0x48), count * 0x20) }
    }

    /// Looks through the additional data. The block with the number 2 has digests and the required firmware.
    private static func find(_ file: RandomSource) throws -> ProgramFirmware? {
        let head = try file.readAt(0, 0x70)
        let start = head.i64be(0x58)
        let end = head.i64be(0x60)
        var position = 0
        var found: ProgramFirmware?
        // The numbers of a damaged program can be anything, so sums must not stop the app.
        for _ in 0..<32 {
            if end &- position < 16 { return found }
            let block = try file.readAt(start &+ position, 8)
            let size = block.u32be(4)
            if size < 16 || size > end &- position || size > 1 << 16 { return found }
            try requireInside(file, start &+ position, size)
            if found == nil && block.u32be(0) == 2 && size >= 0x40 {
                let place = start &+ position &+ 0x38
                let value = try file.readAt(place, 8).i64be(0)
                if value == 0 { return nil }
                found = ProgramFirmware(firmware: value, position: place)
            }
            position += size
        }
        return found
    }

    private static func requireInside(_ file: RandomSource, _ offset: Int, _ count: Int) throws {
        if offset < 0 || offset > file.size - count { throw EOFException() }
    }
}
