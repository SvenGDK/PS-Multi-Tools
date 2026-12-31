// Based on LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GPL-3.0
import Foundation

/// What a PS5 package file is.
enum Ps5Type {
    /// Metadata only, for example the last part "_sc.pkg" of a split package.
    case metadata

    /// Complete image for consoles in debug mode.
    case debug

    /// Complete image of the store. Its files are encrypted.
    case retail
}

/// The places of the parts of a PS5 package, and its container with the metadata: param.json, pictures, trophies and licenses.
final class Ps5PackageContainer: Closeable {
    /// The first block of a complete package.
    struct FirstBlock {
        let offset: Int
        let size: Int

        /// Place of the superblock of the image.
        let superblock: Int
        let container: Int

        init(_ head: [UInt8]) {
            offset = head.i64le(0x10)
            size = head.i64le(0x18)
            superblock = head.i64le(0x20)
            container = head.i64le(0x58)
        }
    }

    private static let metadataMagic: [UInt8] = [0x7F, 0x43, 0x4E, 0x54]
    private static let imageMagic: [UInt8] = [0x7F, 0x46, 0x49, 0x48]
    private static let splitPart = Pattern("(.+)_[0-9]+\\.pkg", ignoreCase: true)
    private static let headerSize = 0x5A0
    private static let mostEntries = 0x10000
    private static let mostParamBytes = 4 << 20
    private static let checkValueSize = 32
    private static let paramJson = 0x2000

    let type: Ps5Type

    /// The file that has the container. It is another one when only the first part of a split package was opened.
    let file: RandomSource

    /// Name of that file.
    let fileName: String

    /// The first block with the place of the image. Files with metadata only have none.
    let image: FirstBlock?

    /// True when the container is not in the package that was opened.
    let isNeighbour: Bool
    let contentId: String
    let entries: [PackageEntry]

    /// The title in param.json, else the title ID.
    let title: String

    /// The end of the container. Packages for debug mode have an archive with installation data there.
    let end: Int

    private init(_ type: Ps5Type, _ file: RandomSource, _ fileName: String, _ image: FirstBlock?, _ isNeighbour: Bool, _ start: Int) throws {
        self.type = type
        self.file = file
        self.fileName = fileName
        self.image = image
        self.isNeighbour = isNeighbour
        let head = try file.readAt(start, Self.headerSize)
        contentId = head.zeroTerminatedAscii(0x40, 0x24)
        end = start &+ head.i64be(0x20) &+ head.i64be(0x28)
        let count = head.u32be(0x10)
        let table = head.u32be(0x18)
        if count > Self.mostEntries { throw DamagedImageException(t(mark("LibProsperoPkg", "The container of the package is damaged. It has too many entries."))) }
        if start + table + count * PackageEntry.rowSize > file.size { throw EOFException() }
        entries = try PackageEntry.readTable(file, start, table, count, false)
        title = try Self.titleOf(entries, file, contentId)
    }

    func find(_ id: Int) -> PackageEntry? { entries.first { $0.id == id } }

    private static func titleOf(_ entries: [PackageEntry], _ file: RandomSource, _ contentId: String) throws -> String {
        var param: JsonObject?
        if let entry = entries.first(where: { $0.name.equalsIgnoreCase("param.json") }), !entry.isEncrypted && entry.size <= mostParamBytes && entry.fitsInto(file) {
            param = JsonText.objectOf(String(decoding: try entry.read(file), as: UTF8.self))
        }
        if let languages = param?.obj("localizedParameters") {
            for language in [languages.text("defaultLanguage"), "en-US", "en-GB", "ja-JP", "ko-KR", "zh-Hant", "zh-Hans", "ar-AE"] + languages.names {
                if let title = languages.obj(language)?.text("titleName").trim().nilIfEmpty { return title }
            }
        }
        return titleIdOf(contentId).nilIfEmpty ?? param?.text("titleId").nilIfEmpty ?? titleIdOf(param?.text("contentId") ?? "")
    }

    /// The third part of a content ID, for example "PPSA01234" of "UP9000-PPSA01234_00-NAMEOFTHEPACKAGE".
    private static func titleIdOf(_ contentId: String) -> String {
        let signs = Array(contentId.unicodeScalars)
        return signs.count >= 16 && signs[6] == "-" ? String(String.UnicodeScalarView(signs[7..<16])) : ""
    }

