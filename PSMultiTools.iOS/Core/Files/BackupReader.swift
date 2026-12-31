import Foundation

/// The files next to a file. They are listed already, because asking a USB drive or the network again and again takes long.
final class NearbyFiles: @unchecked Sendable {
    let folder: StorageFolder
    let files: [StorageFile]
    private let prepared = Atomic<Neighbours?>(nil)

    init(folder: StorageFolder, files: [StorageFile]) {
        self.folder = folder
        self.files = files
    }

    /// The same files as the readers of CUE sheets need them. A folder can have thousands of files, so they are only prepared once.
    var neighbours: Neighbours {
        prepared.run {
            let neighbours = $0 ?? Neighbours(folder: folder, files: files)
            $0 = neighbours
            return neighbours
        }
    }
}

/// A file of a CUE sheet and the number of its first track.
struct SheetFile {
    let file: StorageFile
    let track: Int
}

/// The files of a CUE sheet in their order, and the number of tracks of the disc.
struct SheetFiles {
    let files: [SheetFile]
    let trackCount: Int
    /// False for audio CDs.
    var hasData = true
}

/// An open disc image.
protocol DiscReader: Closeable {
    /// Title ID of a PS1 or PS2 disc such as SLES-01234, nil when the disc has none.
    var titleId: String? { get throws }

    /// True when the disc starts a PS2 program.
    var isPs2: Bool { get throws }

    /// How many bytes are missing at the end of the image, for example after an interrupted copy.
    var missingBytes: Int { get throws }

    /// True when the disc has a file with this path.
    func hasFile(_ path: String) throws -> Bool

    /// The content of a small file by its path, nil when the disc does not have it.
    func readFile(_ path: String, _ maxSize: Int) throws -> [UInt8]?
}

extension DiscReader {
    var missingBytes: Int { 0 }
}

/// Opens packages and disc images for ``BackupFinder`` and the library. Extracted games are read without it.
/// All functions are called from several threads at the same time. For files that cannot be read they throw a ``UserException`` or an ``IOException``.
protocol BackupReader {
    /// What a file or folder is.
    /// - Parameter near: The other parts of a split image are here.
    func kindOf(_ entry: StorageEntry, _ near: NearbyFiles?) -> FileKind

    /// The details of a package of any console, of a PBP or VPK file, or of the folder with the copy of a PS5 disc. The functions of ``BackupInfo`` make them.
    /// - Parameter near: The other parts of a split package are here. Nil when the folder of the entry is not known.
    func readPackage(_ entry: StorageEntry, _ kind: FileKind, _ near: NearbyFiles?) throws -> BackupInfo

    /// The icon of a package as PNG, JPG or DDS, nil when there is none.
    func readIcon(_ entry: StorageEntry, _ kind: FileKind, _ near: NearbyFiles?) throws -> [UInt8]?

    /// Opens a disc image or a CUE sheet, whose files are in `near`.
    func openDisc(_ file: StorageFile, _ near: NearbyFiles?) throws -> DiscReader

    /// Reads which files belong to a CUE sheet.
    func readSheet(_ sheet: StorageFile, _ near: NearbyFiles) throws -> SheetFiles

    /// Searches a damaged or unusual disc image for the line with the title ID. With `wholeFile` the complete image is read, which takes a while.
    func findDiscId(_ file: StorageFile, _ near: NearbyFiles?, _ wholeFile: Bool, _ operation: Operation?) throws -> String?
}
