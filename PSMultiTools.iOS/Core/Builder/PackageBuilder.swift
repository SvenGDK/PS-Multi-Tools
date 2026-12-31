// From LibProsperoPkg, a library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GNU General Public License, version 3
import Foundation

/// Builds a fake-signed package. The steps:
///
///     1. ProgramSigner        fake-signs the programs
///     2. PackageSource        sorts the files: some belong into the container, all others into the image
///     3. ImageLayout          arranges the files of the image
///     4. ImageWriter          packs and writes the image in one go
///     5. FirstBlock           makes the first block
///     6. ContainerWriter      writes the container with all hashes and its signature
///     7. InstallationArchive  writes the installation data
///
/// At the end the package is opened like every other one to compare its files, and only then it gets its name.
///
/// A console with kstuff accepts the package because of three things: the programs have the type of fake-signed ones, the image is not encrypted and has a mark in
/// its superblock, and the license is a test license. Everything else is as in the packages of the publishing tools.
final class PackageBuilder {
    /// The tables and the check at the end need very little time.
    private static let partOfContent = 0.98

    // A pixel of a picture needs as much time as so many bytes of the files.
    private static let packedBytesPerPixel = 30.0
    private static let storedBytesPerPixel = 400.0

    private static let contentIdPattern = Pattern("[A-Z]{2}[0-9]{4}-[A-Z]{4}[0-9]{5}_00-[A-Z0-9]{16}")

    private let passcode: String
    private let isAddOn: Bool
    private let isPacked: Bool
    private let entitlementKey: [UInt8]?
    private let operation: Operation
    private let encrypt: Encrypt

    /// Everything the user should know about the package, for example a picture that cannot be read.
    private(set) var warnings: [String] = []

    /// - Parameters:
    ///   - passcode: The passcode with 32 characters. The default one has only zeros.
    ///   - isPacked: Packs the files. Without it the build is faster and the package is larger.
    ///   - entitlementKey: The 16 bytes of an add-on that its application can ask for, or nil.
    ///   - encrypt: Encrypts the keys and the digest of the header.
    init(passcode: String, isAddOn: Bool, isPacked: Bool, entitlementKey: [UInt8]?, operation: Operation, encrypt: @escaping Encrypt = PackageRsa.encrypt) {
        self.passcode = passcode
        self.isAddOn = isAddOn
        self.isPacked = isPacked
        self.entitlementKey = entitlementKey
        self.operation = operation
        self.encrypt = encrypt
    }

    /// Builds the package. The content ID and the versions come from param.json.
    func build(_ files: SourceTree, _ folder: StorageFolder, _ name: String) throws -> StorageFile {
        if passcode.utf16.count != 32 { throw FormatException(t(mark("LibProsperoPkg", "The passcode must have exactly 32 characters."))) }
        if !Ps5PackageOptions.hasOnlyAllowedSigns(passcode) {
            throw FormatException(t(mark("LibProsperoPkg", "The passcode can only have letters without accents, digits, - and _.")))
        }
        let param = try PackageSource.readParam(files, isAddOn)
        try Self.checkContentId(param.contentId)
        operation.log(t(mark("LibProsperoPkg", "Reading the files...")))
        let used = PackageSource.leaveOutUnused(files, isAddOn, operation)
        if !isAddOn && !param.hasLink && used.find(ProgramSigner.mainProgram) == nil {
            warnings.append(t(mark("LibProsperoPkg", "There is no eboot.bin. A console cannot start the application.")))
        }
        let signed = try ProgramSigner.sign(used, param.sdkVersionNumber, &warnings, operation)
        let settings = PackageSettings(contentId: param.contentId, passcode: passcode, isAddOn: isAddOn, isPacked: isPacked, entitlementKey: entitlementKey)
        let source = try PackageSource.read(signed, param, settings, &warnings, operation)
        for path in try ProgramSigner.findEncrypted(signed) {
            warnings.append(t(mark("LibProsperoPkg", "{0} is encrypted and cannot start. The package needs a readable copy of it."), path))
        }
        let layout = try ImageLayout(files: source.imageFiles, emptyFolders: source.folders)
        let count = Texts.number(layout.data.count + layout.emptyFiles.count)
        operation.log(t(mark("LibProsperoPkg", "{0} file(s) for the image, {1} bytes."), count, Texts.number(layout.data.reduce(0) { $0 + $1.size })))

        let file = try folder.create(name)
        defer { file.close() }
        try write(file.target, settings, source, param, layout)
        operation.log(t(mark("LibProsperoPkg", "Checking the package...")))
        try operation.report(1, 1, text: t("Checking the package"))
        try check(file.target, layout)
        let result = try file.commit()
        operation.log(t(mark("LibProsperoPkg", "Done: {0} ({1} bytes)."), result.name, Texts.number(result.size)))
        return result
    }

    private static func checkContentId(_ id: String) throws {
        if id.isEmpty { throw FormatException(t(mark("LibProsperoPkg", "The content ID is missing, and param.json has none."))) }
        if !contentIdPattern.matches(id) {
            throw FormatException(t(mark("LibProsperoPkg", "The content ID {0} cannot be used. It has to look like UP9000-PPSA00000_00-PROSPERO00000000."), id))
        }
    }

