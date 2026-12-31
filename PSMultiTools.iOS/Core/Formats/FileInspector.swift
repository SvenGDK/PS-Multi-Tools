import Foundation

/// Recognizes files by their content first and by their name second.
enum FileInspector {
    private static let maxTableSize = 1 << 20

    /// Kind of a file or folder. Never fails: files that cannot be read are unknown.
    static func identify(_ entry: StorageEntry) -> FileKind {
        do {
            if let folder = entry as? StorageFolder { return try identifyFolder(folder) }
            if let file = entry as? StorageFile { return try identifyFile(file) }
        } catch {}
        return .unknown
    }

    /// Kinds of files that the user opens together. A sound track of a disc looks like any other BIN file. Only the CUE sheet next to it tells what it is.
    static func identify(_ entries: [StorageEntry]) -> [(entry: StorageEntry, kind: FileKind)] {
        let files = entries.map { (entry: $0, kind: identify($0)) }
        if !files.contains(where: { $0.kind == .cue }) { return files }
        return files.map { ($0.entry, $0.kind == .payload && [".bin", ".img"].contains(FileNames.ending($0.entry.name)) ? .rawImage : $0.kind) }
    }

    private static func identifyFolder(_ folder: StorageFolder) throws -> FileKind {
        let content = try folder.list()
        let system = try content.folder("sce_sys")?.list() ?? []
        if system.file("param.json") != nil { return .ps5Folder }
        if let param = system.file("param.sfo") { return try contains(param, "PCS") && !contains(param, "CUSA") ? .vitaFolder : .ps4Folder }
        if try content.folder("PS3_GAME")?.list().file("PARAM.SFO") != nil || (content.file("PARAM.SFO") != nil && content.folder("USRDIR") != nil) { return .ps3Folder }
        if try content.folder("PSP_GAME")?.list().file("PARAM.SFO") != nil { return .pspFolder }
        // The folder with the parts, or the copy of a complete disc.
        if let list = content.file("app.json"), isPartList(list) { return .ps5DiscBackup }
        if try content.folder("app") != nil && content.folder("bd")?.list().file("param.json") != nil { return .ps5DiscBackup }
        return .otherFolder
    }

    private static func identifyFile(_ file: StorageFile) throws -> FileKind {
        let name = file.name.lowercased()
        switch name {
        case "param.json": return .paramJson
        case "manifest.json": return .manifestJson
        case "app.json": if isPartList(file) { return .ps5DiscBackup }
        default: break
        }
        return try use(file.open()) { try identifyContent($0, name) }
    }

    private static func identifyContent(_ data: RandomSource, _ name: String) throws -> FileKind {
        let head = try data.readUpTo(0, 0x800)
        if head.count < 4 { return byEnding(name) }
        switch head.u32be(0) {
        case 0x7F43_4E54: return identifyCnt(head)
        case 0x7F46_4948: return .ps5Package
        case 0x7F50_4B47: return try identifyNpPackage(data, head)
        case 0x0050_5346: return .paramSfo
        case 0x0050_4250: return .pbp
        case 0x0050_5246, 0x4652_5000: return .pspResource
        case 0x5243_4F46: return .resource
        case 0x4349_534F, 0x5A49_534F: return .compressedIso
        case 0x7F45_4C46: return .elf
        case 0x4250_5331: return .bpsPatch
        case 0x5343_4500: return .signedElf
        case 0x5343_4555: return .ps3Update
        case 0x4F15_3D1D: return isUpdate(head, name) ? .ps4Update : .signedElf
        case 0x5414_F5EE: return isUpdate(head, name) ? .ps5Update : .signedElf
        case 0x534C_4232: return head.indexOf("PS5UPDATE".latin1) >= 0 ? .ps5Update : .ps4Update
        case 0x5249_4646: return identifyRiff(head)
        default: break
        }
        if head.hasAt(0, "PATCH") { return .ipsPatch }
        if head.hasAt(0, "Sony PS2 Memory Card Format") { return .memoryCard }
        if head.hasAt(0x400, "kHn ") { return .popsImage }
        if head.count >= 16 && head.hasAt(0, DiscImage.sync) { return .rawImage }
        if try data.size > 0x8006 && data.readUpTo(0x8001, 5).hasAt(0, "CD001") { return identifyIso(data) }
        if head.count > 0x106 && head.hasAt(0x101, "ustar") { return .tar }
        return byEnding(name)
    }

    /// Programs and updates share their header. Byte 8 is 1 for programs and 4 for updates.
    private static func isUpdate(_ head: [UInt8], _ name: String) -> Bool { (head.count > 8 && head[8] == 4) || name.hasSuffix(".pup") || name.hasSuffix(".pup.dec") }

