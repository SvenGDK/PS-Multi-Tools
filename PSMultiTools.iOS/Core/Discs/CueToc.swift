import Foundation

/// A track in a TOC: start of the gap (INDEX 00) and of the track (INDEX 01), counted from the start of the first track.
struct TocTrack: Hashable {
    let gap: Int
    let start: Int
}

/// Creates the TOC file that the PS1 emulator of the PS4 needs next to a BIN file. The result is the same as that of cue2toc.
enum CueToc {
    private static let entrySize = 10

    /// TOC of a sheet with one BIN file. Join the tracks first when there are several files.
    static func create(_ sheet: CueSheet) throws -> [UInt8] {
        if sheet.files.count > 1 { throw UserException(t("{0} has one BIN file per track. Merge the tracks first.", sheet.name)) }
        if !sheet.tracks.contains(where: { $0.mode == .mode2Raw }) { throw UserException(t("{0} has no MODE2/2352 track. PS1 discs always have one.", sheet.name)) }
        let file = sheet.files[0]
        let length = file.size
        if length % 2352 != 0 { throw UserException(t("The size of {0} is not a multiple of 2352 bytes. It is not a raw CD image or it is incomplete.", file.name)) }

        // Without INDEX 00 the gap has no length.
        return create(sheet.tracks.map { TocTrack(gap: ($0.pregap > 0 ? $0.start : $0.gap ?? $0.start).sector, start: $0.start.sector) }, length / 2352)
    }

    /// TOC of a disc whose content is put together from several files. `sectors` is the size of the disc.
    static func create(_ tracks: [TocTrack], _ sectors: Int) -> [UInt8] {
        var toc = bytes(entrySize * (3 + tracks.count))
        // First track (always 1) and disc type (CD-XA), number of the last track, end of the disc.
        toc[0] = 0x41
        toc[2] = 0xA0
        toc[7] = 0x01
        toc[8] = 0x20
        toc[10] = 0x01
        toc[12] = 0xA1
        toc[17] = Msf.toBcd(tracks.count)
        toc[20] = 0x01
        toc[22] = 0xA2
        writePosition(&toc, 27, sectors)
        for (i, track) in tracks.enumerated() {
            let entry = entrySize * (3 + i)
            toc[entry] = i == 0 ? 0x41 : 0x01
            toc[entry + 2] = Msf.toBcd(i + 1)
            if i == 0 {
                Msf.writeBcd(&toc, entry + 7, Msf.leadIn)
            } else {
                writePosition(&toc, entry + 3, track.gap)
                writePosition(&toc, entry + 7, track.start)
            }
        }
        return toc
    }

    /// Writes a position on the disc. A full second is written as frame 75 of the second before, as the PSIO tools do it.
    private static func writePosition(_ target: inout [UInt8], _ offset: Int, _ sector: Int) {
        let position = sector + Msf.leadIn
        let isFullSecond = position % Msf.perSecond == 0
        Msf.writeBcd(&target, offset, isFullSecond ? position - 1 : position)
        if isFullSecond { target[offset + 2] = 0x75 }
    }
}
