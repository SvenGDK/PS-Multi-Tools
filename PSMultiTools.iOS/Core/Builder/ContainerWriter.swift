// From LibProsperoPkg, a library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GNU General Public License, version 3
// The library names LibOrbisPkg as the source of this part, Copyright (c) 2018-2020 Maxton. License: LGPL-3.0
import Foundation

/// What is built.
struct PackageSettings {
    /// The content ID with 36 characters.
    let contentId: String
    /// The passcode with 32 characters.
    let passcode: String
    let isAddOn: Bool
    /// Packs the files. Without it the build is faster and the package is larger.
    let isPacked: Bool
    /// The 16 bytes of an add-on that its application can ask for, nil when it has none.
    var entitlementKey: [UInt8]?
}

/// A file for the container.
struct ContainerFile {
    static let digests = 0x0001
    static let entryKeys = 0x0010
    static let imageKey = 0x0020
    static let generalDigests = 0x0080
    static let entries = 0x0100
    static let entryNames = 0x0200
    static let licenseDat = 0x0400
    static let licenseInfo = 0x0401
    static let nptitleDat = 0x0402
    static let npbindDat = 0x0403
    static let imageDigests = 0x040A
    static let playgoChunks = 0x1001
    static let paramJson = 0x2000
    static let playgoHashes = 0x2010
    static let playgoFiles = 0x2011
    static let activitiesNpbind = 0x2020
    static let trophiesNpbind = 0x2021

    /// Number of the entry.
    let id: Int
    /// Path below sce_sys.
    let name: String
    let source: SourceFile
}

/// The digests of a package by the number of their bit in the container. All of them are SHA3-256.
///
///     content        0x40 to 0x78 of the container header, the game digest and 32 zeros
///     game, target   the superblock of the outer image. The first block of the package has it three times
///     header         0x00 to 0x40 and 0x400 to 0x480 of the container header
///     system         the digests of the pictures and sounds, one after the other
///     param          param.json
///     playgo         the digests of the three PlayGo files, one after the other
///     trophy         the digests of the trophy and activity files, one after the other
enum PackageDigest {
    static let content = 1
    static let game = 2
    static let header = 3
    static let system = 4
    static let param = 6
    static let playgo = 7
    static let trophy = 8
    static let target = 12
    static let count = 14
}

/// A finished container.
struct Container {
    struct Entry {
        let name: String
        let offset: Int
        let size: Int
    }

    static let body = 0x2000
    static let versionDate = 0x2020_0722
    static let versionHash = 0x01FE_52E9

    /// The place in the package.
    let start: Int
    let size: Int
    /// The files in front of this place are installed first.
    let mandatorySize: Int
    let bodyDigest: [UInt8]
    /// The digests by their number in ``PackageDigest``, nil for the ones that are not used.
    let digests: [[UInt8]?]
    /// The seal of the header.
    let packageDigest: [UInt8]
    /// The digest of the first block of the package.
    let firstBlockDigest: [UInt8]
    /// All files in the order of their data.
    let files: [Entry]
    /// CRC-32C of every 64 KB.
    let checksums: [UInt32]
}

/// Writes the container of a package: param.json, pictures, PlayGo data and other system files, the hashes of the image, the keys and the hashes of everything.
///
/// Layout (big-endian):
///
///     0x0000  header, its seal at 0x0FE0, the signature at 0x1000
///     0x2000  keys, key of the image, digests, table of the entries, hashes of the entries, names
///             param.json, licenses and network files, hashes of the image, all other files by their number
///
/// The table of the entries, their hashes and the names are sorted by the numbers of the entries.
final class ContainerWriter {
    private final class Entry {
        let id: Int
        let name: String
        let size: Int
        /// Nil for the tables of the container.
        let file: ContainerFile?
        var place = 0
        var namePlace = 0

        /// The hash of the bytes in the container.
        var digest: [UInt8] = []

        /// The hash of the file. It differs from the one above when the file is encrypted.
        var plainDigest: [UInt8] = []

        init(_ id: Int, _ size: Int, name: String = "", file: ContainerFile? = nil) {
            self.id = id
            self.name = name
            self.size = size
            self.file = file
        }

        var keyIndex: Int { ContainerWriter.keyIndexOf(id) }