    private static func byEnding(_ name: String) -> FileKind {
        switch name.substringAfterLast(".", "") {
        case "cue": .cue
        case "bin", "img": .payload
        case "iso": .otherIso
        case "jar", "lua": .payload
        case "js": .javaScript
        case "gp4": .pkgProject4
        case "gp5": .pkgProject5
        case "pup": .ps5Update
        case "dec": .ps4Update
        case "pnach": .pnach
        case "raw", "cht": .rawCheats
        case "pak": .pakArchive
        case "star": .starArchive
        case "tar": .tar
        case "vm2", "mc2", "mcd": .memoryCard
        case "zip", "7z", "rar": .archive
        default: .unknown
        }
    }

    /// PS4 packages and the metadata packages of the PS5 share one container. The content type tells them apart: 0x1A to 0x1E on the PS4, 0x20 and more on
    /// the PS5.
    private static func identifyCnt(_ head: [UInt8]) -> FileKind { head.count >= 0x78 && head.u32be(0x74) >= 0x20 ? .ps5Package : .ps4Package }

    /// PS3, PSP and PS Vita packages share one header. The content type in the metadata tells the console.
    private static func identifyNpPackage(_ data: RandomSource, _ head: [UInt8]) throws -> FileKind {
        if head.count < 0x14 { return .unknown }
        if head.u16be(6) == 1 { return .ps3Package }
        var offset = head.u32be(8)
        for _ in 0..<min(head.u32be(12), 64) {
            let entry = try data.readUpTo(offset, 12)
            if entry.count < 12 { break }
            if entry.u32be(0) == 2 { return (0x15...0x1F).contains(entry.u32be(8)) ? .vitaPackage : .pspPackage }
            offset += 8 + entry.u32be(4)
        }
        return .pspPackage
    }

    private static func identifyRiff(_ head: [UInt8]) -> FileKind {
        if head.count < 0x30 { return .unknown }
        let format = head.u16le(0x14)
        if format == 0x0270 { return .atrac3 }
        if format != 0xFFFE || head.count < 0x3C { return .wave }
        switch head.u32le(0x2C) {
        case 0x47E1_42D2: return .atrac9
        case 0xE923_AABF: return .atrac3
        default: return .wave
        }
    }

    /// Looks at the files on the disc to tell PS1, PS2, PS3 and PSP images apart.
    private static func identifyIso(_ data: RandomSource) -> FileKind {
        do {
            let source = CachedSource(source: data)
            let files = try Iso9660Files.read(source)?.list("") ?? []
            func entry(_ name: String, isFolder: Bool = false) -> DiscEntry? { files.first { $0.isFolder == isFolder && $0.name.equalsIgnoreCase(name) } }
            if entry("PS3_DISC.SFB") != nil || entry("PS3_GAME", isFolder: true) != nil { return .ps3Iso }
            if entry("PSP_GAME", isFolder: true) != nil || entry("UMD_DATA.BIN") != nil { return .pspIso }
            guard let system = entry("SYSTEM.CNF") else { return .otherIso }
            return try system.readFrom(source, min(system.size, maxTableSize)).text(encoding: .isoLatin1).containsIgnoreCase("BOOT2") ? .ps2Iso : .ps1Iso
        } catch {
            // The start of the file has the mark of a disc image, so it is one, only damaged.
            return .otherIso
        }
    }

    private static func contains(_ file: StorageFile, _ text: String) throws -> Bool { try file.size < maxTableSize && file.readAll().indexOf(text.latin1) >= 0 }

    /// True for the file "app.json" of a PS5 disc. It lists the parts of the game package.
    private static func isPartList(_ file: StorageFile) -> Bool {
        guard file.size <= maxTableSize, let data = try? file.readAll(maxSize: maxTableSize) else { return false }
        return JsonText.objectOf(data.text())?.list("pieces").contains { $0.object != nil } == true
    }
}

private extension Array where Element == StorageEntry {
    func file(_ name: String) -> StorageFile? { first(name) { $0 as? StorageFile } }

    func folder(_ name: String) -> StorageFolder? { first(name) { $0 as? StorageFolder } }

    /// The console tells upper and lower case apart, its drives do not. So the exact name comes first.
    private func first<T>(_ name: String, _ type: (StorageEntry) -> T?) -> T? {
        for entry in self where entry.name == name { if let found = type(entry) { return found } }
        for entry in self where entry.name.equalsIgnoreCase(name) { if let found = type(entry) { return found } }
        return nil
    }
}
