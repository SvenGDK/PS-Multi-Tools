import Foundation

/// A file in a PAK archive.
struct PakEntry {
    /// Name as stored, with "/" or "\" between folders.
    let path: String
    /// Four letters that name the kind of the file.
    let ident: String
    /// Position of the data in the archive.
    let offset: Int
    let size: Int
    /// Checksum of the plain data.
    let crc32: Int
    let flags: UInt32

    var isEncrypted: Bool { flags & PakArchive.fileEncrypted != 0 }

    var crc32Text: String { hex(crc32, digits: 8) }
}

/// A line of a manifest: which file goes into an archive and with which letters.
struct PakSource {
    let path: String
    let ident: String
}

/// PAK archives of the PS2 utility discs and PSX update discs of Sony. The format is that of PAKerUtility 1.01.
final class PakArchive: Closeable {
    static let fileEncrypted: UInt32 = 1 << 31
    private static let headerEncrypted = 0x200
    private static let headerSize = 16
    private static let entrySize = 0x120
    private static let nameSize = 255
    private static let newBlockSize = 2048
    private static let maxEntries = 100_000
    private static let maxLevels = 8
    private static let maxManifestSize = 32 << 20

    /// Folders that are looked through for the start of the names in a manifest.
    private static let maxSearchedFolders = 1000

    /// A multiple of four bytes, as the cipher needs it.
    private static let bufferSize = 1 << 18

    let entries: [PakEntry]
    let blockSize: Int
    private let file: StorageFile
    private let data: RandomSource

    private init(_ file: StorageFile, _ data: RandomSource, _ entries: [PakEntry], _ blockSize: Int) {
        self.file = file
        self.data = data
        self.entries = entries
        self.blockSize = blockSize
    }

    /// The folder inside of the target folder that the names of the archive refer to, "" for the target folder itself. Archives of Sony contain
    /// names such as "../FONT/A.FNT". So that these files stay inside of the target folder, the other files go into a folder with the name of the archive.
    func baseFolder() throws -> String {
        let levels = entries.map { Self.levelsUp($0.path) }.max() ?? 0
        if levels > Self.maxLevels { throw UserException(t("{0} contains names that point outside of the target folder.", file.name)) }
        return Array(repeating: FileNames.clean(FileNames.stem(file.name), fallback: "_"), count: levels).joined(separator: "/")
    }

    /// Paths of the extracted files below the target folder, in the order of the entries. Names that would leave the target folder are refused.
    func targets() throws -> [String] {
        // Without a name an entry has the path of a folder.
        if entries.contains(where: { [nil, ".."].contains(Self.parts($0.path).last) }) { throw Self.damagedList(file.name) }
        let start = Self.parts(try baseFolder())
        return try entries.map { try FileNames.partsInside(Self.resolve(start, $0.path).joined(separator: "/")).joined(separator: "/") }
    }

    /// Writes the plain data of a file. Returns false when its checksum is wrong.
    func copyTo(_ entry: PakEntry, _ output: ByteOutput, onBytes: (Int) throws -> Void = { _ in }) throws -> Bool {
        var cipher = entry.isEncrypted ? Cipher.known.withKey(UInt32(truncatingIfNeeded: entry.size) &+ entry.flags) : nil
        let crc = Crc32()
        var buffer = bytes(min(Self.bufferSize, entry.size))
        var done = 0
        while done < entry.size {
            let count = min(buffer.count, entry.size - done)
            try data.readFully(entry.offset + done, &buffer, offset: 0, count: count)
            cipher?.apply(&buffer, offset: 0, count: count)
            crc.update(buffer, offset: 0, count: count)
            try output.write(buffer, 0, count)
            done += count
            try onBytes(count)
        }
        return crc.value == entry.crc32
    }

