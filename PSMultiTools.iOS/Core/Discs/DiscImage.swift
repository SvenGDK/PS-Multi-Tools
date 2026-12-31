import Foundation

/// The data track of an image as 2048-byte sectors, and how the file stores it: ISO, BIN, CUE, VCD, CSO, ZSO or DAX.
struct DiscSectors {
    let data: RandomSource
    let format: String
}

/// A disc image as 2048-byte sectors with its files. Opens ISO, BIN, IMG, MDF, CUE, CSO, ZSO, DAX and VCD (POPS).
/// The content decides, not the file extension.
final class DiscImage: Closeable {
    static let sectorSize = 2048

    /// Size of the header in front of the sectors of a VCD file for POPS.
    static let popsHeaderSize = 0x100000

    /// Raw sectors start with this pattern.
    static let sync: [UInt8] = [0, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0]

    /// The data as 2048-byte sectors.
    let data: RandomSource
    /// How the image is stored: ISO, BIN, CUE, VCD, CSO, ZSO or DAX.
    let format: String
    private let content: DiscFileSystem

    private init(_ data: RandomSource, _ format: String, _ preferUdf: Bool) throws {
        self.data = data
        self.format = format
        let tables = CachedSource(source: data)
        var found: DiscFileSystem? = preferUdf ? try UdfFiles.read(tables) : nil
        if found == nil { found = try Iso9660Files.read(tables) }
        // Some discs have an empty ISO 9660 part next to the real UDF file system.
        if try found?.list("")?.isEmpty ?? true { found = try UdfFiles.read(tables) ?? found }
        guard let found else { throw UserException(t("It has no file system that PS Multi Tools can read (ISO 9660 or UDF).")) }
        content = found
    }

    var volumeLabel: String { content.volumeLabel }

    func fileExists(_ path: String) throws -> Bool { try find(path)?.isFolder == false }

    func folderExists(_ path: String) throws -> Bool { try content.list(Self.normalize(path)) != nil }

    /// A file or folder by its path, or nil. Upper and lower case and ";1" do not matter.
    func find(_ path: String) throws -> DiscEntry? {
        let wanted = Self.normalize(path).lowercased()
        return try content.list(wanted.substringBeforeLast("/", ""))?.first { $0.path.lowercased() == wanted }
    }

    /// Content of a file, or nil when it does not exist. Longer files are cut at the maximum size.
    func readFile(_ path: String, maxSize: Int = 16 << 20) throws -> [UInt8]? {
        guard let entry = try find(path), !entry.isFolder else { return nil }
        return try entry.readFrom(data, min(maxSize, entry.size))
    }

    /// Opens a file for reading, or returns nil when it does not exist.
    func openFile(_ path: String) throws -> RandomSource? {
        guard let entry = try find(path), !entry.isFolder else { return nil }
        return entry.openIn(data)
    }

    /// Opens a file from ``files``.
    func openFile(_ entry: DiscEntry) -> RandomSource { entry.openIn(data) }

    /// Files and folders below a folder. "" is the root.
    func files(folder: String = "", recursive: Bool = false) throws -> [DiscEntry] {
        var found: [DiscEntry] = []
        var waiting = [Self.normalize(folder)]
        var seen = Set<Int>()
        var next = 0
        while next < waiting.count {
            for entry in try content.list(waiting[next]) ?? [] {
                found.append(entry)
                // A damaged image may contain a folder that is its own parent.
                if recursive && entry.isFolder, let start = entry.parts.first?.offset, seen.insert(start).inserted { waiting.append(entry.path) }
            }
            next += 1
        }
        return found
    }

    func close() { data.close() }

    /// Opens an image file or a CUE sheet.
    /// - Parameters:
    ///   - near: The files next to it. Only a CUE sheet needs them.
    ///   - preferUdf: True for images whose long file names are only in the UDF part. ISO 9660 may cut names to 8.3 characters.
    static func open(_ file: StorageFile, near: Neighbours = .none, preferUdf: Bool = false) throws -> DiscImage {
        do {
            let sectors = try openSectors(file, near: near)
            return try closingOnError(sectors.data) { try DiscImage($0, sectors.format, preferUdf) }
        } catch let error as UserException {
            // Errors of the sheet already name the file.
            if CueSheet.isSheet(file.name) && error.message.contains(file.name) { throw error }
            throw UserException(t("{0} is not a readable disc image. {1}", file.name, error.message), cause: error)
        } catch let error as EOFException {
            throw UserException(t("{0} is not a readable disc image. The file ends too early.", file.name), cause: error)
        }
    }

    /// Uses a source with 2048-byte sectors. The source is closed with the image.
    static func open(_ data: RandomSource) throws -> DiscImage { try DiscImage(data, "ISO", false) }

