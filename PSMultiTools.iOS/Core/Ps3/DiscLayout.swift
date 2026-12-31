import Foundation

/// The file system of a disc image that is made from a folder: ISO 9660 and Joliet, for games with the disc header of the PS3. Order and position of all files are
/// the same as in images of makeps3iso, which are known to work with all backup managers. The firmware update in PS3_UPDATE is left out.
final class DiscLayout {
    static let sectorSize = Ps3Iso.sectorSize
    private static let maxFolders = 4096

    /// Largest part of a file in one directory entry. Larger files have several entries.
    private static let maxExtent = 0xFFFF_F800
    private static let firstPathTable = 20
    private static let firstPossibleFolder = 32

    /// The names that stand for the folder itself and for its parent.
    private static let ownName: [UInt8] = [0]
    private static let parentName: [UInt8] = [1]

    /// The disc header of a PS3 game.
    struct Game {
        /// At least five characters.
        let titleId: String
        /// 448 bytes. Real discs have the data of their disc key and a checksum there. Backup managers only expect that the place is not empty.
        let keyData: [UInt8]

        static let keyDataSize = 0x1C0
    }

    /// The times that the image gets.
    struct Times {
        let image: DiscTime
        /// For files without a known time.
        let unknown: DiscTime

        func of(_ entry: StorageEntry) -> DiscTime {
            let modified = entry.modified
            return modified > 0 ? DiscTime(milliseconds: modified) : unknown
        }
    }

    fileprivate final class Folder {
        let names: Names
        let parent: Folder?
        let time: DiscTime
        /// Number in the path table, from 1.
        var number = 0
        var files: [SourceFile] = []
        var children: [Folder] = []
        var basicSectors = 0
        var wideSectors = 0
        var basicSector = 0
        var wideSector = 0

        init(_ names: Names, _ parent: Folder?, _ time: DiscTime) {
            self.names = names
            self.parent = parent
            self.time = time
        }

        var parentNumber: Int { parent?.number ?? 1 }

        func sectorFor(_ isWide: Bool) -> Int { isWide ? wideSector : basicSector }
    }

    /// A file of the image. It has several parts when it was split for a FAT32 drive.
    final class SourceFile {
        let name: String
        let parts: [StorageFile]
        let size: Int
        fileprivate let names: Names
        fileprivate let time: DiscTime
        fileprivate(set) var sector = 0

        fileprivate init(_ name: String, _ parts: [StorageFile], _ time: DiscTime) throws {
            self.name = name
            self.parts = parts
            self.time = time
            names = try Names(name, ending: ";1")
            size = parts.reduce(0) { $0 + $1.size }
        }

        fileprivate var extentCount: Int { size == 0 ? 1 : (size + DiscLayout.maxExtent - 1) / DiscLayout.maxExtent }

        /// The file and what fills up its last sector.
        var paddedSize: Int { DiscLayout.sectorsOf(size) * DiscLayout.sectorSize }
    }

    /// A name for the basic file system, in capital letters, and for the Joliet part.
    fileprivate struct Names {
        let basic: [UInt8]
        let wide: [UInt8]

        init(_ name: String, ending: String = "") throws {
            basic = name.utf8.map { (97...122).contains($0) ? $0 - 32 : $0 } + ending.utf8
            wide = (name + ending).utf16.flatMap { [UInt8($0 >> 8), UInt8(truncatingIfNeeded: $0)] }
            // An entry with its name and ";1" has at most 255 bytes.
            if DiscLayout.recordSize(max(basic.count + 4 - ending.utf8.count, wide.count + 4 - ending.utf8.count * 2)) > 255 {
                throw UserException(t("The name {0} is too long for a disc image. At most about 100 characters are possible.", name))
            }
        }

        func bytes(_ isWide: Bool) -> [UInt8] { isWide ? wide : basic }
    }

    /// All files in the order of their sectors.
    private(set) var files: [SourceFile] = []
    private(set) var firstFileSector = 0
    private(set) var sectorCount = 0
    private let label: String
    private let game: Game?
    private let times: Times
    private var folders: [Folder] = []
    private var basicTableSize = 9
    private var wideTableSize = 9
    private var firstFolderSector = 0

    /// Reads the names and sizes of all files and calculates their places.
    /// - Parameters:
    ///   - sources: The folder of the disc, several when lists join them.
    ///   - label: Name of the disc, at most 16 characters.
    ///   - game: Nil for a plain data disc.
    init(_ sources: [StorageFolder], label: String, game: Game?, times: Times, _ operation: Operation) throws {
        self.label = label
        self.game = game
        self.times = times
        try readFolder(sources, "", nil, operation)
        try sortFolders(operation)
        try placeEverything()
    }