    /// Extracts files and returns the number of files with a wrong checksum. They are written too and are named in the log.
    /// - Parameters:
    ///   - folder: Folder for the files.
    ///   - selection: Positions of the entries to extract. Nil means all.
    func extract(_ folder: StorageFolder, _ operation: Operation, selection: Set<Int>? = nil) throws -> Int {
        let targets = try targets()
        let chosen = entries.indices.filter { selection?.contains($0) ?? true }
        let total = max(1, chosen.reduce(0) { $0 + entries[$1].size })
        for i in chosen where try !targets[i].contains("/") && folder.wouldReplace(targets[i], [file]) { throw Self.sameNames() }
        try folder.requireSpace(total)
        let writer = FolderWriter(folder)
        var done = 0
        var errors = 0
        for i in chosen {
            try operation.report(done, total, text: t("Extracting {0}", targets[i].substringAfterLast("/")))
            var isGood = false
            try writer.write(targets[i]) { output in
                isGood = try copyTo(entries[i], output) {
                    done += $0
                    try operation.report(done, total)
                }
            }
            if !isGood { errors += 1 }
            operation.log(Self.describe(entries[i], i) + "  " + (isGood ? t("right checksum") : t("wrong checksum")))
        }
        try operation.report(1, 1)
        return errors
    }

    /// Text of a manifest: one line "path;IDNT" per file. It is needed to create the archive again. Save it in Latin-1, see ``encodeManifest``.
    func createManifest() -> String { entries.map { $0.path + ";" + $0.ident + "\n" }.joined() }

    func close() { data.close() }

    static func open(_ file: StorageFile) throws -> PakArchive {
        let data = try file.open()
        do {
            var header = try data.readUpTo(0, headerSize)
            guard header.count == headerSize, var cipher = Cipher.forArchive(UInt32(header.u32le(0))) else {
                throw UserException(t("{0} is not a PAK archive of a PS2 utility disc.", file.name))
            }
            let isEncrypted = header.u16le(4) & headerEncrypted != 0
            if isEncrypted { applyToHeader(&cipher, &header) }
            let blockSize = header.u32le(8)
            let count = header.u32le(12)
            if !(1...1 << 20).contains(blockSize) || count > maxEntries || headerSize + count * entrySize > data.size { throw damagedList(file.name) }

            var table = try data.readAt(headerSize, count * entrySize)
            if isEncrypted {
                var own = cipher.withKey(UInt32(count) &+ fileEncrypted)
                own.apply(&table)
            }
            let entries = try (0..<count).map { i in
                let start = i * entrySize
                let entry = PakEntry(
                    path: table.text(start + 0x21, table.u8(start + 0x20), encoding: .isoLatin1).trimEnd("\0"), ident: table.text(start + 12, 4, encoding: .isoLatin1),
                    offset: table.u32le(start + 4) * blockSize, size: table.u32le(start + 8), crc32: table.u32le(start + 0x14), flags: UInt32(table.u32le(start))
                )
                if entry.offset + entry.size > data.size { throw UserException(t("{0} is incomplete. The file {1} is missing at the end.", file.name, entry.path)) }
                return entry
            }
            return PakArchive(file, CachedSource(source: data), entries, blockSize)
        } catch {
            data.close()
            throw error
        }
    }

    /// One line for the list: number, letters, size, checksum and name.
    static func describe(_ entry: PakEntry, _ index: Int) -> String {
        [String(index + 1).padStart(4), entry.ident.padEnd(4), String(entry.size).padStart(10), entry.crc32Text, entry.path].joined(separator: "  ")
    }

    /// The bytes of a manifest file. Names are stored in Latin-1.
    static func encodeManifest(_ text: String) -> [UInt8] { text.latin1 }

    /// Reads a manifest.
    static func readManifest(_ file: StorageFile) throws -> [PakSource] {
        let data = try file.readAll(maxSize: maxManifestSize)
        let text: String
        if data.hasAt(0, [0xEF, 0xBB, 0xBF]) {
            text = data.text(3)
        } else if data.hasAt(0, [0xFF, 0xFE]) || data.hasAt(0, [0xFE, 0xFF]) {
            text = LegacyText.utf16(data, 2, data.count - 2, isBigEndian: data[0] == 0xFE)
        } else {
            text = data.text(encoding: .isoLatin1)
        }
        var sources: [PakSource] = []
        for (i, line) in text.lines().enumerated() where !line.unicodeScalars.allSatisfy({ isSpace($0) }) {
            let signs = line.unicodeScalars
            let cut = signs.firstIndex(of: ";")
            let name = String(signs[..<(cut ?? signs.endIndex)]).trimSpaces()
            let ident = cut.map { String(signs[signs.index(after: $0)...]) } ?? ""
            let place = t("{0}, line {1}", file.name, i + 1)
            if name.isEmpty || ident.utf16.count != 4 {
                throw UserException(t("{0}: a line has to look like \"folder/file.bin;ABCD\" with four letters at the end.", place))
            }
            if name.utf16.count > nameSize { throw UserException(t("{0}: the name is longer than {1} characters.", place, nameSize)) }
            if sources.count == maxEntries { throw UserException(t("{0} is too large for a PAK archive.", file.name)) }
            sources.append(PakSource(path: name, ident: ident))
        }
        if sources.isEmpty { throw UserException(t("{0} lists no files.", file.name)) }
        return sources
    }

