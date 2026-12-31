// Based on LibOrbisPkg, Copyright (c) 2018-2020 Maxton. License: LGPL-3.0
import Foundation

/// How the extracted files are arranged.
enum Ps4ExtractLayout {
    /// One folder as the console uses it, with the metadata in sce_sys. Emulators and the library read it.
    case application

    /// Two folders as the PS4 publishing tools create them: Image0 with the files, Sc0 with the metadata.
    case imageAndSystem
}

/// Extracts fake packages, homebrew and packages whose passcode is known.
final class Ps4PackageExtractor: Closeable {
    static let passcodeLength = PackageKeys.passcodeLength
    private static let systemFolder = "sce_sys"

    /// Entries with smaller numbers are tables and keys of the container.
    private static let firstFile = 0x400
    private static let mostSfoBytes = 4 << 20

    private let source: RandomSource
    private let container: Ps4Container
    private let keys: Ps4Keys
    private let image: ZlibImage?
    private let packedFiles: [PfsFile]
    private let folders: [String]
    private let systemEntries: [PackageEntry]

    /// The name in the param.sfo, or the content ID when there is none.
    let title: String

    /// The files in the image, without the metadata, sorted by path.
    let imageFiles: [PackedFile]

    /// The metadata files. Their paths start with "sce_sys/", also when the files are extracted in another layout.
    let systemFiles: [PackedFile]

    /// All files of the package.
    let files: [PackedFile]

    /// Bytes that all files need.
    let totalSize: Int

    private init(_ source: RandomSource, _ name: String, _ passcode: String?, _ operation: Operation) throws {
        self.source = source
        container = try Ps4Container.read(source, name)
        if source.size < container.size {
            let sizes = (ByteSize.format(source.size), ByteSize.format(container.size))
            throw UserException(t("The package is incomplete: {0} of {1}. Merge the parts of a split package first.", sizes.0, sizes.1))
        }
        keys = try Ps4Keys(file: source, container: container, wanted: passcode)
        var title: String?
        if let entry = container.find(PackageEntry.paramSfo), !entry.isEncrypted && entry.size <= Self.mostSfoBytes && entry.fitsInto(source) {
            title = SfoFile.tryParse(try entry.read(source))?.text("TITLE")
        }
        self.title = title?.nilIfEmpty ?? container.contentId
        image = container.imageSize == 0 ? nil : try Self.openImage(source, container, keys, operation)
        let tree = try image.map { try PfsImage.read($0, PfsSuperblock.read($0, 0, PfsSuperblock.ps4), operation) }
        packedFiles = (tree?.files ?? []).sorted { $0.path < $1.path }
        folders = tree?.folders ?? []
        systemEntries = container.entries.filter { $0.id >= Self.firstFile }
        imageFiles = packedFiles.map { PackedFile(path: $0.path, size: $0.size) }
        systemFiles = systemEntries.map { PackedFile(path: Self.pathOf($0), size: $0.size) }
        files = (imageFiles + systemFiles).distinctBy(\.path)
        totalSize = files.map(\.size).sumOfSizes()
    }

    var contentId: String { container.contentId }

    /// True for packages that were not finished by Sony: fake packages and homebrew.
    var isFake: Bool { container.isFake }

    /// Writes the files and returns how many there are. Existing files are replaced.
    /// - Parameter selection: Paths of ``files``, nil for all of them and the empty folders.
    func extract(_ folder: StorageFolder, _ layout: Ps4ExtractLayout, _ operation: Operation, selection: (any Collection<String>)? = nil) throws -> Int {
        let wanted = selection.map { Set($0) }
        let imageFiles = packedFiles.filter { wanted?.contains($0.path) ?? true }
        let entries = systemEntries.filter { wanted?.contains(Self.pathOf($0)) ?? true }
        let total = max(1, (imageFiles.map(\.size) + entries.map(\.size)).sumOfSizes())
        try folder.requireSpace(total)

        let writer = FolderWriter(folder)
        let imageFolder = layout == .application ? "" : "Image0/"
        let systemFolder = layout == .application ? Self.systemFolder + "/" : "Sc0/"
        if wanted == nil {
            for path in folders {
                try operation.throwIfCancelled()
                try writer.folder(imageFolder + path)
            }
        }
        let extraction = ParallelExtraction(operation: operation, total: total) { try writer.create(imageFolder + $0.path) }
        if let image { try extraction.run(imageFiles.map { file in PackedSource(path: file.path, size: file.size, place: file.start) { file.open(image) } }) }

        var done = extraction.done
        var count = extraction.written
        for entry in entries {
            try operation.report(done, total, text: t("Extracting {0}", entry.name))
            let key = entry.isEncrypted ? keys.of(entry) : nil
            if entry.isEncrypted && key == nil {
                operation.log(t("{0} is left out: it is encrypted and only the passcode opens it.", entry.name))
            } else {
                let file = try writer.create(systemFolder + entry.name)
                defer { file.close() }
                try entry.copyTo(file.target, source, key, PackageKeys.sha256, operation)
                _ = try file.commit()
                count += 1
            }
            done = [done, entry.size].sumOfSizes()
        }
        try operation.report(1, 1)
        return count
    }

    func close() {
        image?.close()
        source.close()
    }

    private static func openImage(_ source: RandomSource, _ container: Ps4Container, _ keys: Ps4Keys, _ operation: Operation) throws -> ZlibImage {
        let stored = ImageRange(image: source, start: container.imageOffset, size: container.imageSize)
        let superblock = try PfsSuperblock.read(stored, 0, PfsSuperblock.ps4)
        var outer: RandomSource = stored
        if superblock.isEncrypted {
            let (dataKey, tweakKey) = PackageKeys.ofImage(keys.image, superblock.seed, container.hasNewKeys)
            outer = EncryptedImage(source: stored, dataKey: dataKey, tweakKey: tweakKey, firstEncrypted: superblock.blockSize / EncryptedImage.sectorSize)
        }
        guard let packed = try PfsImage.read(outer, superblock, operation).file("pfs_image.dat") else {
            throw UserException(t("The package contains no file system image."))
        }
        return try ZlibImage.openPs4(packed.open(outer))
    }

    private static func pathOf(_ entry: PackageEntry) -> String { "\(systemFolder)/\(entry.name)" }

    /// Opens a package. Fails with a clear message when it needs a passcode or when the passcode is wrong.
    /// - Parameter passcode: 32 characters, or empty for fake packages.
    static func open(_ file: StorageFile, passcode: String? = nil, operation: Operation = Operation()) throws -> Ps4PackageExtractor {
        let source = try file.open()
        do {
            return try operation.watch(CloseAction { source.close() }) { _ in try Ps4PackageExtractor(source, file.name, passcode, operation) }
        } catch {
            source.close()
            throw isDamage(error) ? UserException(t("{0} is damaged or has an unknown format.", file.name), cause: error) : error
        }
    }
}