    /// Checks the passcode. The image of a fake-signed package can be read without it, so a wrong one would only be noticed in the content of the encrypted files.
    /// The container has a check value for each of its seven keys.
    func isPasscode(_ passcode: String) throws -> Bool {
        if passcode.utf16.count != PackageKeys.passcodeLength || contentId.utf16.count != PackageKeys.contentIdLength { return false }
        let at = (PackageKeys.metadata + 1) * Self.checkValueSize
        guard let table = find(PackageEntry.keys), table.size >= at + Self.checkValueSize else { return false }
        let key = PackageKeys.fromPasscode(contentId, passcode, PackageKeys.metadata, PackageKeys.sha3)
        return PackageKeys.checkValue(key, PackageKeys.sha3) == (try file.readAt(table.offset + at, Self.checkValueSize))
    }

    /// The key for an encrypted entry.
    func keyOf(_ entry: PackageEntry, _ passcode: String) -> [UInt8] { PackageKeys.fromPasscode(contentId, passcode, entry.keyIndex, PackageKeys.sha3) }

    func close() { if isNeighbour { file.close() } }

    private static func typeOf(_ file: RandomSource) throws -> Ps5Type? {
        let head = try file.readUpTo(0, 6)
        if head.count < 6 { return nil }
        if head.hasAt(0, metadataMagic) { return .metadata }
        if !head.hasAt(0, imageMagic) { return nil }
        return head[5] == 0x80 ? .retail : head[5] == 0 ? .debug : nil
    }

    /// Reads the headers of a package.
    /// - Parameters:
    ///   - name: Name of the file for messages.
    ///   - neighbours: The folder of the file. The first part of a split package takes its details from the part "_sc.pkg" there.
    static func open(_ file: RandomSource, _ name: String, _ neighbours: StorageFolder?) throws -> Ps5PackageContainer {
        let base = splitPart.matchEntire(name)?[1]
        guard let type = try typeOf(file) else {
            throw UserException(base.map { t("{0} is a middle part of a split package. Open {1}_sc.pkg.", name, $0) } ?? t("{0} is not a PS5 package.", name))
        }
        var container: Ps5PackageContainer?
        do {
            let image = type == .metadata ? nil : FirstBlock(try file.readAt(0, 0x100))
            let opened: Ps5PackageContainer
            if let image, !isInside(image.container, file) {
                opened = try openNeighbour(type, image, name, base, neighbours)
            } else {
                opened = try Ps5PackageContainer(type, file, name, image, false, image?.container ?? 0)
            }
            container = opened
            if opened.find(paramJson) == nil && opened.find(PackageEntry.paramSfo) != nil { throw UserException(t("{0} is a PS4 package.", name)) }
            return opened
        } catch {
            container?.close()
            if !isDamage(error) { throw error }
            let reason = (error as? DamagedImageException)?.message ?? t(mark("LibProsperoPkg", "The package is damaged or not complete."))
            throw UserException(Texts.sentences(t("{0} is damaged or incomplete.", name), reason), cause: error)
        }
    }

    private static func isInside(_ container: Int, _ file: RandomSource) -> Bool { container >= 1 && container <= file.size - headerSize }

    /// The last part of a split package starts with the container.
    private static func openNeighbour(_ type: Ps5Type, _ image: FirstBlock, _ name: String, _ base: String?, _ neighbours: StorageFolder?) throws -> Ps5PackageContainer {
        // A package with only two files has no number in the name of the first one.
        let last = (base ?? FileNames.stem(name)) + "_sc.pkg"
        guard let part = try neighbours?.find(last) as? StorageFile else {
            throw UserException(
                base == nil ? t("{0} is incomplete. Its details are in the missing end of the file.", name)
                    : t("{0} is incomplete. Its details are in {1}, which is not in the same folder.", name, last)
            )
        }
        let file = try part.open()
        do {
            guard let lastType = try typeOf(file) else { throw DamagedImageException(t(mark("LibProsperoPkg", "This is not a PS5 package."))) }
            let start = lastType == .metadata ? 0 : try file.readAt(0, 0x100).i64le(0x58)
            if lastType != .metadata && !isInside(start, file) { throw UserException(t("{0} contains no package details.", last)) }
            return try Ps5PackageContainer(type, file, part.name, image, true, start)
        } catch {
            file.close()
            throw error
        }
    }
}
