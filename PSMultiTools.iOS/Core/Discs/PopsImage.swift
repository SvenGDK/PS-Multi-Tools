import Foundation

/// Options for ``PopsImage/create``. The names of cue2pops are in brackets.
struct PopsOptions: Hashable {
    /// Moves the start of all tracks after the first: +2 (gap++), 0 or -2 (gap--) seconds.
    var gapSeconds = 0
    /// Changes PAL games to NTSC and moves the picture (vmode).
    var patchVideoMode = false
    /// Unlocks the test menu for saving in the games that are known for it (trainer).
    var enableCheats = false
}

/// Converts PS1 dumps to VCD files for POPS on the PS2 and back.
enum PopsImage {
    fileprivate static let sectorSize = 2352
    private static let headerSize = DiscImage.popsHeaderSize
    private static let blockSize = 1 << 20
    private static let firstEntry = 0x1E
    private static let entrySize = 10

    /// Largest number of tracks in the header: it is written with two decimal digits.
    private static let maxTracks = 99

    /// Writes a VCD file. The result is the same as that of cue2pops 2.0, except for positions that cue2pops calculates wrong.
    /// Sheets with several BIN files are joined on the way.
    static func create(_ sheet: CueSheet, _ folder: StorageFolder, _ name: String, _ options: PopsOptions, _ operation: Operation) throws -> StorageFile {
        let tracks = sheet.tracks
        if tracks[0].mode != .mode2Raw {
            throw UserException(t("The first track of {0} is {1}. PS1 discs start with a MODE2/2352 track.", sheet.name, tracks[0].modeText))
        }
        if tracks.contains(where: { $0.sectorSize != sectorSize || $0.fileType != .binary }) {
            throw UserException(t("{0} contains tracks that are not stored with 2352 bytes per sector in BIN files.", sheet.name))
        }
        if tracks.count > maxTracks { throw UserException(t("{0} has too many tracks.", sheet.name)) }
        try BinMerger.requireOtherFiles(folder, [name], sheet.allFiles)

        // Position of each file in the joined image.
        var starts: [String: Int] = [:]
        var size = 0
        for file in sheet.files {
            starts[file.identity] = size
            size += file.size
        }
        if size % sectorSize != 0 { throw UserException(t("The BIN files of {0} are incomplete. Their size is not a multiple of {1} bytes.", sheet.name, sectorSize)) }
        func position(_ index: CueIndex) -> Int { starts[index.file.identity]! / sectorSize + index.sector }

        // A single PREGAP is the mark of CDRWIN: the two silent seconds before the first sound track are missing in the file.
        let pregaps = tracks.filter { $0.pregap > 0 }.count
        let postgaps = tracks.filter { $0.postgap > 0 }.count
        let insertGap = pregaps == 1 && postgaps == 0
        if insertGap { operation.log(t("The sheet was made by CDRWIN. The missing gap of two seconds is inserted before the first sound track.")) }
        let sectors = size / sectorSize + Msf.leadIn * (pregaps + postgaps)
        let audioStart = tracks.first(where: \.isAudio).map { position($0.gap ?? $0.start) * sectorSize } ?? size

        var header = bytes(headerSize)
        let lastType = typeOf(tracks[tracks.count - 1])
        header[0x00] = 0x41
        header[0x02] = 0xA0
        header[0x07] = 0x01
        header[0x08] = 0x20
        header[0x0A] = lastType
        header[0x0C] = 0xA1
        header[0x11] = Msf.toBcd(tracks[tracks.count - 1].number)
        header[0x14] = lastType
        header[0x16] = 0xA2
        Msf.writeBcd(&header, 0x1B, sectors + Msf.leadIn)
        let shift = Msf.leadIn + (insertGap ? Msf.leadIn : 0) + options.gapSeconds * Msf.perSecond
        for (i, track) in tracks.enumerated() {
            let entry = firstEntry + i * entrySize
            header[entry] = typeOf(track)
            header[entry + 2] = Msf.toBcd(track.number)
            Msf.writeBcd(&header, entry + 3, max(0, position(track.gap ?? track.start) + (i == 0 ? 0 : shift)))
            Msf.writeBcd(&header, entry + 7, max(0, position(track.start) + (i == 0 ? Msf.leadIn : shift)))
        }
        header.put(0x400, "kHn ".latin1)
        header.putI32le(0x408, sectors)
        header.putI32le(0x40C, sectors)

        try folder.requireSpace(headerSize + sectors * sectorSize)
        return try use(sheet.files.openJoined()) { input in
            try folder.write(name) { output in
                try output.write(header)
                try operation.report(0, size, text: t("Writing {0}", name))
                let patcher = Patcher(options, operation)
                var block = bytes(blockSize)
                var isGapMissing = insertGap
                var done = 0
                while done < size {
                    let length = min(blockSize, size - done)
                    try input.readFully(done, &block, offset: 0, count: length)
                    if isGapMissing && done + blockSize >= audioStart {
                        let before = audioStart - done
                        try output.write(block, 0, before)
                        try output.writeZeros(Msf.leadIn * sectorSize)
                        try output.write(block, before, length - before)
                        isGapMissing = false
                    } else {
                        // Only the data track contains code. Sound would be damaged by the patches.
                        if done <= audioStart { patcher.apply(&block, length, done) }
                        try output.write(block, 0, length)
                    }
                    done += length
                    try operation.report(done, size)
                }
                patcher.finish()
            }
        }
    }

