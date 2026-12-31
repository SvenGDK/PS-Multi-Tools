import Foundation

/// Files that a sheet or a split image needs were not found. The user can choose them, or the folder with them.
final class MissingFilesException: UserException, @unchecked Sendable {
    let names: [String]

    init(names: [String], message: String) {
        self.names = names
        super.init(message)
    }
}

/// CUE sheet with one or several files.
struct CueSheet {
    private static let maxSize = 1 << 20

    /// The sheet, or the image itself when it has no sheet.
    let file: StorageFile
    let tracks: [CueTrack]
    /// The files in the order of the sheet, without duplicates.
    let files: [StorageFile]
    /// Lines that belong to the whole disc: CATALOG, TITLE, PERFORMER, SONGWRITER.
    let texts: [String: String]

    fileprivate init(_ file: StorageFile, _ tracks: [CueTrack], _ files: [StorageFile], _ texts: [String: String]) {
        self.file = file
        self.tracks = tracks
        self.files = files
        self.texts = texts
    }

    var name: String { file.name }

    /// Sectors of the disc, with the gaps that are not in the files.
    var sectorCount: Int { tracks.last.map { Self.sectors($0.startSector + $0.sectorCount + $0.postgap) } ?? 0 }

    /// The first track with data, or nil for an audio CD.
    var dataTrack: CueTrack? { tracks.first { !$0.isAudio } }

    /// The sheet and all its files, for copying a backup.
    var allFiles: [StorageFile] { files.contains { $0.identity == file.identity } ? files : [file] + files }

    /// Reads a sheet, finds its files (also when upper and lower case differ) and calculates all positions.
    static func load(_ file: StorageFile, near: Neighbours = .none) throws -> CueSheet {
        if file.size > maxSize { throw UserException(t("{0} is too large for a CUE sheet.", file.name)) }
        let data = try file.readAll()

        // Old sheets are not UTF-8. The right code page is the one that leads to existing files.
        var missing: [String] = []
        for text in texts(data) {
            let sheet = try Lines(text(), file, near)
            if sheet.missing.isEmpty { return try sheet.build() }
            if missing.isEmpty { missing = sheet.missing }
        }
        let message: String
        if near.isUnknown {
            message = unseenText(file.name)
        } else if missing.count == 1 {
            message = t("Could not read {0}: the file \"{1}\" is missing. It has to be in the folder of the CUE sheet.", file.name, missing[0])
        } else {
            message = t(
                missing.count, "Could not read {0}: {1} file is missing, for example \"{2}\". It has to be in the folder of the CUE sheet.",
                "Could not read {0}: {1} files are missing, for example \"{2}\". They have to be in the folder of the CUE sheet.", file.name, missing.count, missing[0]
            )
        }
        throw MissingFilesException(names: missing, message: message)
    }

    /// Opens a sheet, or an image without sheet. The sheet that belongs to a BIN file is used when it exists, otherwise the image counts as one track.
    static func open(_ file: StorageFile, near: Neighbours = .none) throws -> CueSheet {
        if isSheet(file.name) { return try load(file, near: near) }
        return try findFor(file, near).map { try load($0, near: near) } ?? fromImage(file)
    }

    /// A sheet for an image without CUE file: one data track with the whole file.
    static func fromImage(_ file: StorageFile) throws -> CueSheet {
        try use(file.open()) { image in
            func hasVolume(_ sectorSize: Int, _ offset: Int) throws -> Bool { try image.readUpTo(16 * sectorSize + offset + 1, 5).hasAt(0, "CD001") }
            let head = try image.readUpTo(0, 16)
            let mode: TrackMode
            let text: String
            let size: Int
            if head.count == 16 && head.hasAt(0, DiscImage.sync) {
                mode = head[15] == 1 ? .mode1Raw : .mode2Raw
                text = head[15] == 1 ? "MODE1/2352" : "MODE2/2352"
                size = rawSize
            } else if try hasVolume(2048, 0) {
                (mode, text, size) = (.mode1, "MODE1/2048", 2048)
            } else if try hasVolume(2336, 8) {
                (mode, text, size) = (.mode2, "MODE2/2336", 2336)
            } else {
                throw UserException(t("{0} is not a CD image and has no CUE sheet.", file.name))
            }
            let index = CueIndex(number: 1, file: file, sector: 0, discSector: 0)
            let track = CueTrack(
                number: 1, mode: mode, modeText: text, sectorSize: size, file: file, fileType: .binary, pregap: 0, postgap: 0, indexes: [index], start: index,
                sectorCount: sectors(image.size / size), offset: 0, texts: [:]
            )
            return CueSheet(file, [track], [file], [:])
        }
    }

