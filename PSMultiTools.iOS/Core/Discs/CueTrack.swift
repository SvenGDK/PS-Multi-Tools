import Foundation

/// What the sectors of a track contain.
enum TrackMode: Hashable {
    /// Sound, 2352 bytes per sector (2448 with graphics).
    case audio

    /// MODE1/2352: complete sectors, data at byte 16.
    case mode1Raw

    /// MODE1/2048: only the data.
    case mode1

    /// MODE2/2352 and CDI/2352: complete sectors, data at byte 24.
    case mode2Raw

    /// MODE2/2048: only the data.
    case mode2Form1

    /// MODE2/2336 and CDI/2336: sectors without the first 16 bytes, data at byte 8.
    case mode2
}

/// How a file of a CUE sheet is stored. The value is the word in the sheet.
enum CueFileType: String {
    case binary = "BINARY"
    /// Sound with swapped bytes.
    case motorola = "MOTOROLA"
    case wave = "WAVE"
    case aiff = "AIFF"
    case mp3 = "MP3"
}

/// An index of a track.
struct CueIndex {
    let number: Int
    let file: StorageFile
    /// Counts from the start of the file.
    let sector: Int
    /// Counts from the start of the disc.
    let discSector: Int
}

/// A track of a CUE sheet.
struct CueTrack {
    let number: Int
    let mode: TrackMode
    /// The type as written in the sheet, for example MODE2/2352.
    let modeText: String
    /// Bytes per sector in the file.
    let sectorSize: Int
    /// The file with INDEX 01.
    let file: StorageFile
    let fileType: CueFileType
    /// Silent sectors before the track that are not in the file (PREGAP).
    let pregap: Int
    /// Silent sectors after the track that are not in the file (POSTGAP).
    let postgap: Int
    let indexes: [CueIndex]
    /// INDEX 01, the place where the track starts.
    let start: CueIndex
    /// Number of sectors from INDEX 01 to the next track.
    let sectorCount: Int
    /// Position of INDEX 01 in the file, in bytes.
    let offset: Int
    /// Other lines of the track: FLAGS, ISRC, TITLE, PERFORMER, SONGWRITER.
    let texts: [String: String]

    /// INDEX 00, the start of the gap before the track, or nil.
    var gap: CueIndex? { indexes.first { $0.number == 0 } }

    /// INDEX 01 on the disc. The first track starts at 0.
    var startSector: Int { start.discSector }

    var isAudio: Bool { mode == .audio }

    /// Position of the 2048 data bytes inside of a sector.
    var dataOffset: Int {
        switch mode {
        case .mode1Raw: return 16
        case .mode2Raw: return 24
        case .mode2: return 8
        default: return 0
        }
    }

    var title: String? { texts["TITLE"] }

    var performer: String? { texts["PERFORMER"] }
}
