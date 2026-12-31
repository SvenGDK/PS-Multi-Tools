// Based on LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GPL-3.0
import Foundation

/// What is taken out of a PS5 package.
struct Ps5ExtractOptions {
    /// The 32 characters of the creator. Needed for the game files and for licenses and network files.
    var passcode = String(repeating: "0", count: PackageKeys.passcodeLength)

    /// The files of the app. Only possible for packages for debug mode. Nil takes them when it is possible.
    var withGameFiles: Bool?

    /// Tables for the installer (sce_suppl), as the publishing tools extract them.
    var withInstallationData = false
}

struct Ps5ExtractResult {
    /// Number of written files.
    let files: Int

    /// Names of entries that cannot be read with the passcode. They are saved as they are stored.
    let encrypted: [String]
}

/// Extracts PS5 packages into the folder layout of an app: game files, sce_sys with param.json and pictures, sce_suppl.
final class Ps5PackageExtractor: Closeable {
    /// Entries that only a console can read are saved here.
    private static let encryptedFolder = "encrypted"

    private let source: RandomSource
    private let options: Ps5ExtractOptions
    private let container: Ps5PackageContainer
    private let image: Ps5Image?
    private let isPasscode: Bool
    private let installation: InstallationData?

    /// The metadata files.
    private let entries: [PackageEntry]

    /// All files that can be written: the game files, the metadata in "sce_sys" and the installation data in "sce_suppl". Entries that only a console can read are in
    /// "encrypted".
    let files: [PackedFile]

    /// Bytes that all files need.
    let totalSize: Int

    private init(_ source: RandomSource, _ name: String, _ options: Ps5ExtractOptions, _ neighbours: StorageFolder?, _ operation: Operation) throws {
        self.source = source
        self.options = options
        let container = try Ps5PackageContainer.open(source, name, neighbours)
        self.container = container
        entries = container.entries.filter { !$0.isTable }
        do {
            operation.log(Texts.listOf([container.title, container.contentId]))
            image = options.withGameFiles ?? (container.type == .debug) ? try Ps5Image.open(source, container, options.passcode, operation, false) : nil
            isPasscode = try container.isPasscode(options.passcode)
            // Packages of the store have the installation data in encrypted form.
            let hasInstallation = options.withInstallationData && container.type == .debug && !container.isNeighbour
            installation = hasInstallation ? try InstallationData.read(source, container.end) : nil
        } catch {
            container.close()
            throw error
        }
        let metadata = entries.map { [isPasscode] in PackedFile(path: Self.pathOf($0, container, isPasscode), size: $0.size) }
        let tables = (installation?.files ?? []).map { PackedFile(path: Self.pathOf($0), size: $0.size) }
        files = ((image?.files ?? []) + metadata + tables).distinctBy(\.path)
        totalSize = files.map(\.size).sumOfSizes()
    }

    var contentId: String { container.contentId }

    /// The title in param.json, else the title ID.
    var title: String { container.title }

    /// False when the game files are left out, because only a console can read them or because the package has none.
    var hasGameFiles: Bool { image != nil }

    /// Writes the files. Existing files are replaced.
    /// - Parameter selection: Paths of ``files``, nil for all of them and the empty folders.
    func extract(_ folder: StorageFolder, _ operation: Operation, selection: (any Collection<String>)? = nil) throws -> Ps5ExtractResult {
        let wanted = selection.map { Set($0) }
        func isWanted(_ path: String) -> Bool { wanted?.contains(path) ?? true }
        try folder.requireSpace(files.filter { isWanted($0.path) }.map(\.size).sumOfSizes())
        let gameFiles = (image?.files ?? []).filter { isWanted($0.path) }
        if !gameFiles.isEmpty { operation.log(Texts.listOf([Counts.files(gameFiles.count), ByteSize.format(gameFiles.map(\.size).sumOfSizes())])) }

        let writer = FolderWriter(folder)
        var encrypted: [String] = []
        var count = 0
        let metadata = gameFiles.isEmpty ? operation : operation.part(0, 0.02)
        let chosen = entries.filter { isWanted(Self.pathOf($0, container, isPasscode)) }
        let total = max(1, chosen.map(\.size).sumOfSizes())
        var done = 0
        for entry in chosen {
            try metadata.report(done, total, text: t("Extracting {0}", entry.name))
            let path = Self.pathOf(entry, container, isPasscode)
            if Self.isLocked(entry, isPasscode) {
                encrypted.append(entry.name)
                operation.log(t("{0} is encrypted for the console. It is saved as it is: {1}/{2}", entry.name, Self.encryptedFolder, path.substringAfter("/")))
            }
            let file = try writer.create(path)
            defer { file.close() }
            try entry.copyTo(file.target, container.file, entry.isEncrypted && isPasscode ? container.keyOf(entry, options.passcode) : nil, PackageKeys.sha3, operation)
            _ = try file.commit()
            done += entry.size
            count += 1
        }
        if let installation {
            for member in installation.files where isWanted(Self.pathOf(member)) {
                let path = Self.pathOf(member)
                try metadata.report(done, total, text: t("Extracting {0}", path))
                let file = try writer.create(path)
                defer { file.close() }
                try installation.copyTo(file.target, member, operation)
                _ = try file.commit()
                count += 1
            }
        }
        // The game files are the last ones, because some of them cannot be read in packages of old versions of LibProsperoPkg.
        if let image { count += try image.extract(folder, operation.part(0.02, 1), selection: selection) }
        try operation.report(1, 1)
        return Ps5ExtractResult(files: count, encrypted: encrypted)
    }

    func close() {
        image?.close()
        container.close()
        source.close()
    }

    /// The passcodes of store packages are not known.
    private static func isLocked(_ entry: PackageEntry, _ isPasscode: Bool) -> Bool { entry.isEncrypted && !isPasscode }

    private static func pathOf(_ entry: PackageEntry, _ container: Ps5PackageContainer, _ isPasscode: Bool) -> String {
        isLocked(entry, isPasscode) ? "\(encryptedFolder)/\(container.fileName)_\(hex(entry.id))" : "sce_sys/\(entry.name)"
    }

    private static func pathOf(_ member: InstallationData.Member) -> String { "sce_suppl/\(member.path)" }

    /// Opens a package. The passcode is checked, so nothing is written with a wrong one.
    /// - Parameter neighbours: The folder of the package. The first part of a split package takes its details from the part "_sc.pkg" there.
    static func open(_ file: StorageFile, _ options: Ps5ExtractOptions, _ operation: Operation, neighbours: StorageFolder? = nil) throws -> Ps5PackageExtractor {
        let source = try file.open()
        do {
            return try operation.watch(CloseAction { source.close() }) { _ in try Ps5PackageExtractor(source, file.name, options, neighbours, operation) }
        } catch {
            source.close()
            throw error
        }
    }
}
