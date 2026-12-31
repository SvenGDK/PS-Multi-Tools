import Foundation

/// Title and title ID as a file name tells them. The ID is "" when the name has none.
struct NameParts: Hashable {
    let title: String
    let id: String
}

/// Reads title and title ID out of the file names that backup managers use: "BLES01234-[Game]", "Game [BLES01234].iso", "SLES_012.34.Game.iso".
enum BackupNames {
    private static let letters = "(?:[BUN][CLP][A-Z]{2}|S[CLI][A-Z]{2}|MRTC|KTGS|KOEI|XC[A-Z]{2}|XL[A-Z]{2})"
    private static let id = "(\(letters)[-_]?[0-9]{3}\\.?[0-9]{2})"

    private static let extensions = [".bin.enc", ".iso.0", ".iso", ".bin", ".cue", ".img", ".mdf", ".pkg", ".cso", ".zso", ".dax", ".vcd", ".pbp", ".vpk"]

    /// ps3netsrv and IRISMAN put the console in front: "[PS2ISO] Game".
    private static let prefix = Pattern("^\\[(?:PS2ISO|PSPISO|PSXISO|PS3ISO)\\][\(blanks)]*", ignoreCase: true)
    private static let idInFront = Pattern("^\(id)(?:[-_. ]+\\[?(.+?)\\]?)?$", ignoreCase: true)
    private static let idInBrackets = Pattern("[\(blanks)]*[\\[(]\(id)[\\])]", ignoreCase: true)

    private static let track = Pattern("\\(Track[\(blanks)]*([0-9]+)\\)[\(blanks)]*$", ignoreCase: true)
    private static let discNumber = Pattern("\\(Dis[ck][\(blanks)]*([0-9]+)", ignoreCase: true)
    private static let brackets = Pattern("[\(blanks)]*[\\(\\[][^\\)\\]]*[\\)\\]]")
    private static let popsName = Pattern("IMAGE[0-9]", ignoreCase: true)

    /// The name without the known endings.
    static func withoutExtension(_ name: String) -> String {
        let small = name.lowercased()
        return extensions.first { small.hasSuffix($0) }.map { String(name.dropLast($0.count)) } ?? name
    }

    /// Splits a file or folder name.
    static func parse(_ fileName: String) -> NameParts {
        let plain = withoutExtension(fileName)
        var name = prefix.replace(plain, with: "")
        var id = ""
        if let front = idInFront.find(name) {
            id = front[1]
            name = front[2]
        } else if let place = idInBrackets.find(name) {
            id = place[1]
            name = (name as NSString).replacingCharacters(in: place.range, with: "")
        }
        return NameParts(title: name.trimStart(" .-_").trimEnd(" .-_").nilIfEmpty ?? plain, id: normalize(id))
    }

    /// PS1 and PS2 use "SLES-01234", all others "BLES01234".
    static func normalize(_ id: String) -> String { discId(id) ?? id.filter { !"-_.".contains($0) }.uppercased() }

    /// The ID of a PS1 or PS2 disc in a file name, nil when there is none. Only letters count that these consoles use.
    static func discId(_ fileName: String) -> String? { TitleIds.normalize(fileName).flatMap { TitleIds.regionOf($0).isEmpty ? nil : $0 } }

    /// The title of a PS1 or PS2 disc: the file name without region, languages, version and track.
    /// - Parameter folderName: POPS wants every image to be called IMAGE0.VCD. Then the folder has the name of the game.
    static func discTitle(_ fileName: String, folderName: String? = nil) -> String {
        let name = FileNames.stem(fileName)
        if let folderName = folderName?.nilIfEmpty, popsName.matches(name) { return folderName }
        let clean = brackets.replace(name, with: "").replacingOccurrences(of: "_", with: " ").trimStart(" -.").trimEnd(" -.")
        if clean.isEmpty { return name }
        guard let disc = discNumber.find(name) else { return clean }
        return clean + " (Disc " + (disc[1].trimStart("0").nilIfEmpty ?? "0") + ")"
    }

    /// "Game (Track 2).bin" belongs to "Game (Track 1).bin". A name such as "Track & Field.bin" is a game.
    static func isLaterTrack(_ fileName: String) -> Bool {
        guard let number = track.find(FileNames.stem(fileName))?[1].trimStart("0") else { return false }
        return !number.isEmpty && number != "1"
    }
}