    /// Everything in front of the first file.
    func writeHead(_ write: ([UInt8]) throws -> Void) throws {
        try write(createTables())
        for folder in folders { try write(createFolder(folder, isWide: false)) }
        for folder in folders { try write(createFolder(folder, isWide: true)) }
    }

    // MARK: - Layout

    /// Reads a folder and then its subfolders, one after the other.
    private func readFolder(_ sources: [StorageFolder], _ name: String, _ parent: Folder?, _ operation: Operation) throws {
        try operation.throwIfCancelled()
        if folders.count >= Self.maxFolders { throw UserException(t("The game has more than {0} folders. This does not fit into a disc image.", Self.maxFolders)) }
        let folder = try Folder(Names(name), parent, times.of(sources[0]))
        folders.append(folder)

        let isLeftOut = game != nil && name.equalsIgnoreCase("PS3_UPDATE")
        let content = try Self.contentOf(sources)
        for file in try SplitFiles.joinParts(content.map { $0[0] }, isLeftOut: isLeftOut) {
            folder.files.append(try SourceFile(file.name, file.parts, times.of(file.parts[0])))
        }
        let subfolders = try content.filter { $0[0] is StorageFolder }.map { entries in
            (name: entries[0].name, names: try Names(entries[0].name), sources: entries.compactMap { $0 as? StorageFolder })
        }
        // makeps3iso reserves the space for the update files although it leaves them out.
        folder.basicSectors = Self.sizeOf(folder.files, subfolders.map(\.names), isWide: false)
        folder.wideSectors = Self.sizeOf(folder.files, subfolders.map(\.names), isWide: true)
        if isLeftOut { folder.files.removeAll() }

        basicTableSize = subfolders.reduce(even(basicTableSize)) { $0 + even(8 + $1.names.basic.count) }
        wideTableSize = subfolders.reduce(even(wideTableSize)) { $0 + even(8 + $1.names.wide.count) }
        for subfolder in subfolders { try readFolder(subfolder.sources, subfolder.name, folder, operation) }
    }

    /// Everything in a folder in the order of the disc. Several folders become one, as in the listings of the server: entries with the same name are together. The first one
    /// counts, and subfolders are joined, too.
    private static func contentOf(_ sources: [StorageFolder]) throws -> [[StorageEntry]] {
        let content = try sources.flatMap { try $0.list() }.enumerated().map { (number: $0, name: $1.name, entry: $1) }.sorted {
            let order = compareCapitals($0.name, $1.name)
            return order == 0 ? $0.number < $1.number : order < 0
        }
        return sources.count == 1 ? content.map { [$0.entry] } : content.groupedBy { $0.name.lowercased() }.map { $0.values.map(\.entry) }
    }

    /// The path table has to be sorted by the number of the parent folder. The order of folders with the same parent, and with it the position of all files, comes from
    /// this exchange sort of makeps3iso.
    private func sortFolders(_ operation: Operation) throws {
        for (i, folder) in folders.enumerated() { folder.number = i + 1 }
        for n in stride(from: 1, to: folders.count - 1, by: 1) {
            try operation.throwIfCancelled()
            for m in n + 1..<folders.count where folders[n].parentNumber > folders[m].parentNumber {
                // The subfolders ask their parent for its number, so they follow this change.
                folders.swapAt(n, m)
                folders[n].number = n + 1
                folders[m].number = m + 1
            }
        }
        for folder in folders { folder.parent?.children.append(folder) }
    }

    private func placeEverything() throws {
        firstFolderSector = max(Self.firstPossibleFolder, Self.firstPathTable + 2 * Self.sectorsOf(basicTableSize) + 2 * Self.sectorsOf(wideTableSize))
        var next = firstFolderSector
        for folder in folders {
            folder.basicSector = next
            next += folder.basicSectors
        }
        for folder in folders {
            folder.wideSector = next
            next += folder.wideSectors
        }
        firstFileSector = next
        sectorCount = placeFiles(folders[0], next)
        if sectorCount > 0xFFFF_FFFF { throw Self.tooLarge() }
    }

    static func tooLarge() -> UserException { UserException(t("The folder is too large for a disc image.")) }

    /// Places the files of a folder and everything below it. Returns the next free sector.
    private func placeFiles(_ folder: Folder, _ first: Int) -> Int {
        var sector = first
        for file in folder.files {
            file.sector = sector
            sector += Self.sectorsOf(file.size)
            files.append(file)
        }
        for child in folder.children { sector = placeFiles(child, sector) }
        return sector
    }

    static func sectorsOf(_ size: Int) -> Int { (size + sectorSize - 1) / sectorSize }

    /// 33 bytes, the name and 6 bytes for extensions, with an even length.
    private static func recordSize(_ nameLength: Int) -> Int { even(39 + nameLength) }