    /// Writes the BIN file and the CUE sheet of a VCD file.
    /// - Parameter cueName: Name of the new sheet. The BIN file gets the same name.
    static func extract(_ source: StorageFile, _ folder: StorageFolder, _ cueName: String, _ operation: Operation) throws -> BinCue {
        let input = try source.open()
        defer { input.close() }
        let binName = BinMerger.binNameOf(cueName)
        let header = try input.readUpTo(0, headerSize)
        if !DiscImage.isPops(header) { throw UserException(t("{0} is not a VCD file for POPS.", source.name)) }
        let size = input.size - headerSize
        if size <= 0 || size % sectorSize != 0 { throw UserException(t("{0} is incomplete.", source.name)) }
        let last = Msf.fromBcd(header.u8(0x11))
        if !(1...maxTracks).contains(last) { throw UserException(t("The list of tracks in {0} is damaged.", source.name)) }
        try BinMerger.requireOtherFiles(folder, [binName, cueName], [source])

        var text = "FILE \"\(binName)\" BINARY\r\n"
        for i in 0..<last {
            let entry = firstEntry + i * entrySize
            guard header[entry + 2] == Msf.toBcd(i + 1), var gap = Msf.readBcd(header, entry + 3), var start = Msf.readBcd(header, entry + 7) else {
                throw UserException(t("The list of tracks in {0} is damaged at track {1}.", source.name, i + 1))
            }
            let isAudio = header[entry] == 0x01
            gap = i == 0 ? 0 : gap - Msf.leadIn
            start = i == 0 ? 0 : start - Msf.leadIn
            if start < 0 || gap < 0 || start * sectorSize >= size { throw UserException(t("Track {0} in {1} starts outside of the file.", i + 1, source.name)) }
            // Dumps without INDEX 00 name the same position twice. The silence before the sound is still there.
            if try isAudio && gap == start && start >= Msf.leadIn && isSilent(input, headerSize + (start - Msf.leadIn) * sectorSize) { gap = start - Msf.leadIn }
            text += "  TRACK \(two(i + 1)) \(isAudio ? "AUDIO" : "MODE2/2352")\r\n"
            if gap < start { text += "    INDEX 00 \(Msf.format(gap))\r\n" }
            text += "    INDEX 01 \(Msf.format(start))\r\n"
        }

        try folder.requireSpace(size)
        let bin = try folder.write(binName) { try input.copyTo($0, operation, position: headerSize, count: size, status: t("Writing {0}", binName)) }
        return BinCue(cue: try folder.write(cueName, text.utf8Bytes), bins: [bin])
    }

    private static func typeOf(_ track: CueTrack) -> UInt8 { track.isAudio ? 0x01 : 0x41 }

    private static func isSilent(_ input: RandomSource, _ position: Int) throws -> Bool { try !input.readAt(position, Msf.leadIn * sectorSize).contains { $0 != 0 } }
}