    /// Writes all parts of the package.
    private func write(_ target: RandomTarget, _ settings: PackageSettings, _ source: PackageSource, _ param: PackageParam, _ layout: ImageLayout) throws {
        // The first block is written at the end, when everything is known.
        try target.write(0, bytes(FirstBlock.size))
        operation.log(t(mark("LibProsperoPkg", "Packing the files...")))
        try operation.report(0, 1, text: t("Packing the files"))
        let partOfFiles = Self.partOfContent * partOfFiles(layout, source.pictures)
        source.pictures.progress = operation.part(partOfFiles, Self.partOfContent)
        let image = try ImageWriter(layout: layout, target: target, start: FirstBlock.size, isPacked: isPacked, operation: operation.part(0, partOfFiles)).write()

        operation.log(t(mark("LibProsperoPkg", "Writing the container and the installation data...")))
        let firstBlock = FirstBlock.create(layout, image, param.packedContentVersion)
        let paths = (layout.data + layout.emptyFiles).map(\.path)
        let chunks = PlayGoFiles.createChunks(settings.contentId, image.parts, !isAddOn)
        let files = source.containerFiles + [
            PackageSource.createdFile(ContainerFile.imageDigests, image.digests.count * Sha3.size) { StoredDigests(image.digests) },
            PackageSource.createdFile(ContainerFile.playgoChunks, chunks),
            PackageSource.createdFile(ContainerFile.playgoHashes, PlayGoFiles.createHashTable(paths)),
            PackageSource.createdFile(ContainerFile.playgoFiles, PlayGoFiles.createFileChunks(paths.count)),
        ]
        let writer = try ContainerWriter(
            settings: settings, files: files, image: image, firstBlock: firstBlock, target: target, encrypt: encrypt, operation: operation
        )
        let container = try writer.write()

        let archive = InstallationArchive(target: target, start: container.start + container.size, operation: operation)
        let naps = NapsData(layout: layout, image: image)
        let sizes = naps.createSizes()
        try archive.add("common/etc/naps_meta_18.dat") { try naps.writeRecords($0, sizes) }
        for number in [300, 301, 302, 308] { try archive.add("common/etc/naps_meta_\(number).dat", sizes) }
        try archive.add("common/etc/pfsimage.xml") {
            try ImageDescription(settings: settings, layout: layout, image: image, container: container, param: param, playGoSize: chunks.count).write($0)
        }
        try archive.add("common/etc/playgo-chunk.dat", chunks)
        try archive.add("config/" + settings.contentId + "/playgo-chunk.crc") { output in
            for list in [[UInt32(truncatingIfNeeded: Crc32C.of(firstBlock))], image.checksums, container.checksums] {
                for part in list.chunked(1 << 14) {
                    var rows = bytes(part.count * 4)
                    for (i, checksum) in part.enumerated() { rows.putI32le(i * 4, Int(checksum)) }
                    try output.write(rows)
                }
            }
        }
        try archive.finish()
        try target.write(0, firstBlock)
        try operation.throwIfCancelled()
    }

    /// The share of the files in the time of the build. The rest is for the pictures, which need much more time for every byte.
    private func partOfFiles(_ layout: ImageLayout, _ pictures: DdsPictures) -> Double {
        let files = Double(layout.data.reduce(1) { $0 + $1.size })
        return files / (files + Double(pictures.pixels) * (isPacked ? Self.packedBytesPerPixel : Self.storedBytesPerPixel))
    }

    /// Opens the finished package like every other one and compares its files with the ones of the source.
    private func check(_ file: RandomSource, _ layout: ImageLayout) throws {
        // The messages about opening a package are of no use here.
        let quiet = Operation()
        let files: [(path: String, size: Int)]
        do {
            files = try operation.watch(CloseAction(quiet.cancel)) { _ in
                try use(Ps5PackageContainer.open(file, "", nil)) { container in
                    let opener = try Ps5ImageOpener(source: file, container: container, passcode: passcode, operation: quiet)
                    return try use(opener.open()) { opened in opened.tree.files.map { ($0.path, $0.contentSize) } }
                }
            }
        } catch where error is UserException || error is EOFException {
            throw UserException(t(mark("LibProsperoPkg", "The new package cannot be read. {0}"), describe(error)), cause: error)
        }
        let expected = (layout.data + layout.emptyFiles).map { (path: $0.path, size: $0.size) }
        if !files.sorted(by: { $0.path < $1.path }).elementsEqual(expected.sorted { $0.path < $1.path }, by: ==) {
            throw UserException(t(mark("LibProsperoPkg", "The new package does not contain the files of the source folder.")))
        }
    }

    /// The digests of the image as the container has them: each one is stored backwards.
    private final class StoredDigests: RandomSource {
        private let digests: DigestList

        init(_ digests: DigestList) { self.digests = digests }

        var size: Int { digests.count * Sha3.size }

        func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) -> Int {
            if position >= size { return -1 }
            let wanted = min(count, size - position)
            var done = 0
            while done < wanted {
                let digest = digests[(position + done) / Sha3.size]
                let inside = (position + done) % Sha3.size
                let part = min(Sha3.size - inside, wanted - done)
                for i in 0..<part { buffer.storeBytes(of: digest[Sha3.size - 1 - inside - i], toByteOffset: done + i, as: UInt8.self) }
                done += part
            }
            return wanted
        }
    }
}