    /// The CUE sheet that belongs to a BIN file: same name, or the first sheet next to it that names the file. Nil when there is none.
    static func findFor(_ file: StorageFile, _ near: Neighbours) throws -> StorageFile? {
        let sheets = try near.files().filter { isSheet($0.name) }
        let stem = FileNames.stem(file.name)
        if let same = sheets.first(where: { FileNames.stem($0.name).equalsIgnoreCase(stem) }) { return same }
        return try sheets.first { sheet in
            do {
                return try load(sheet, near: near).files.contains { $0.name.equalsIgnoreCase(file.name) && $0.size == file.size }
            } catch let error where error is UserException || error is IOException {
                return false // A broken sheet of another game.
            }
        }
    }

    static func isSheet(_ name: String) -> Bool { FileNames.ending(name) == ".cue" }

    /// Sheets are text files without a mark for their encoding. The most probable text comes first. The others are only made when they are needed.
    private static func texts(_ data: [UInt8]) -> [() -> String] {
        if data.hasAt(0, [0xFF, 0xFE]) { return [{ LegacyText.utf16(data, 2, data.count - 2, isBigEndian: false) }] }
        if data.hasAt(0, [0xFE, 0xFF]) { return [{ LegacyText.utf16(data, 2, data.count - 2, isBigEndian: true) }] }
        let start = data.hasAt(0, [0xEF, 0xBB, 0xBF]) ? 3 : 0
        var texts: [() -> String] = []
        if let text = decodeUtf8(data, start: start) { texts.append { text } }
        if data.allSatisfy({ $0 < 128 }) { return texts }
        for encoding in [LegacyText.ofSystem(), LegacyText.windows(1252), LegacyText.windows(932)].compactMap({ $0 }).distinct() {
            texts.append { encoding.decode(data, start: start) }
        }
        return texts
    }
}

extension CueSheet {
    fileprivate static let rawSize = 2352

    fileprivate static func isGap(_ sign: Unicode.Scalar) -> Bool { sign == " " || sign == "\t" }

    /// The words of a line.
    fileprivate static func words(_ text: String) -> [String] { text.unicodeScalars.split(whereSeparator: isGap).map { String($0) } }

    /// No disc has more sectors than fit into 31 bits. Larger numbers come from damaged sheets.
    fileprivate static func sectors(_ count: Int) -> Int { min(max(count, 0), Int(Int32.max)) }

    /// Position and length of the sound in a WAV file.
    fileprivate static func waveData(_ file: StorageFile) throws -> DiscPart {
        let source = CachedSource(source: try file.open())
        defer { source.close() }
        var position = 12
        for _ in 0..<1000 where position + 8 <= source.size {
            let head = try source.readAt(position, 8)
            let length = head.u32le(4)
            if head.hasAt(0, "data") { return DiscPart(offset: position + 8, length: min(length, source.size - position - 8)) }
            position += 8 + length + (length & 1)
        }
        throw UserException(t("{0} is not a WAV file.", file.name))
    }

