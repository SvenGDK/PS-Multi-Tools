import Foundation

/// What to write for the data tracks of a disc.
enum DataTrackOutput: CaseIterable {
    /// The 2048 data bytes of each sector. The result is an ISO that can be opened and mounted.
    case iso

    /// The first 2336 bytes of each sector, as "bchunk -p" does it. Only for programs that ask for this form.
    case raw2336

    case none

    var label: String {
        switch self {
        case .iso: return t("ISO, 2048 bytes per sector")
        case .raw2336: return t("Raw, 2336 bytes per sector")
        case .none: return t("Leave out")
        }
    }

    var help: String {
        switch self {
        case .iso: return t("The result can be opened and mounted.")
        case .raw2336: return t("As \"bchunk -p\" writes it. No program can mount this file. Only for tools that ask for it.")
        case .none: return t("Only the sound is written.")
        }
    }
}

/// What to write for the sound tracks of a disc.
enum AudioTrackOutput: CaseIterable {
    case wave

    /// The samples without header (44.1 kHz, 16 bit, stereo).
    case cdr

    case none

    var label: String {
        switch self {
        case .wave: return "WAV"
        case .cdr: return t("CDR, without header")
        case .none: return t("Leave out")
        }
    }
}

/// Writes the tracks of a CUE sheet into separate files: "Name01.iso", "Name02.wav" and so on.
enum TrackExporter {
    private static let batchSectors = 256
    private static let audioSectorSize = 2352

    /// Names of the files that ``export`` writes with the same values.
    static func targets(_ sheet: CueSheet, _ name: String, _ data: DataTrackOutput, _ audio: AudioTrackOutput) -> [String] {
        sheet.tracks.filter { isWanted($0, data, audio) }.map { nameOf($0, name, audio) }
    }

    /// Writes the tracks. Existing files are replaced.
    static func export(
        _ sheet: CueSheet, _ folder: StorageFolder, _ name: String, _ data: DataTrackOutput, _ audio: AudioTrackOutput, _ operation: Operation
    ) throws -> [StorageFile] {
        let tracks = sheet.tracks.filter { isWanted($0, data, audio) }
        if tracks.isEmpty { throw UserException(t("There is no track to write with these options.")) }
        for track in tracks {
            if track.fileType == .aiff || track.fileType == .mp3 {
                throw UserException(t("Track {0} is stored as {1}. Only BIN and WAV files can be converted.", track.number, track.fileType.rawValue))
            }
            if !track.isAudio && data == .raw2336 && track.sectorSize != 2352 {
                throw UserException(t("Track {0} has no complete sectors ({1}). It can only be written as ISO.", track.number, track.modeText))
            }
        }
        try BinMerger.requireOtherFiles(folder, tracks.map { nameOf($0, name, audio) }, sheet.allFiles)

        let total = max(1, tracks.reduce(0) { $0 + $1.sectorCount * sizeOfSector($1, data) })
        var done = 0
        var files: [StorageFile] = []
        for track in tracks {
            let fileName = nameOf(track, name, audio)
            let take = sizeOfSector(track, data)
            let length = track.sectorCount * take
            try operation.report(done, total, text: t("Writing {0}", fileName))
            try folder.requireSpace(length)
            files.append(try folder.write(fileName) { output in
                if track.isAudio && audio == .wave { try output.write(waveHeader(length)) }
                try copySectors(track, take, track.isAudio || data == .raw2336, output) { try operation.report(done + $0 * take, total) }
            })
            done += length
            operation.log(t("Track {0}: {1}, {2}, {3}", two(track.number), track.modeText, Msf.format(track.sectorCount), fileName))
        }
        return files
    }

    private static func isWanted(_ track: CueTrack, _ data: DataTrackOutput, _ audio: AudioTrackOutput) -> Bool { track.isAudio ? audio != .none : data != .none }

    private static func sizeOfSector(_ track: CueTrack, _ data: DataTrackOutput) -> Int {
        track.isAudio ? audioSectorSize : data == .raw2336 ? 2336 : DiscImage.sectorSize
    }

    private static func nameOf(_ track: CueTrack, _ name: String, _ audio: AudioTrackOutput) -> String {
        name + two(track.number) + (!track.isAudio ? ".iso" : audio == .wave ? ".wav" : ".cdr")
    }

    /// Takes a part of each sector: its start, or the part with the data.
    private static func copySectors(_ track: CueTrack, _ take: Int, _ isStart: Bool, _ output: TargetOutput, _ report: (Int) throws -> Void) throws {
        let input = try track.file.open()
        defer { input.close() }
        let skip = isStart ? 0 : try DiscImage.dataOffset(input, track)
        var source = bytes(batchSectors * track.sectorSize)
        var target = bytes(batchSectors * take)
        var done = 0
        while done < track.sectorCount {
            let count = min(batchSectors, track.sectorCount - done)
            try input.readFully(track.offset + done * track.sectorSize, &source, offset: 0, count: count * track.sectorSize)
            source.withUnsafeBytes { source in
                target.withUnsafeMutableBytes { target in
                    for i in 0..<count { memcpy(target.baseAddress! + i * take, source.baseAddress! + (i * track.sectorSize + skip), take) }
                }
            }
            if track.fileType == .motorola { swapBytes(&target, count * take) }
            try output.write(target, 0, count * take)
            done += count
            try report(done)
        }
    }

    private static func swapBytes(_ data: inout [UInt8], _ count: Int) {
        data.withUnsafeMutableBytes { data in
            for i in stride(from: 0, to: count - 1, by: 2) {
                data.storeBytes(of: data.loadUnaligned(fromByteOffset: i, as: UInt16.self).byteSwapped, toByteOffset: i, as: UInt16.self)
            }
        }
    }

    /// Header of a WAV file with the sound format of a CD.
    private static func waveHeader(_ length: Int) -> [UInt8] {
        var header = bytes(44)
        header.put(0, "RIFF".latin1)
        header.putI32le(4, length + 36)
        header.put(8, "WAVEfmt ".latin1)
        header.putI32le(16, 16)
        header.putU16le(20, 1)
        header.putU16le(22, 2)
        header.putI32le(24, 44100)
        header.putI32le(28, 44100 * 4)
        header.putU16le(32, 4)
        header.putU16le(34, 16)
        header.put(36, "data".latin1)
        header.putI32le(40, length)
        return header
    }
}