    /// Creates an archive.
    /// - Parameters:
    ///   - sources: Files with their stored names, which are also their paths.
    ///   - root: Folder where the names start. When some names begin with "..", choose the folder that contains all files:
    ///     the folder below it where the names start is found by itself.
    ///   - name: Name of the new PAK file. An existing file is replaced.
    static func create(_ sources: [PakSource], _ root: StorageFolder, _ folder: StorageFolder, _ name: String, _ operation: Operation) throws -> StorageFile {
        if let wrong = sources.first(where: { $0.path.contains(":") || $0.path.hasPrefix("/") || $0.path.hasPrefix("\\") }) {
            throw UserException(t("The manifest contains the full path {0}. Names have to be paths below {1}.", wrong.path, root.location))
        }
        try operation.begin(t("Reading the file list"))
        let files = try SourceTree(root, operation).find(sources, name)
        let sizes = files.map(\.size)
        if let large = sizes.firstIndex(where: { $0 > Int(Int32.max) }) { throw UserException(t("{0} is too large for a PAK archive.", sources[large].path)) }
        let firstBlock = blocks(headerSize + sources.count * entrySize)
        if firstBlock + sizes.reduce(0, { $0 + blocks($1) }) > 0xFFFF_FFFF { throw UserException(t("{0} is too large for a PAK archive.", name)) }
        let total = max(1, sizes.reduce(0, +))
        try folder.requireSpace(total)
        return try use(folder.create(name)) { output in
            var table = bytes(sources.count * entrySize)
            let stream = TargetOutput(output.target)
            // Header and table are known at the end. Their space and the space between the files stay zero.
            try stream.writeZeros(headerSize + table.count)
            var block = firstBlock
            var done = 0
            for (i, source) in sources.enumerated() {
                try operation.report(done, total, text: t("Adding {0}", files[i].name))
                try stream.writeZeros(block * newBlockSize - stream.position)
                let crc = try encrypt(files[i], sizes[i], stream) {
                    done += $0
                    try operation.report(done, total)
                }
                writeEntry(&table, i * entrySize, source, block, sizes[i], crc)
                let entry = PakEntry(path: source.path, ident: source.ident, offset: block * newBlockSize, size: sizes[i], crc32: crc, flags: fileEncrypted)
                operation.log(describe(entry, i))
                block += blocks(sizes[i])
            }
            try stream.flush()
            try output.target.write(0, encryptTables(table, sources.count))
            return try output.commit()
        }
    }

    /// Copies a file in its encrypted form and returns the checksum of the plain data.
    private static func encrypt(_ file: StorageFile, _ size: Int, _ output: ByteOutput, _ onBytes: (Int) throws -> Void) throws -> Int {
        let input = try file.open()
        defer { input.close() }
        var cipher = Cipher.known.withKey(UInt32(size) &+ fileEncrypted)
        let crc = Crc32()
        var buffer = bytes(min(bufferSize, size))
        var done = 0
        while done < size {
            let count = min(buffer.count, size - done)
            try input.readFully(done, &buffer, offset: 0, count: count)
            crc.update(buffer, offset: 0, count: count)
            cipher.apply(&buffer, offset: 0, count: count)
            try output.write(buffer, 0, count)
            done += count
            try onBytes(count)
        }
        return crc.value
    }