extension PopsImage {
    /// The changes that cue2pops makes in the code of a game. They work on blocks of 1 MB, a place on the border of two blocks is not found.
    /// The code of the PS1 consists of 32-bit numbers with the lowest byte first.
    fileprivate final class Patcher {
        /// A game whose code is changed.
        private struct KnownGame {
            /// The text by which the game is recognized.
            let mark: [UInt8]
            let id: String
            /// The instruction that locks the test menu, nil when there is none.
            let cheat: UInt32?
        }

        private static let games = [
            KnownGame(mark: "SCES-00344      ".latin1, id: "SCES-00344", cheat: 0xAC20_167C),
            KnownGame(mark: "SCUS-94900      ".latin1, id: "SCUS-94900", cheat: 0xAC20_199C),
            KnownGame(mark: "SCPS_10031      ".latin1, id: "SCPS-10031", cheat: 0xAC20_1984),
            KnownGame(mark: " 1999081614163300$".latin1, id: discSwapGame, cheat: nil),
        ]

        private static let discSwapGame = "SLES-02136"
        private static let swapCheck: UInt32 = 0x8C43_2678
        private static let swapCall: UInt32 = 0x8006_75E8
        /// Ends a function.
        private static let returnCode: UInt32 = 0x03E0_0008

        private let options: PopsOptions
        private let operation: Operation
        private var game: KnownGame?
        private var isCheatDone = false
        private var isSwapDone = false
        private var isVideoDone = false

        init(_ options: PopsOptions, _ operation: Operation) {
            self.options = options
            self.operation = operation
        }

        private var needsSwapFix: Bool { game?.id == Self.discSwapGame }

        func apply(_ block: inout [UInt8], _ length: Int, _ position: Int) {
            if position == 0 { identify(block, length) }
            block.withUnsafeMutableBytes { block in
                let code = block.baseAddress!
                if options.enableCheats && !isCheatDone, let cheat = game?.cheat { unlock(code, length, cheat) }
                if needsSwapFix && !isSwapDone { fixDiscSwap(code, length) }
                if options.patchVideoMode { patchVideo(code, length, position) }
            }
        }

        /// Tells what could not be done.
        func finish() {
            if options.enableCheats {
                if let game {
                    if game.cheat == nil {
                        operation.log(t("There are no cheats for {0}.", game.id))
                    } else if !isCheatDone {
                        operation.log(t("The place for the cheat was not found. The game is unchanged."))
                    }
                } else {
                    operation.log(t("There are no cheats for this game."))
                }
            }
            if needsSwapFix && !isSwapDone { operation.log(t("The place for the disc swap fix was not found. The game is unchanged.")) }
            if options.patchVideoMode && !isVideoDone { operation.log(t("No video mode was found that could be changed.")) }
        }

        private func identify(_ block: [UInt8], _ length: Int) {
            let starts = Set(Self.games.map { $0.mark[0] })
            for i in stride(from: 0, to: length, by: 4) where starts.contains(block[i]) {
                guard let found = Self.games.first(where: { i + $0.mark.count <= length && block.hasAt(i, $0.mark) }) else { continue }
                game = found
                operation.log(t("Recognized game: {0}", found.id))
                return
            }
        }

        @inline(__always) private func word(_ code: UnsafeMutableRawPointer, _ at: Int) -> UInt32 {
            UInt32(littleEndian: code.loadUnaligned(fromByteOffset: at, as: UInt32.self))
        }

        @inline(__always) private func put(_ code: UnsafeMutableRawPointer, _ at: Int, _ value: UInt32) {
            code.storeBytes(of: value.littleEndian, toByteOffset: at, as: UInt32.self)
        }

        private func unlock(_ code: UnsafeMutableRawPointer, _ length: Int, _ cheat: UInt32) {
            for i in stride(from: 0, through: length - 4, by: 4) where word(code, i) == cheat {
                put(code, i, cheat & 0xFF00_FFFF | 0x22_0000)
                isCheatDone = true
                operation.log(t("The test menu for saving is unlocked."))
                return
            }
        }

        private func fixDiscSwap(_ code: UnsafeMutableRawPointer, _ length: Int) {
            for i in stride(from: 0, through: length - 4, by: 4) {
                let value = word(code, i)
                if value == Self.swapCheck { put(code, i, value & 0xFFFF_FF00 | 0x74) }
                if value != Self.swapCall || i < 8 { continue }
                put(code, i - 8, word(code, i - 8) & 0xFFFF_FF00 | 0x07)
                isSwapDone = true
                operation.log(t("The disc swap of the game is fixed."))
                return
            }
        }

        private func patchVideo(_ code: UnsafeMutableRawPointer, _ length: Int, _ position: Int) {
            for i in stride(from: 0, through: length - 8, by: 4) {
                let value = word(code, i)
                let next = word(code, i + 4)
                // Two instructions that set the position of the picture for PAL. One bit of them names the register.
                if value & 0xFFFE_FFFF == 0x2490_0013 && next & 0xFFFE_FFFF == 0x2490_0010 {
                    put(code, i, value & 0xFFFF_0000 | 0xFFF8)
                    put(code, i + 4, next & 0xFFFF_0000 | 0xFFF8)
                    operation.log(t("Picture position changed at sector {0}.", (position + i) / PopsImage.sectorSize))
                    continue
                }
                if next != Self.returnCode || i + 28 > length || !isVideoMode(code, i) { continue }
                isVideoDone = true
                // This game would run at the wrong speed in NTSC.
                if let game, game.id == Self.games[0].id {
                    operation.log(t("The video mode of {0} stays as it is. The game does not run at the right speed in NTSC.", game.id))
                    continue
                }
                // The function that tells the video mode always returns 0 now.
                put(code, i + 12, 0)
                put(code, i + 16, 0x2402_0000)
                let store = isStore(value) ? i : i + 8
                put(code, store, word(code, store) & 0xFF00_FFFF | 0x20_0000)
                operation.log(t("Video mode changed to NTSC at sector {0}.", (position + i) / PopsImage.sectorSize))
            }
        }

        /// An instruction that writes a number into the memory.
        private func isStore(_ value: UInt32) -> Bool { value >> 16 == 0xAC24 }

        /// The function that sets the video mode, and behind it the one that tells it. The second instruction is the end of the first function already.
        private func isVideoMode(_ code: UnsafeMutableRawPointer, _ at: Int) -> Bool {
            let first = word(code, at)
            return first >> 16 & 0xFF != 0xBD && first >> 24 != 0x27 && word(code, at + 12) >> 16 == 0x3C02 && word(code, at + 16) >> 16 == 0x8C42
                && word(code, at + 20) == Self.returnCode && word(code, at + 24) == 0 && (isStore(first) || isStore(word(code, at + 8)))
        }
    }
}