        /// The row in the table of the container.
        func toRow() -> [UInt8] {
            var row = bytes(rowSize)
            for (i, value) in [id, namePlace, flagsOf(id), keyIndex << 12, place, size].enumerated() { row.putI32be(i * 4, value) }
            return row
        }
    }

    private static let rowSize = 0x20
    private static let idSize = 0x30
    private static let seal = 0xFE0
    private static let signature = 0x1000
    private static let imageKeySize = 0x800
    private static let digestsHeader = 0x20
    private static let smallestSize = 2 * FileSystem.blockSize
    private static let bufferSize = 1 << 20

    /// Number of tables in front of the files.
    private static let tables = 6

    /// Licenses and other entries in front of this number have no name in the container.
    private static let firstNamed = 0x1000

    private let settings: PackageSettings
    private let image: ImageResult
    private let target: RandomTarget
    private let encrypt: Encrypt
    private let operation: Operation

    private let start: Int
    private let firstBlockDigest: [UInt8]
    private let files: [Entry]
    private let names: [String]

    // The first entries are the tables of the container.
    private let entryKeys: Entry
    private let imageKey: Entry
    private let generalDigests: Entry
    private let rows: Entry
    private let digests: Entry
    private let nameList: Entry
    private let entries: [Entry]
    private let sorted: [Entry]
    private let size: Int
    private let imageDigests: Entry

    /// - Parameters:
    ///   - target: The package. The container is behind the image.
    ///   - encrypt: Encrypts the keys and the digest of the header. The result is different every time.
    init(
        settings: PackageSettings, files: [ContainerFile], image: ImageResult, firstBlock: [UInt8], target: RandomTarget, encrypt: @escaping Encrypt, operation: Operation
    ) throws {
        self.settings = settings
        self.image = image
        self.target = target
        self.encrypt = encrypt
        self.operation = operation
        start = FirstBlock.size + image.size
        firstBlockDigest = Sha3.hash(firstBlock)
        self.files = try files.sorted { (Self.groupOf($0.id), $0.id) < (Self.groupOf($1.id), $1.id) }.map { file in
            try Self.checkSize(file.source.size)
            return Entry(file.id, file.source.size, name: file.id < Self.firstNamed ? "" : file.name, file: file)
        }

        let count = Self.tables + files.count
        entryKeys = Entry(ContainerFile.entryKeys, Sha3.size + PackageRsa.packageKeys * (Sha3.size + PackageRsa.size))
        imageKey = Entry(ContainerFile.imageKey, Self.imageKeySize)
        generalDigests = Entry(ContainerFile.generalDigests, Self.digestsHeader + PackageDigest.count * Sha3.size)
        rows = Entry(ContainerFile.entries, count * Self.rowSize)
        digests = Entry(ContainerFile.digests, count * Sha3.size)

        // The list of names starts with an empty one.
        var names: [String] = []
        var namesSize = 1
        for entry in self.files.sorted(by: { $0.id < $1.id }) where !entry.name.isEmpty {
            entry.namePlace = namesSize
            names.append(entry.name)
            namesSize += entry.name.utf8.count + 1
        }
        self.names = names
        nameList = Entry(ContainerFile.entryNames, namesSize)
        entries = [entryKeys, imageKey, generalDigests, rows, digests, nameList] + self.files
        sorted = entries.sorted { $0.id < $1.id }

        var place = Container.body
        for entry in entries {
            entry.place = place
            place = (place + entry.size + 15) & ~15
            try Self.checkSize(place)
        }
        size = max(Self.smallestSize, (place + FileSystem.blockSize - 1) / FileSystem.blockSize * FileSystem.blockSize)
        try Self.checkSize(size)
        imageDigests = self.files.first { $0.id == ContainerFile.imageDigests }!
    }

    func write() throws -> Container {
        try writeFiles()
        var header = createHeader()
        let digests = createDigests(header)
        let table = try writeTables(&header, digests)
        // The rest of the blocks is as it is in the package, so the hash of all entries is made from there.
        var checksums: [UInt32] = []
        let body = try hashBody(&checksums)
        header.put(0x160, body)
        header.put(0x140, table)

        let seal = Sha3.hash(header, offset: 0, count: Self.seal)
        header.put(Self.seal, seal)
        header.put(Self.signature, try encrypt(try PackageRsa.header, Sha3.hash(header, offset: 0, count: Self.signature)))
        try target.write(start, header)
        checksums[0] = Self.checksumOf(try target.readAt(start, FileSystem.blockSize))
        return Container(
            start: start, size: size, mandatorySize: imageDigests.place, bodyDigest: body, digests: digests, packageDigest: seal, firstBlockDigest: firstBlockDigest,
            files: files.map { Container.Entry(name: $0.file!.name, offset: $0.place, size: $0.size) }, checksums: checksums
        )
    }