    private static func writeEntry(_ table: inout [UInt8], _ start: Int, _ source: PakSource, _ block: Int, _ size: Int, _ crc: Int) {
        let name = source.path.latin1
        table.putI32le(start, Int(fileEncrypted))
        table.putI32le(start + 4, block)
        table.putI32le(start + 8, size)
        table.put(start + 12, source.ident.latin1)
        table.putI32le(start + 0x14, crc)
        table[start + 0x20] = UInt8(name.count)
        table.put(start + 0x21, name)
    }

    private static func encryptTables(_ table: [UInt8], _ count: Int) -> [UInt8] {
        var header = bytes(headerSize)
        header.put(0, "fpkr".latin1)
        header.putU16le(4, headerEncrypted)
        header.putI32le(8, newBlockSize)
        header.putI32le(12, count)
        var cipher = Cipher.known
        applyToHeader(&cipher, &header)
        var encrypted = table
        cipher = cipher.withKey(UInt32(count) &+ fileEncrypted)
        cipher.apply(&encrypted)
        return header + encrypted
    }

    private static func applyToHeader(_ cipher: inout Cipher, _ header: inout [UInt8]) {
        cipher.apply(&header, offset: 6, count: 2)
        cipher.apply(&header, offset: 8, count: 4)
        cipher.apply(&header, offset: 12, count: 4)
    }

    /// How far a name leaves the folder it starts in: "../A" is 1, "A/../B" is 0.
    private static func levelsUp(_ name: String) -> Int {
        var depth = 0
        var lowest = 0
        for part in parts(name) {
            depth += part == ".." ? -1 : 1
            lowest = min(lowest, depth)
        }
        return -lowest
    }

    /// Joins a folder and a name and removes all "..". The folder is deep enough for the name.
    private static func resolve(_ start: [String], _ name: String) -> [String] {
        var path = start
        for part in parts(name) { if part == ".." { path.removeLast() } else { path.append(part) } }
        return path
    }

    private static func parts(_ name: String) -> [String] { name.split { $0 == "/" || $0 == "\\" }.map(String.init).filter { $0 != "." } }

    private static func blocks(_ size: Int) -> Int { (size + newBlockSize - 1) / newBlockSize }

    private static func damagedList(_ name: String) -> UserException { UserException(t("The list of files in {0} is damaged.", name)) }

    static func sameNames() -> UserException { UserException(t("The new files would have the same names as the source files. Choose another name or folder.")) }
}

extension PakArchive {
    /// Finds the files of a manifest.
    private struct SourceTree {
        private let root: StorageFolder
        private let index: FolderIndex

        init(_ root: StorageFolder, _ operation: Operation) {
            self.root = root
            index = FolderIndex(root: root, operation: operation)
        }

        /// The files in the order of the manifest. Names with ".." start in a folder below the chosen one, because the app cannot look at the folders above it.
        func find(_ sources: [PakSource], _ archive: String) throws -> [StorageFile] {
            let levels = sources.map { PakArchive.levelsUp($0.path) }.max() ?? 0
            if levels > PakArchive.maxLevels { throw UserException(t("{0} contains names that point outside of the target folder.", archive)) }
            if levels == 0 {
                return try sources.map {
                    if let file = try file([], $0) { return file }
                    throw UserException(t("{0} does not exist. The names in the manifest are paths below {1}.", $0.path, root.location))
                }
            }
            // Extracting an archive creates folders with its name for such files, so this place is the most probable one.
            var found = try files(Array(repeating: FileNames.stem(archive), count: levels), sources)
            var left = PakArchive.maxSearchedFolders
            if found == nil {
                try visitFolders([], levels) {
                    found = try files($0, sources)
                    left -= 1
                    return found == nil && left > 0
                }
            }
            guard let found else { throw UserException(t("Some names in the manifest begin with \"..\". Choose the folder that contains all files.")) }
            return found
        }

        /// Nil when one of the files is missing.
        private func files(_ start: [String], _ sources: [PakSource]) throws -> [StorageFile]? {
            var files: [StorageFile] = []
            for source in sources {
                guard let file = try file(start, source) else { return nil }
                files.append(file)
            }
            return files
        }

        private func file(_ start: [String], _ source: PakSource) throws -> StorageFile? { try index.find(PakArchive.resolve(start, source.path)) as? StorageFile }

