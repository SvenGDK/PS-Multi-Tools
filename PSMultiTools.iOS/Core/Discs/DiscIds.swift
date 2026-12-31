import Foundation

/// Title IDs of PS1 and PS2 discs.
enum DiscIds {
    private static let textSearchSize = 7 << 20

    /// Longest boot line that is found when it stands on the border of two blocks.
    private static let overlap = 256

    private static let anyId = Pattern("(?<![A-Z])([A-Z]{4})[_\\- ]?([0-9]{3})\\.?([0-9]{2})(?![0-9])")
    private static let wholeId = Pattern("[A-Z]{4}[_\\-]?[0-9]{3}\\.?[0-9]{2}(;1)?", ignoreCase: true)

    /// The value behind BOOT or BOOT2 in SYSTEM.CNF.
    private struct BootLine {
        let value: String
        let isPs2: Bool
    }

    /// Title ID of a PS1 or PS2 disc as "SLES-01234", nil when there is none.
    static func read(_ disc: DiscImage) throws -> String? {
        let boot = try bootFile(disc)
        if let boot, let id = normalize(boot.substringAfterLast("/")) { return id }
        // Early games start PSX.EXE. Some of them have a file or a disc label with the id, others only the names of their memory card files.
        if try !disc.fileExists("SYSTEM.CNF") && !disc.fileExists("PSX.EXE") { return nil }
        let names = try [disc.volumeLabel] + disc.files().filter { !$0.isFolder }.map(\.name)
        if let name = names.first(where: wholeId.matches) { return normalize(name) }
        let program = try boot.flatMap { try disc.fileExists($0) ? $0 : nil } ?? "PSX.EXE"
        return try disc.readFile(program, maxSize: 4 << 20).flatMap(idOfSaveFile)
    }

    /// The program that SYSTEM.CNF starts, as path on the disc, for example "SLES_012.34". Nil when there is no SYSTEM.CNF.
    static func bootFile(_ disc: DiscImage) throws -> String? { try bootEntry(disc)?.value }

    /// True when SYSTEM.CNF names a PS2 program (BOOT2).
    static func isPs2(_ disc: DiscImage) throws -> Bool { try bootEntry(disc)?.isPs2 == true }

    /// Title ID of an image file. Looks into the file system first. When it cannot be read, the start of the file is searched for the boot line.
    /// - Parameters:
    ///   - near: The files next to it. Only a CUE sheet needs them.
    ///   - wholeFile: Searches the complete file instead of the first 7 MB. That takes a while.
    ///   - operation: Stops the search when it is cancelled.
    static func find(_ file: StorageFile, near: Neighbours = .none, wholeFile: Bool = false, operation: Operation? = nil) throws -> String? {
        if let disc = DiscImage.tryOpen(file, near: near) {
            defer { disc.close() }
            // The program of the game can be cut off. The boot line may still be there.
            if let id = try? read(disc) { return id }
        }
        if CueSheet.isSheet(file.name) { return nil }
        do {
            return try use(file.open()) { try searchText($0, wholeFile ? $0.size : textSearchSize, operation: operation) }
        } catch is IOException {
            return nil
        }
    }

    /// Searches for a line such as "BOOT = cdrom:\SLUS_005.94;1" and returns its id.
    static func searchText(_ data: RandomSource, _ length: Int, operation: Operation? = nil) throws -> String? {
        var buffer = bytes(1 << 20 + overlap)
        var kept = 0
        var done = 0
        while done < length {
            try operation?.throwIfCancelled()
            let read = try data.read(done, &buffer, offset: kept, count: min(buffer.count - kept, length - done))
            if read <= 0 { break }
            done += read
            let filled = kept + read
            for line in bootLines(buffer, filled) { if let id = normalize(cleanBootPath(line.value).substringAfterLast("/")) { return id } }
            kept = min(overlap, filled)
            buffer.withUnsafeMutableBytes { _ = memmove($0.baseAddress!, $0.baseAddress! + (filled - kept), kept) }
        }
        return nil
    }

    /// Finds an id in a text: "cdrom0:\SLUS_200.62;1" and "SLUS20062" become "SLUS-20062". Nil when there is none.
    static func normalize(_ text: String) -> String? { anyId.find(text.uppercased()).map { $0[1] + "-" + $0[2] + $0[3] } }