    // MARK: Files

    /// Writes all files and the zeros between them.
    private func writeFiles() throws {
        let stream = TargetOutput(target, start: start + files[0].place)
        for entry in files {
            try stream.writeZeros(start + entry.place - stream.position)
            // A large picture is made here, and its memory has to be free for the next one.
            try autoreleasepool { if entry.keyIndex > 0 { try writeEncrypted(entry, stream) } else { try writeFile(entry, stream) } }
        }
        try stream.writeZeros(start + size - stream.position)
        try stream.flush()
    }

    private func writeFile(_ entry: Entry, _ stream: TargetOutput) throws {
        let sha3 = Sha3()
        let source = try entry.file!.source.open()
        defer { source.close() }
        var buffer = bytes(min(entry.size, Self.bufferSize))
        var done = 0
        while done < entry.size {
            try operation.throwIfCancelled()
            let count = min(buffer.count, entry.size - done)
            try read(entry) { try source.readFully(done, &buffer, offset: 0, count: count) }
            sha3.update(buffer, offset: 0, count: count)
            try stream.write(buffer, 0, count)
            done += count
        }
        entry.digest = sha3.digest()
        entry.plainDigest = entry.digest
    }

    /// Licenses and network files are encrypted with one of the keys of the package. Zeros fill them up to a multiple of 16 bytes.
    private func writeEncrypted(_ entry: Entry, _ stream: TargetOutput) throws {
        let source = try entry.file!.source.open()
        defer { source.close() }
        var plain = bytes(entry.size)
        try read(entry) { try source.readFully(0, &plain) }
        entry.plainDigest = Sha3.hash(plain)
        let key = Sha3.hash(entry.toRow(), keyOf(entry.keyIndex))
        let data = aesCbc(key.part(16, 16), key.part(0, 16), plain + bytes(-plain.count & 15), false)
        try stream.write(data)
        entry.digest = Sha3.hash(data)
    }

    private func read(_ entry: Entry, _ read: () throws -> Void) throws {
        do {
            try read()
        } catch let error as EOFException {
            throw UserException(t(mark("LibProsperoPkg", "'{0}' got smaller during the build."), entry.file!.source.path), cause: error)
        }
    }

    /// One of the seven keys of the package.
    private func keyOf(_ index: Int) -> [UInt8] { PackageKeys.fromPasscode(settings.contentId, settings.passcode, index, PackageKeys.sha3) }

    // MARK: Tables

    /// Writes all tables and sets the hashes in the header that belong to them. Returns the hash of the table with the hashes.
    private func writeTables(_ header: inout [UInt8], _ packageDigests: [[UInt8]?]) throws -> [UInt8] {
        let keys = try createEntryKeys()
        let imageKeys = try createImageKey()
        let general = createGeneralDigests(packageDigests)
        let table: [UInt8] = sorted.flatMap { $0.toRow() }
        var list: [UInt8] = [0]
        for name in names { list += FileSystem.bytesOf(name) + [0] }
        entryKeys.digest = Sha3.hash(keys)
        imageKey.digest = Sha3.hash(imageKeys)
        generalDigests.digest = Sha3.hash(general)
        rows.digest = Sha3.hash(table)
        nameList.digest = Sha3.hash(list)
        // The table of the hashes has no hash of itself.
        digests.digest = bytes(Sha3.size)
        let hashes: [UInt8] = sorted.flatMap { $0.digest }

        let stream = TargetOutput(target, start: start + Container.body)
        for (entry, data) in [(entryKeys, keys), (imageKey, imageKeys), (generalDigests, general), (rows, table), (digests, hashes), (nameList, list)] {
            try stream.writeZeros(start + entry.place - stream.position)
            try stream.write(data)
        }
        try stream.writeZeros(start + files[0].place - stream.position)
        try stream.flush()

        header.put(0x100, Sha3.hash(keys, imageKeys, general, table, hashes))
        header.put(0x120, Sha3.hash(keys, imageKeys, general, table.part(0, Self.tables * Self.rowSize)))
        header.put(0x520, imageKey.digest)
        header.put(0x540, imageDigests.digest)
        return Sha3.hash(hashes)
    }