    /// Size of a folder in sectors. Entries never cross the end of a sector.
    private static func sizeOf(_ files: [SourceFile], _ subfolders: [Names], isWide: Bool) -> Int {
        // The folder itself and its parent.
        var size = 80
        func add(_ name: [UInt8]) {
            let record = recordSize(name.count)
            size = placeRecord(size, record) + record
        }
        for file in files { for _ in 0..<file.extentCount { add(file.names.bytes(isWide)) } }
        for names in subfolders { add(names.bytes(isWide)) }
        return sectorsOf(size)
    }

    private static func placeRecord(_ position: Int, _ size: Int) -> Int { position % sectorSize + size > sectorSize ? sectorsOf(position) * sectorSize : position }

    // MARK: - Tables

    /// Disc header, volume descriptors and path tables.
    private func createTables() -> [UInt8] {
        var tables = bytes(firstFolderSector * Self.sectorSize)
        if let game { writeDiscHeader(&tables, game) }
        let basicTable = Self.firstPathTable
        let basicTable2 = basicTable + Self.sectorsOf(basicTableSize)
        let wideTable = basicTable2 + Self.sectorsOf(basicTableSize)
        let wideTable2 = wideTable + Self.sectorsOf(wideTableSize)
        writeDescriptor(&tables, 16 * Self.sectorSize, isWide: false, basicTableSize, basicTable, basicTable2)
        writeDescriptor(&tables, 17 * Self.sectorSize, isWide: true, wideTableSize, wideTable, wideTable2)
        tables[18 * Self.sectorSize] = 255
        tables.put(18 * Self.sectorSize + 1, "CD001".utf8Bytes)

        writePathTable(&tables, basicTable * Self.sectorSize, isWide: false, isBigEndian: false)
        writePathTable(&tables, basicTable2 * Self.sectorSize, isWide: false, isBigEndian: true)
        writePathTable(&tables, wideTable * Self.sectorSize, isWide: true, isBigEndian: false)
        writePathTable(&tables, wideTable2 * Self.sectorSize, isWide: true, isBigEndian: true)
        return tables
    }

    /// Sector 0: number of plain regions and their first and last sector. Sector 1: name and ID of the disc.
    private func writeDiscHeader(_ target: inout [UInt8], _ game: Game) {
        target[3] = 1
        target.putI32be(12, sectorCount - 1)
        target.put(Self.sectorSize, "PlayStation3".utf8Bytes)
        target.fill(UInt8(ascii: " "), Self.sectorSize + 0x10, 0x20)
        target.put(Self.sectorSize + 0x10, Array(Ps3GameFolder.dashedId(game.titleId).latin1.prefix(10)))
        target.put(Self.sectorSize + 0x40, game.keyData, count: Game.keyDataSize)
    }

    private func writeDescriptor(_ target: inout [UInt8], _ start: Int, isWide: Bool, _ tableSize: Int, _ table: Int, _ table2: Int) {
        let blank: UInt8 = isWide ? 0 : UInt8(ascii: " ")
        let name = isWide ? label.utf16.flatMap { [UInt8($0 >> 8), UInt8(truncatingIfNeeded: $0)] } : label.uppercased().unicodeScalars.map(Self.basicSign)
        // The capital form of some letters is longer.
        let text = Array(name.prefix(32))
        target[start] = isWide ? 2 : 1
        target.put(start + 1, "CD001".utf8Bytes)
        target[start + 6] = 1
        target.fill(blank, start + 8, 64)
        target.put(start + 40, text)
        target.putBoth32(start + 80, sectorCount)
        if isWide { target.put(start + 88, "%/@".utf8Bytes) }
        target.putBoth16(start + 120, 1)
        target.putBoth16(start + 124, 1)
        target.putBoth16(start + 128, Self.sectorSize)
        target.putBoth32(start + 132, tableSize)
        target.putI32le(start + 140, table)
        target.putI32be(start + 148, table2)
        writeRecord(&target, start + 156, folders[0], 34, Self.ownName, isWide)
        // Volume set, publisher, preparer, application, copyright, abstract and bibliographic file.
        target.fill(blank, start + 190, 623)
        target.put(start + 190, text)
        target.put(start + 813, times.image.digits.utf8Bytes)
        for i in stride(from: 830, to: 881, by: 17) { target.fill(UInt8(ascii: "0"), start + i, 16) }
        target[start + 881] = 1
    }

    /// The basic file system only allows capital letters and digits in the name of the disc.
    private static func basicSign(_ sign: Unicode.Scalar) -> UInt8 { ("A"..."Z").contains(sign) || ("0"..."9").contains(sign) ? UInt8(sign.value) : UInt8(ascii: "_") }

