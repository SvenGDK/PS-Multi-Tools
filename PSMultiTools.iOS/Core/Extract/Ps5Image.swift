// Based on LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GPL-3.0
import Foundation

/// The game files of a PS5 package. Fake-signed packages can be opened without their passcode, all others for debug mode need the one of their creator.
final class Ps5Image: Closeable {
    private static let readSize = 1 << 20

    private let opened: Ps5Files
    private let source: RandomSource?
    private let packedFiles: [PfsFile]

    /// All files, sorted by path.
    let files: [PackedFile]

    /// Folders without any content.
    let emptyFolders: [String]

    /// Bytes that all files need.
    let totalSize: Int

    /// - Parameter source: The package, when closing the image has to close it, too.
    init(opened: Ps5Files, source: RandomSource?) throws {
        self.opened = opened
        self.source = source
        packedFiles = opened.tree.files.sorted { $0.path < $1.path }
        files = packedFiles.map { PackedFile(path: $0.path, size: $0.contentSize) }
        emptyFolders = opened.tree.emptyFolders.sorted()
        totalSize = files.map(\.size).sumOfSizes()
        // Some characters have two forms that look the same. The console sees two names there.
        if zip(files, files.dropFirst()).contains(where: { $0.path == $1.path && $0.path.utf8.elementsEqual($1.path.utf8) }) {
            throw DamagedImageException(t(mark("LibProsperoPkg", "The file system of the package is damaged. It has two files with the same name.")))
        }
    }

    /// Writes files and returns how many there are. Existing files are replaced.
    /// - Parameter selection: Paths of ``files``, nil for all of them and the empty folders.
    func extract(_ folder: StorageFolder, _ operation: Operation, selection: (any Collection<String>)? = nil) throws -> Int {
        let wanted = selection.map { Set($0) }
        let chosen = packedFiles.filter { wanted?.contains($0.path) ?? true }
        let total = chosen.map(\.contentSize).sumOfSizes()
        try folder.requireSpace(total)
        let writer = FolderWriter(folder)
        if wanted == nil { for path in emptyFolders { try writer.folder(path) } }
        let extraction = try run(chosen, max(1, total), operation) { try writer.create($0.path) }
        try operation.report(1, 1)
        if extraction.unreadable.isEmpty { return extraction.written }
        // All other files are there. The user still has to know that some are missing.
        throw UserException(t(
            mark(
                "LibProsperoPkg",
                "{0} of {1} files cannot be read. The package was built with an old version of LibProsperoPkg that did not store how they are packed. All other files were extracted. Missing: {2}"
            ),
            extraction.unreadable.count, chosen.count, extraction.unreadable.joined(separator: ", ")
        ))
    }

    /// Writes one file with another name.
    func extractFile(_ path: String, _ folder: StorageFolder, _ name: String, _ operation: Operation) throws -> StorageFile {
        let file = try find(path)
        try folder.requireSpace(file.contentSize)
        let extraction = try run([file], max(1, file.contentSize), operation) { _ in try folder.create(name) }
        guard let written = extraction.lastFile else { throw unreadable(path) }
        return written
    }

    /// The first bytes of a file, less when it is smaller. Reads and decompresses only this part.
    func readStart(_ path: String, _ count: Int) throws -> [UInt8] { try read(path) { try $0.readUpTo(0, count) } }

    /// The complete content of a file, for example of a picture.
    func readFile(_ path: String, _ operation: Operation, maxSize: Int = 64 << 20) throws -> [UInt8] {
        try read(path) { content in
            if content.size > maxSize { throw UserException(t("The file is too large.")) }
            var data = bytes(content.size)
            for position in stride(from: 0, to: data.count, by: Self.readSize) {
                try operation.report(position, data.count, text: t("Extracting {0}", path))
                try content.readFully(position, &data, offset: position, count: min(Self.readSize, data.count - position))
            }
            return data
        }
    }

    func close() {
        opened.close()
        source?.close()
    }

    /// Opens a file for a block and explains the errors that belong to a single file.
    private func read(_ path: String, _ block: (RandomSource) throws -> [UInt8]) throws -> [UInt8] {
        let file = try find(path)
        do {
            let content = try opened.open(file)
            defer { content.close() }
            return try block(content)
        } catch is UnreadableFileException {
            throw unreadable(path)
        } catch let error as EOFException {
            throw UserException(t(mark("LibProsperoPkg", "{0} is not completely in the package."), path), cause: error)
        }
    }

    private func run(_ files: [PfsFile], _ total: Int, _ operation: Operation, _ create: @escaping (PackedSource) throws -> PendingFile) throws -> ParallelExtraction {
        let extraction = ParallelExtraction(operation: operation, total: total, create: create)
        let opened = opened
        // Files that are compressed on their own tell their size at their start.
        try extraction.run(files.map { file in PackedSource(path: file.path, size: file.isCompressed ? nil : file.size, place: file.start) { try opened.open(file) } })
        return extraction
    }

    private func find(_ path: String) throws -> PfsFile {
        var low = 0
        var high = packedFiles.count
        while low < high {
            let middle = (low + high) / 2
            if packedFiles[middle].path < path { low = middle + 1 } else { high = middle }
        }
        guard low < packedFiles.count, packedFiles[low].path == path else { throw UserException(t(mark("LibProsperoPkg", "The package has no file '{0}'."), path)) }
        return packedFiles[low]
    }

    private func unreadable(_ path: String) -> UserException {
        UserException(t(mark("LibProsperoPkg", "{0} cannot be read. The package was built with an old version of LibProsperoPkg that did not store how its data is packed."), path))
    }

    /// Opens the image of a package. Fails with a clear message when its files cannot be read.
    /// - Parameter neighbours: The folder of the package. The first part of a split package takes its details from the part "_sc.pkg" there.
    static func open(_ file: StorageFile, _ passcode: String, _ operation: Operation, neighbours: StorageFolder? = nil) throws -> Ps5Image {
        let source = try file.open()
        do {
            return try operation.watch(CloseAction { source.close() }) { _ in
                let container = try Ps5PackageContainer.open(source, file.name, neighbours)
                defer { container.close() }
                return try open(source, container, passcode, operation, true)
            }
        } catch {
            source.close()
            throw error
        }
    }

    /// - Parameter isOwner: True when closing the image closes the package, too.
    static func open(_ source: RandomSource, _ container: Ps5PackageContainer, _ passcode: String, _ operation: Operation, _ isOwner: Bool) throws -> Ps5Image {
        if passcode.utf16.count != PackageKeys.passcodeLength { throw UserException(t("The passcode needs 32 characters.")) }
        if container.type == .metadata { throw UserException(t("This package contains only metadata, no game files.")) }
        if container.type == .retail {
            throw UserException(t("The game files of store packages are encrypted with a key that only a console has. They cannot be extracted."))
        }
        try operation.begin(t("Opening the image"))
        return try Ps5Image(opened: Ps5ImageOpener(source: source, container: container, passcode: passcode, operation: operation).open(), source: isOwner ? source : nil)
    }
}