    /// The lines of a sheet before the positions are known.
    fileprivate final class Lines {
        private struct Index {
            let number: Int
            /// Position in the list of files.
            let file: Int
            let sector: Int
        }

        private struct Track {
            let number: Int
            let mode: TrackMode
            let modeText: String
            let sectorSize: Int
            var pregap = 0
            var postgap = 0
            var indexes: [Index] = []
            var texts: [String: String] = [:]
        }

        /// An index of a file: its track and its position in the list of the track.
        private struct Place {
            let track: Int
            let index: Int
            let sector: Int
        }

        private struct Position {
            var offset = 0
            var discSector = 0
        }

        private let file: StorageFile
        private var tracks: [Track] = []
        private var texts: [String: String] = [:]
        private var files: [(file: StorageFile, type: CueFileType)] = []
        /// Names of the files that were not found.
        private(set) var missing: [String] = []

        init(_ text: String, _ file: StorageFile, _ near: Neighbours) throws {
            self.file = file
            var names: [(name: String, type: CueFileType)] = []
            for (i, raw) in text.lines().enumerated() {
                let line = raw.trimSpaces().trim { $0 == "\u{FEFF}" || $0 == "\0" || $0 == "\u{1A}" }
                let signs = line.unicodeScalars
                let end = signs.firstIndex(where: CueSheet.isGap) ?? signs.endIndex
                let command = String(signs[..<end]).uppercased()
                let rest = String(signs[end...]).trimSpaces()
                switch command {
                case "FILE": names.append(Self.splitFile(rest))
                case "TRACK":
                    if names.isEmpty { throw error(i + 1, t("TRACK comes before FILE")) }
                    tracks.append(try track(i + 1, rest))
                case "INDEX", "PREGAP", "POSTGAP":
                    if tracks.isEmpty { throw error(i + 1, t("{0} comes before TRACK", command)) }
                    let parts = CueSheet.words(rest)
                    guard let position = Msf.parse(parts.last ?? "") else { throw error(i + 1, t("\"{0}\" is not a position in the form MM:SS:FF", rest)) }
                    if command == "PREGAP" {
                        tracks[tracks.count - 1].pregap = position
                    } else if command == "POSTGAP" {
                        tracks[tracks.count - 1].postgap = position
                    } else {
                        guard parts.count == 2, let number = Msf.digits(parts[0]) else { throw error(i + 1, t("INDEX needs a number and a position")) }
                        tracks[tracks.count - 1].indexes.append(Index(number: number, file: names.count - 1, sector: position))
                    }
                case "CATALOG", "TITLE", "PERFORMER", "SONGWRITER", "ISRC", "FLAGS", "CDTEXTFILE":
                    let value = rest.trim { $0 == "\"" }
                    if tracks.isEmpty { texts[command] = value } else { tracks[tracks.count - 1].texts[command] = value }
                default: break
                }
            }
            if tracks.isEmpty { throw UserException(t("Could not read {0}: it contains no tracks. It is not a CUE sheet.", file.name)) }
            for track in tracks where !track.indexes.contains(where: { $0.number == 1 }) {
                throw UserException(t("Could not read {0}: track {1} has no INDEX 01.", file.name, track.number))
            }
            for (name, type) in names {
                if let found = try find(name, names.count == 1, near) { files.append((found, type)) } else { missing.append(Self.shown(name)) }
            }
        }

        /// Calculates all positions. All files have to be there.
        func build() throws -> CueSheet {
            var positions = tracks.map { [Position](repeating: Position(), count: $0.indexes.count) }
            var ends = [Int](repeating: 0, count: tracks.count)
            var places = [[Place]](repeating: [], count: files.count)
            for (t, track) in tracks.enumerated() {
                for (i, index) in track.indexes.enumerated() { places[index.file].append(Place(track: t, index: i, sector: index.sector)) }
            }
            var disc = 0
            var gaps = 0
            for (f, (source, type)) in files.enumerated() {
                let sound = type == .wave ? try CueSheet.waveData(source) : DiscPart(offset: 0, length: source.size)
                var offset = 0
                var before = 0
                var size = places[f].first.map { tracks[$0.track].sectorSize } ?? CueSheet.rawSize
                for (i, place) in places[f].enumerated() {
                    let track = tracks[place.track]
                    if place.sector < before { throw UserException(t("Could not read {0}: the positions of track {1} are not in order.", file.name, track.number)) }
                    // Tracks of one file may have different sector sizes, so the bytes are counted track by track.
                    offset += (place.sector - before) * size
                    before = place.sector
                    size = track.sectorSize
                    if offset > sound.length {
                        throw UserException(t("Could not read {0}: track {1} starts after the end of {2}. The file is incomplete.", file.name, track.number, source.name))
                    }
                    if place.index == 0 {
                        // The two seconds before the first track are always there and do not count.
                        if place.track > 0 { gaps += tracks[place.track - 1].postgap + track.pregap }
                        if i > 0 { ends[places[f][i - 1].track] = place.sector }
                    }
                    positions[place.track][place.index] = Position(offset: sound.offset + offset, discSector: CueSheet.sectors(disc + place.sector + gaps))
                }
                let total = before + (sound.length - offset) / size
                if let last = places[f].last { ends[last.track] = total }
                disc += total
            }

            let result = tracks.enumerated().map { t, track in
                let main = track.indexes.firstIndex { $0.number == 1 }!
                let (source, type) = files[track.indexes[main].file]
                let indexes = track.indexes.enumerated().map { i, index in
                    CueIndex(number: index.number, file: files[index.file].file, sector: index.sector, discSector: positions[t][i].discSector)
                }
                return CueTrack(
                    number: track.number, mode: track.mode, modeText: track.modeText, sectorSize: track.sectorSize, file: source, fileType: type,
                    pregap: track.pregap, postgap: track.postgap, indexes: indexes, start: indexes[main],
                    sectorCount: CueSheet.sectors(ends[t] - indexes[main].sector), offset: positions[t][main].offset, texts: track.texts
                )
            }
            return CueSheet(file, result, files.map(\.file).distinctBy { $0.identity }, texts)
        }

        private static func splitFile(_ rest: String) -> (name: String, type: CueFileType) {
            let signs = rest.unicodeScalars
            let name: String
            let type: String
            if let start = signs.firstIndex(of: "\""), let end = signs.lastIndex(of: "\""), end > start {
                name = String(signs[signs.index(after: start)..<end])
                type = String(signs[signs.index(after: end)...])
            } else {
                let end = signs.lastIndex(where: CueSheet.isGap) ?? signs.endIndex
                name = String(signs[..<end])
                type = String(signs[end...])
            }
            return (name.trimSpaces(), CueFileType(rawValue: type.trimSpaces().uppercased()) ?? .binary)
        }

        private func track(_ line: Int, _ rest: String) throws -> Track {
            let parts = CueSheet.words(rest)
            guard parts.count > 1, let number = Msf.digits(parts[0]) else { throw error(line, t("TRACK needs a number and a type")) }
            let (mode, size): (TrackMode, Int)
            switch parts[1].uppercased() {
            case "AUDIO": (mode, size) = (.audio, CueSheet.rawSize)
            case "CDG": (mode, size) = (.audio, 2448)
            case "MODE1/2352": (mode, size) = (.mode1Raw, CueSheet.rawSize)
            case "MODE1/2048": (mode, size) = (.mode1, 2048)
            case "MODE2/2352", "CDI/2352": (mode, size) = (.mode2Raw, CueSheet.rawSize)
            case "MODE2/2048": (mode, size) = (.mode2Form1, 2048)
            case "MODE2/2336", "CDI/2336": (mode, size) = (.mode2, 2336)
            default: throw error(line, t("the track type {0} is not supported", parts[1]))
            }
            return Track(number: number, mode: mode, modeText: parts[1], sectorSize: size)
        }

        /// The path in the sheet counts first, then the same name next to the sheet, then a file that is called like the sheet.
        private func find(_ name: String, _ isOnlyFile: Bool, _ near: Neighbours) throws -> StorageFile? {
            if let found = try near.findAt(name) ?? near.find(Self.last(name)) { return found }
            if !isOnlyFile { return nil }
            for ending in [".bin", ".img", ".iso"] { if let found = try near.find(FileNames.stem(file.name) + ending) { return found } }
            return nil
        }

        private static func last(_ path: String) -> String { String(path.unicodeScalars.split(omittingEmptySubsequences: false) { $0 == "/" || $0 == "\\" }.last!) }

        /// The name of a file for the user. A damaged sheet can have a NUL character in it.
        private static func shown(_ path: String) -> String { String(String.UnicodeScalarView(last(path).unicodeScalars.filter { $0 != "\0" })) }

        private func error(_ line: Int, _ text: String) -> UserException { UserException(t("Could not read {0}, line {1}: {2}.", file.name, line, text)) }
    }
}