    private func writePathTable(_ target: inout [UInt8], _ start: Int, isWide: Bool, isBigEndian: Bool) {
        var position = start
        for folder in folders {
            let name = folder.parent == nil ? Self.ownName : folder.names.bytes(isWide)
            target[position] = UInt8(name.count)
            if isBigEndian {
                target.putI32be(position + 2, folder.sectorFor(isWide))
                target.putU16be(position + 6, folder.parentNumber)
            } else {
                target.putI32le(position + 2, folder.sectorFor(isWide))
                target.putU16le(position + 6, folder.parentNumber)
            }
            target.put(position + 8, name)
            position += even(8 + name.count)
        }
    }

    private func createFolder(_ folder: Folder, isWide: Bool) -> [UInt8] {
        var target = bytes((isWide ? folder.wideSectors : folder.basicSectors) * Self.sectorSize)
        writeRecord(&target, 0, folder, 40, Self.ownName, isWide)
        writeRecord(&target, 40, folder.parent ?? folder, 40, Self.parentName, isWide)
        var position = 80
        for file in folder.files {
            let name = file.names.bytes(isWide)
            let size = Self.recordSize(name.count)
            var sector = file.sector
            var left = file.size
            for i in stride(from: file.extentCount, to: 0, by: -1) {
                position = Self.placeRecord(position, size)
                let length = min(left, Self.maxExtent)
                writeRecord(&target, position, size, sector, length, file.time, i > 1 ? 0x80 : 0, name)
                position += size
                sector += Self.sectorsOf(length)
                left -= length
            }
        }
        for child in folder.children {
            let name = child.names.bytes(isWide)
            let size = Self.recordSize(name.count)
            position = Self.placeRecord(position, size)
            writeRecord(&target, position, child, size, name, isWide)
            position += size
        }
        return target
    }

    private func writeRecord(_ target: inout [UInt8], _ start: Int, _ folder: Folder, _ size: Int, _ name: [UInt8], _ isWide: Bool) {
        writeRecord(&target, start, size, folder.sectorFor(isWide), (isWide ? folder.wideSectors : folder.basicSectors) * Self.sectorSize, folder.time, 2, name)
    }

    private func writeRecord(_ target: inout [UInt8], _ start: Int, _ size: Int, _ sector: Int, _ length: Int, _ time: DiscTime, _ flags: UInt8, _ name: [UInt8]) {
        target[start] = UInt8(size)
        target.putBoth32(start + 2, sector)
        target.putBoth32(start + 10, length)
        target.put(start + 18, time.record)
        target[start + 25] = flags
        target.putBoth16(start + 28, 1)
        target[start + 32] = UInt8(name.count)
        target.put(start + 33, name)
    }
}

/// A time as the file system of a disc stores it, in UTC.
struct DiscTime {
    private let year: Int

    /// The seven bytes of a directory entry. The last one, the time zone, stays 0.
    let record: [UInt8]

    /// - Parameter milliseconds: The time since 1970.
    init(milliseconds: Int) {
        let time = floorOf(milliseconds, 1000)
        let days = floorOf(time, 86_400)
        let seconds = time - days * 86_400
        // Years that begin in March have the additional day at their end. 146097 days are 400 years.
        let shifted = days + 719_468
        let era = floorOf(shifted, 146_097)
        let dayOfEra = shifted - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let marchMonth = (5 * dayOfYear + 2) / 153
        let day = dayOfYear - (153 * marchMonth + 2) / 5 + 1
        let month = marchMonth < 10 ? marchMonth + 3 : marchMonth - 9
        year = yearOfEra + era * 400 + (month <= 2 ? 1 : 0)
        record = [min(max(year - 1900, 0), 255), month, day, seconds / 3600, seconds / 60 % 60, seconds % 60, 0].map { UInt8($0) }
    }

    /// The 16 digits of a volume descriptor.
    var digits: String { String(min(max(year, 0), 9999)).padStart(4, "0") + record[1...5].map { two(Int($0)) }.joined() + "00" }
}

private func even(_ size: Int) -> Int { size + size % 2 }

/// Divides and rounds down, also below zero.
private func floorOf(_ value: Int, _ size: Int) -> Int { (value >= 0 ? value : value - size + 1) / size }

/// Numbers of the file system stand in both byte orders one after the other.
private extension [UInt8] {
    mutating func putBoth32(_ offset: Int, _ value: Int) {
        putI32le(offset, value)
        putI32be(offset + 4, value)
    }

    mutating func putBoth16(_ offset: Int, _ value: Int) {
        putU16le(offset, value)
        putU16be(offset + 2, value)
    }

    mutating func fill(_ value: UInt8, _ offset: Int, _ count: Int) {
        for i in offset..<offset + count { self[i] = value }
    }
}