    /// "SLUS-20062" as the name of the boot file: "SLUS_200.62". Other texts stay as they are.
    static func toBootName(_ id: String) -> String { anyId.matchEntire(id).map { $0[1] + "_" + $0[2] + "." + $0[3] } ?? id }

    /// Region of an id: Europe, US, Japan, Korea, Asia, China, or "" when it is not known. The text is translated where it is shown.
    static func regionOf(_ id: String) -> String {
        switch id.prefix(4).uppercased() {
        case "SLES", "SCES", "SLED", "SCED", "PEPX": return mark("Europe")
        case "SLUS", "SCUS", "PUPX": return "US"
        case "SLPS", "SLPM", "SCPS", "SCPM", "SIPS", "ESPM", "PAPX", "PCPX": return mark("Japan")
        case "SLKA", "SCKA": return mark("Korea")
        case "SLAJ", "SCAJ": return mark("Asia")
        case "SCCS": return mark("China")
        default: return ""
        }
    }

    private static func bootEntry(_ disc: DiscImage) throws -> BootLine? {
        guard let text = try disc.readFile("SYSTEM.CNF", maxSize: 64 << 10) else { return nil }
        let lines = bootLines(text, text.count)
        // BOOT2 starts the PS2 program. A disc with both lines is a PS2 disc.
        guard let line = lines.first(where: \.isPs2) ?? lines.first else { return nil }
        return cleanBootPath(line.value).nilIfEmpty.map { BootLine(value: $0, isPs2: line.isPs2) }
    }

    /// Finds all places of the form "BOOT2 = value". Images are searched completely, so this works on bytes.
    private static func bootLines(_ data: [UInt8], _ count: Int) -> [BootLine] {
        var lines: [BootLine] = []
        data.withUnsafeBufferPointer { data in
            func skipSpaces(_ from: Int) -> Int {
                var at = from
                while at < count && (data[at] == 32 || data[at] == 9) { at += 1 }
                return at
            }
            var i = 0
            while i + 5 < count {
                let start = i
                i += 1
                // "boot" in upper or lower case letters.
                if data[start] | 0x20 != 0x62 || data[start + 1] | 0x20 != 0x6F || data[start + 2] | 0x20 != 0x6F || data[start + 3] | 0x20 != 0x74 { continue }
                if start > 0 && isWordLetter(data[start - 1]) { continue }
                let isPs2 = data[start + 4] == 0x32
                var at = skipSpaces(isPs2 ? start + 5 : start + 4)
                if at >= count || data[at] != 0x3D { continue }
                at = skipSpaces(at + 1)
                let value = at
                while at < count && data[at] > 0x20 && data[at] < 0x7F { at += 1 }
                if at == value { continue }
                lines.append(BootLine(value: String(decoding: data[value..<at], as: UTF8.self), isPs2: isPs2))
                i = at
            }
        }
        return lines
    }

    /// Letters, digits and "_" with one byte.
    private static func isWordLetter(_ code: UInt8) -> Bool {
        switch code {
        case 0x30...0x39, 0x41...0x5A, 0x5F, 0x61...0x7A, 0xAA, 0xB5, 0xBA, 0xC0...0xD6, 0xD8...0xF6, 0xF8...0xFF: return true
        default: return false
        }
    }

    private static func cleanBootPath(_ value: String) -> String {
        let path = value.trim { $0 == "\"" || $0 == "\0" }.substringAfter(":").substringBefore(";")
        return path.split { $0 == "/" || $0 == "\\" }.joined(separator: "/")
    }

    /// The id in the name of a file for the memory card: the region letters "BI", "BA" or "BE", then the id, for example "BESLES-01234".
    private static func idOfSaveFile(_ code: [UInt8]) -> String? {
        let letters = ["B", "IAE", "S", "LCI", "PUEK", "SMDA"].map { Array($0.utf8) }
        return code.withUnsafeBufferPointer { code in
            var start = 0
            while start + 11 <= code.count {
                defer { start += 1 }
                if code[start] != 0x42 || code[start + 2] != 0x53 || !letters.indices.allSatisfy({ letters[$0].contains(code[start + $0]) }) { continue }
                let digits = code[start + 6] == 0x2D ? start + 7 : start + 6
                if digits + 5 <= code.count && code[digits..<digits + 5].allSatisfy({ (0x30...0x39).contains($0) }) {
                    return normalize(String(decoding: code[start + 2..<digits + 5], as: UTF8.self))
                }
            }
            return nil
        }
    }
}