    /// The seven keys of the package. They are made from the content ID and the passcode, and each one is encrypted with a public key of its own. The first one
    /// is the passcode itself.
    private func createEntryKeys() throws -> [UInt8] {
        var id = bytes(Self.idSize)
        id.put(0, FileSystem.bytesOf(settings.contentId))
        var data = Sha3.hash(id)
        let keys = (0..<PackageRsa.packageKeys).map(keyOf)
        for key in keys { data += PackageKeys.checkValue(key, PackageKeys.sha3) }
        for (i, key) in keys.enumerated() { data += try encrypt(try PackageRsa.key(i), i == 0 ? FileSystem.bytesOf(settings.passcode) : key) }
        return data
    }

    /// The encrypted key of the image. The entry has a fixed size, so the key is in it several times, and the last one is cut off. The image of a fake-signed
    /// package needs no key.
    private func createImageKey() throws -> [UInt8] {
        let key = keyOf(PackageKeys.image)
        var data: [UInt8] = []
        while data.count < Self.imageKeySize { data += try encrypt(try PackageRsa.image, key) }
        return data.part(0, Self.imageKeySize)
    }

    /// The table starts with 0xD256, the type 0x0102, 24 zeros and the bits of the digests that are used.
    private func createGeneralDigests(_ packageDigests: [[UInt8]?]) -> [UInt8] {
        var data = bytes(generalDigests.size)
        data.putU16be(0, 0xD256)
        data.putU16be(2, 0x0102)
        var used = 0
        for (i, digest) in packageDigests.enumerated() {
            guard let digest else { continue }
            used |= 1 << i
            data.put(Self.digestsHeader + (i - 1) * Sha3.size, digest)
        }
        data.putI32be(Self.digestsHeader - 4, used)
        return data
    }

    // MARK: Header

    private func createHeader() -> [UInt8] {
        var header = bytes(Container.body)
        let hasLicense = files.contains { $0.id == ContainerFile.licenseDat }
        let id = FileSystem.bytesOf(settings.contentId)
        header.putI32be(0x000, 0x7F43_4E54) // 0x7F and "CNT"
        // The console checks the signature of a header only when the first value has the bit 0x00020000 and the first byte of the second one is negative.
        header.putI32be(0x004, 0x0002_0001)
        header.putI32be(0x008, 0x8000_0000)
        header.putI32be(0x00C, 0xC)
        header.putI32be(0x010, entries.count)
        header.putU16be(0x014, Self.tables)
        header.putU16be(0x016, entries.count)
        header.putI32be(0x018, rows.place)
        header.putI32be(0x01C, entries.prefix(Self.tables - 1).reduce(0) { $0 + $1.size })
        header.putI64be(0x020, Container.body)
        header.putI64be(0x028, size - Container.body)
        header.putI64be(0x030, imageDigests.place)
        header.put(0x040, id)
        header.putI32be(0x070, hasLicense ? 0x10 : 0)
        header.putI32be(0x074, LicenseFiles.contentTypeOf(settings.isAddOn))
        header.putI32be(0x078, hasLicense ? 0x0A02_0000 : 0x0202_0000)
        header.putI32be(0x07C, settings.isAddOn ? 0 : size)
        // Fixed values of the format. The console refuses packages without them.
        header.putI32be(0x080, Container.versionDate)
        header.putI32be(0x084, Container.versionHash)
        header.putI32be(0x09C, hasLicense ? 1 : 0)
        header.put(0x200, id)

        header.putI32be(0x400, 1)
        header.putI32be(0x404, 1) // number of images
        header.putI32be(0x408, 0xA000_0000)
        header.putI32be(0x40C, 0x0000_030C)
        header.putI64be(0x410, FirstBlock.size)
        header.putI64be(0x418, image.size)
        header.putI64be(0x428, start + size)
        header.putI64be(0x430, start + size)
        header.putI32be(0x438, FirstBlock.size)
        image.digests.copyTo(image.superblock, &header, 0x440)
        header.put(0x460, firstBlockDigest)
        header.put(0x4A0, Array(OuterTables.plainImageSeed.utf8))
        header.putI64be(0x4B0, start)
        header.putI64be(0x4B8, size)
        header.putI32be(0x510, imageKey.place)
        header.putI32be(0x514, imageKey.size)
        header.putI32be(0x518, imageDigests.place)
        header.putI32be(0x51C, imageDigests.size)
        return header
    }