        /// Goes through all folders that are this deep below the root, until the block returns false.
        @discardableResult
        private func visitFolders(_ path: [String], _ depth: Int, _ block: ([String]) throws -> Bool) throws -> Bool {
            if depth == 0 { return try block(path) }
            for entry in try index.list(path) where entry is StorageFolder { if try !visitFolders(path + [entry.name], depth - 1, block) { return false } }
            return true
        }
    }

    /// The simple cipher of PAK archives. It works in both directions.
    private struct Cipher {
        private typealias Table = (UInt32, UInt32, UInt32, UInt32)

        private let table1: Table
        private let table2: Table
        private let key: UInt32
        private var counter: UInt32

        /// The same tables with another key, from the start.
        func withKey(_ key: UInt32) -> Cipher { Cipher(table1: table1, table2: table2, key: key, counter: 1) }

        /// Encrypts or decrypts. A call for a part of the data has to end at a multiple of four bytes, except for the last one.
        mutating func apply(_ data: inout [UInt8], offset: Int = 0, count: Int? = nil) {
            let count = count ?? data.count - offset
            precondition(offset >= 0 && count >= 0 && offset + count <= data.count)
            data.withUnsafeMutableBytes { data in
                var at = offset
                let end = offset + count
                while at + 4 <= end {
                    let value = data.loadUnaligned(fromByteOffset: at, as: UInt32.self) ^ next().littleEndian
                    data.storeBytes(of: value, toByteOffset: at, as: UInt32.self)
                    at += 4
                }
                if at == end { return }
                var last = next()
                while at < end {
                    data[at] ^= UInt8(truncatingIfNeeded: last)
                    last >>= 8
                    at += 1
                }
            }
        }

        /// The next four bytes that are mixed with the data. The first one stands in the lowest bits.
        @inline(__always) private mutating func next() -> UInt32 {
            var state = (0 &- key, counter)
            counter &+= 1
            mix(&state, table1.0, table2.0)
            mix(&state, table1.1, table2.1)
            mix(&state, table1.2, table2.2)
            mix(&state, table1.3, table2.3)
            let word = state.1
            return word >> 3 & 0xFF | (word >> 2 & 0xFF) << 8 | (word >> 1 & 0xFF) << 16 | (word & 0xFF) << 24
        }

        @inline(__always) private func mix(_ state: inout (UInt32, UInt32), _ first: UInt32, _ second: UInt32) {
            let before = state.1
            let mixed = before ^ first
            let high = mixed >> 16
            let low = mixed & 0xFFFF
            let sum = low &* low &+ ~(high &* high)
            state = (before, ((sum << 16 | sum >> 16) ^ second) &+ low &* high ^ state.0)
        }

        /// The cipher of all known archives. Their first four bytes are "fpkr".
        static let known = forArchive(0x726B_7066)!

        /// Derives the tables from the start of an archive. Nil when the archive has another format.
        static func forArchive(_ start: UInt32) -> Cipher? {
            var key = bytesOf([0x3605_BFCE])
            var first = bytesOf([0xF896_5441, 0xC704_B841, 0x7C5D_BE07, 0x6B62_54C1])
            var second = bytesOf([0x15A0_3825, 0x351C_AD5B, 0x6D52_7A36, 0xA817_1D20])
            var setup = Cipher(
                table1: (0x6446_1FBC, 0x3482_9909, 0xE54F_25C0, 0x2526_DBB7), table2: (0x25B8_E035, 0x1D0E_4D9D, 0xBBBC_31DC, 0xA75E_B678),
                key: 0x6C69_746E, counter: start
            )
            setup.apply(&key)
            setup.apply(&first)
            setup.apply(&second)
            if crc32(first) != 0x5CBE_2D0F || crc32(second) != 0x7BA1_A34F { return nil }
            return Cipher(table1: tableOf(first), table2: tableOf(second), key: UInt32(key.u32le(0)), counter: 1)
        }

        private static func tableOf(_ data: [UInt8]) -> Table { (UInt32(data.u32le(0)), UInt32(data.u32le(4)), UInt32(data.u32le(8)), UInt32(data.u32le(12))) }

        /// The bytes in the order in which they stand in the source text.
        private static func bytesOf(_ values: [UInt32]) -> [UInt8] { values.flatMap { value in [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: value >> $0) } } }
    }
}