    /// Opens the image, or returns nil when the file is not a disc image or cannot be read.
    static func tryOpen(_ file: StorageFile, near: Neighbours = .none) -> DiscImage? { try? open(file, near: near) }

    /// The data track of an image as 2048-byte sectors, without looking for a file system.
    static func openSectors(_ file: StorageFile, near: Neighbours = .none) throws -> DiscSectors {
        if CueSheet.isSheet(file.name) {
            guard let track = try CueSheet.load(file, near: near).dataTrack else { throw UserException(t("{0} has no data track. It is an audio CD.", file.name)) }
            return try closingOnError(track.file.open()) { DiscSectors(data: try openTrack($0, track), format: "CUE") }
        }
        return try closingOnError(file.open()) { source in
            let head = try source.readUpTo(0, 0x404)
            if CompressedIsoSource.isCompressed(head) {
                let image = try CompressedIsoSource(source: source)
                return DiscSectors(data: image, format: image.format.label)
            }
            if isPops(head) {
                guard let raw = try openRaw(source, popsHeaderSize) else { throw UserException(t("The VCD file has no data track.")) }
                return DiscSectors(data: raw, format: "VCD")
            }
            if let raw = try openRaw(source, 0) { return DiscSectors(data: raw, format: "BIN") }
            // Mode 2 sectors without the first 16 bytes.
            if try hasVolumeAt(source, 16 * 2336 + 8) && !hasVolumeAt(source, 16 * sectorSize) {
                let raw = SectorSource(source: source, start: 0, sectors: source.size / 2336, sectorSize: 2336, dataOffset: 8, ownsSource: true)
                return DiscSectors(data: raw, format: "BIN")
            }
            return DiscSectors(data: source, format: "ISO")
        }
    }

    /// True for a VCD file of POPS.
    static func isPops(_ head: [UInt8]) -> Bool { head.count >= 0x404 && head[0] == 0x41 && head.hasAt(0x400, "kHn ") }

    private static func closingOnError<R>(_ source: RandomSource, _ block: (RandomSource) throws -> R) throws -> R {
        do {
            return try block(source)
        } catch {
            source.close()
            throw error
        }
    }

    private static func normalize(_ path: String) -> String {
        path.split { $0 == "/" || $0 == "\\" }.map { part in
            guard let version = part.lastIndex(of: ";"), version > part.startIndex else { return String(part) }
            return String(part[..<version])
        }.joined(separator: "/")
    }

    /// Complete sectors of 2352 bytes, or 2448 with subchannels. Nil when the file does not start with one.
    private static func openRaw(_ file: RandomSource, _ position: Int) throws -> SectorSource? {
        if try !hasSync(file, position) { return nil }
        let size = try hasSync(file, position + 2352) || !hasSync(file, position + 2448) ? 2352 : 2448
        let head = try file.readAt(position, 16)
        let offset = head[15] == 1 ? 16 : 24
        var start = position
        // Some images start with the two seconds before the first track. The sector header tells the position on the disc.
        if let sector = Msf.readBcd(head, 12), sector < Msf.leadIn {
            let first = position + (Msf.leadIn - sector) * size
            if try hasVolumeAt(file, first + 16 * size + offset) { start = first }
        }
        return SectorSource(source: file, start: start, sectors: (file.size - start) / size, sectorSize: size, dataOffset: offset, ownsSource: true)
    }

    private static func openTrack(_ file: RandomSource, _ track: CueTrack) throws -> RandomSource {
        let length = track.sectorCount * sectorSize
        if track.sectorSize == sectorSize {
            return track.offset == 0 && length == file.size ? file : PartsSource(source: file, offset: track.offset, length: length, ownsSource: true)
        }
        let offset = try dataOffset(file, track)
        return SectorSource(source: file, start: track.offset, sectors: track.sectorCount, sectorSize: track.sectorSize, dataOffset: offset, ownsSource: true)
    }

    /// Position of the 2048 data bytes in the sectors of a track. The sheet is sometimes wrong about the mode, the sector itself is not.
    static func dataOffset(_ file: RandomSource, _ track: CueTrack) throws -> Int {
        if try track.sectorSize != 2352 || !hasSync(file, track.offset) { return track.dataOffset }
        return try file.readAt(track.offset + 15, 1)[0] == 1 ? 16 : 24
    }

    private static func hasSync(_ file: RandomSource, _ position: Int) throws -> Bool { try file.readUpTo(position, 12) == sync }

    private static func hasVolumeAt(_ file: RandomSource, _ position: Int) throws -> Bool { try file.readUpTo(position + 1, 5).hasAt(0, "CD001") }
}
