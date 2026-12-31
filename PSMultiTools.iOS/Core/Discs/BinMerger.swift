import Foundation

/// A new CUE sheet with its BIN files.
struct BinCue {
    let cue: StorageFile
    let bins: [StorageFile]
}

/// Joins the BIN files of a dump into one file, or splits it into one file per track.
enum BinMerger {
    /// Writes one BIN file with a new CUE sheet. The result is the same as that of binmerge.
    /// - Parameters:
    ///   - sheet: Sheet with one or several BIN files.
    ///   - cueName: Name of the new sheet. The BIN file gets the same name.
    static func merge(_ sheet: CueSheet, _ folder: StorageFolder, _ cueName: String, _ operation: Operation) throws -> BinCue {
        try check(sheet)
        let binName = binNameOf(cueName)
        try requireOtherFiles(folder, [binName, cueName], sheet.allFiles)

        let sectorSize = sheet.tracks[0].sectorSize
        var starts: [String: Int] = [:]
        var total = 0
        for (i, file) in sheet.files.enumerated() {
            starts[file.identity] = total / sectorSize
            let length = file.size
            if length % sectorSize != 0 && i < sheet.files.count - 1 {
                throw UserException(t("The size of {0} is not a multiple of {1} bytes. The file is incomplete.", file.name, sectorSize))
            }
            total += length
        }
        var text = "FILE \"\(binName)\" BINARY\r\n"
        for track in sheet.tracks { text += lines(track) { starts[$0.file.identity]! + $0.sector } }

        try folder.requireSpace(total)
        var done = 0
        let bin = try folder.write(binName) { output in
            for file in sheet.files {
                try use(file.open()) { input in
                    try input.copyTo(output, operation, doneBefore: done, total: total, status: t("Adding {0}", file.name))
                    done += input.size
                }
            }
        }
        return BinCue(cue: try folder.write(cueName, text.utf8Bytes), bins: [bin])
    }

    /// Writes one BIN file per track with a new CUE sheet, named as in the Redump database.
    /// - Parameters:
    ///   - cueName: Name of the new sheet. The BIN files start with the same name.
    ///   - subfolder: Name of a folder that is created for the files in the other one. Nil writes them into the other one itself.
    static func split(_ sheet: CueSheet, _ folder: StorageFolder, _ cueName: String, _ operation: Operation, subfolder: String? = nil) throws -> BinCue {
        try check(sheet)
        if sheet.files.count > 1 { throw UserException(t("{0} already has one file per track.", sheet.name)) }
        let stem = FileNames.stem(cueName)
        let names = sheet.tracks.map { trackFileName(stem, $0.number, sheet.tracks.count) }
        if let old = try subfolder.map({ try folder.find($0) as? StorageFolder }) ?? folder { try requireOtherFiles(old, names + [cueName], sheet.allFiles) }

        return try use(sheet.files[0].open()) { input in
            try folder.requireSpace(input.size)
            let target = try subfolder.map { try folder.folder($0) } ?? folder
            var text = ""
            var written: [StorageFile] = []
            for (i, track) in sheet.tracks.enumerated() {
                let first = track.indexes[0].sector
                let start = track.offset - (track.start.sector - first) * track.sectorSize
                // The last track takes everything up to the end of the file.
                let length = i + 1 < sheet.tracks.count ? (track.start.sector - first + track.sectorCount) * track.sectorSize : input.size - start
                text += "FILE \"\(names[i])\" BINARY\r\n" + lines(track) { $0.sector - first }
                written.append(try target.write(names[i]) {
                    try input.copyTo($0, operation, position: start, count: length, doneBefore: start, total: input.size, status: t("Writing {0}", names[i]))
                })
            }
            return BinCue(cue: try target.write(cueName, text.utf8Bytes), bins: written)
        }
    }

    /// "Name.bin" for one track, "Name (Track 1).bin" up to nine tracks, "Name (Track 01).bin" above.
    static func trackFileName(_ name: String, _ track: Int, _ count: Int) -> String {
        count == 1 ? name + ".bin" : name + " (Track " + String(track).padStart(count > 9 ? 2 : 1, "0") + ").bin"
    }

    /// The BIN file that belongs to a new sheet.
    static func binNameOf(_ cueName: String) -> String { FileNames.stem(cueName) + ".bin" }

    /// Stops before a new file takes the place of one that is still read.
    static func requireOtherFiles(_ folder: StorageFolder, _ names: [String], _ sources: [StorageFile]) throws {
        for name in names where try folder.wouldReplace(name, sources) {
            throw UserException(t("The new files would have the same names as the source files. Choose another name or folder."))
        }
    }

    /// The lines of a track. Gaps that are not in the files move all following tracks, so they must not get lost.
    private static func lines(_ track: CueTrack, _ position: (CueIndex) -> Int) -> String {
        var text = "  TRACK \(two(track.number)) \(track.modeText)\r\n"
        if track.pregap > 0 { text += "    PREGAP \(Msf.format(track.pregap))\r\n" }
        for index in track.indexes { text += "    INDEX \(two(index.number)) \(Msf.format(position(index)))\r\n" }
        if track.postgap > 0 { text += "    POSTGAP \(Msf.format(track.postgap))\r\n" }
        return text
    }

    private static func check(_ sheet: CueSheet) throws {
        if sheet.tracks.contains(where: { $0.fileType != .binary }) {
            throw UserException(t("{0} contains tracks that are not BIN files. Only BIN files can be merged or split.", sheet.name))
        }
        if sheet.tracks.contains(where: { $0.sectorSize != sheet.tracks[0].sectorSize }) {
            throw UserException(t("{0} mixes tracks with different sector sizes. They cannot be stored in one BIN file.", sheet.name))
        }
    }
}