    private func createDigests(_ header: [UInt8]) -> [[UInt8]?] {
        var digests = [[UInt8]?](repeating: nil, count: PackageDigest.count + 1)
        let game = image.digests[image.superblock]
        digests[PackageDigest.content] = Sha3.hash(header.part(0x40, 0x38), game, bytes(Sha3.size))
        digests[PackageDigest.game] = game
        digests[PackageDigest.target] = game
        digests[PackageDigest.header] = Sha3.hash(header.part(0, 0x40), header.part(0x400, 0x80))
        digests[PackageDigest.param] = files.first { $0.id == ContainerFile.paramJson }!.plainDigest
        digests[PackageDigest.system] = digestOf { (0x1002..<0x1480).contains($0) || (0x2030..<0x2100).contains($0) }
        digests[PackageDigest.playgo] = digestOf { $0 == ContainerFile.playgoChunks || $0 == ContainerFile.playgoHashes || $0 == ContainerFile.playgoFiles }
        digests[PackageDigest.trophy] = digestOf { (0x1480..<0x14C0).contains($0) }
        return digests
    }

    /// The digest of a group of files: the hash of their hashes, in the order of their numbers.
    private func digestOf(_ belongs: (Int) -> Bool) -> [UInt8]? {
        let group = sorted.filter { $0.file != nil && belongs($0.id) }
        let digests: [UInt8] = group.flatMap { $0.plainDigest }
        return group.isEmpty ? nil : Sha3.hash(digests)
    }

    /// Reads everything behind the header. Returns its hash and gives the checksums of all blocks. The first one is not finished then.
    private func hashBody(_ checksums: inout [UInt32]) throws -> [UInt8] {
        let sha3 = Sha3()
        var buffer = bytes(FileSystem.blockSize)
        for place in stride(from: 0, to: size, by: buffer.count) {
            try operation.throwIfCancelled()
            let from = place == 0 ? Container.body : 0
            try target.readFully(start + place + from, &buffer, offset: from)
            sha3.update(buffer, offset: from)
            checksums.append(Self.checksumOf(buffer))
        }
        return sha3.digest()
    }

    private static func checksumOf(_ block: [UInt8]) -> UInt32 { UInt32(truncatingIfNeeded: Crc32C.of(block)) }

    private static func checkSize(_ size: Int) throws {
        if size > Int(Int32.max) { throw UserException(t("The files in sce_sys are too large for a package.")) }
    }

    /// The console installs the first files before all others: param.json, licenses and network files, and the hashes of the image.
    private static func groupOf(_ id: Int) -> Int {
        switch id {
        case ContainerFile.paramJson: 0
        case ..<ContainerFile.imageDigests, ContainerFile.activitiesNpbind, ContainerFile.trophiesNpbind: 1
        case ContainerFile.imageDigests: 2
        default: 3
        }
    }

    /// Licenses and network files are encrypted with one of the seven keys of the package.
    private static func keyIndexOf(_ id: Int) -> Int {
        switch id {
        case ContainerFile.licenseInfo: 2
        case ContainerFile.licenseDat, ContainerFile.nptitleDat, ContainerFile.npbindDat, ContainerFile.activitiesNpbind, ContainerFile.trophiesNpbind: 3
        default: 0
        }
    }

    private static func flagsOf(_ id: Int) -> Int {
        switch id {
        case ContainerFile.digests, ContainerFile.entryNames: 0x4000_0000
        case ContainerFile.entryKeys, ContainerFile.imageKey, ContainerFile.generalDigests, ContainerFile.entries: 0x6000_0000
        case ContainerFile.paramJson: 0
        default: keyIndexOf(id) > 0 ? 0x8000_0000 : 0x0800_0000
        }
    }
}
