package com.psmultitools.core.discs

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.copyTo
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.readFully
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.requireSpace
import com.psmultitools.core.io.u8
import com.psmultitools.core.io.write
import com.psmultitools.core.io.writeZeros
import com.psmultitools.core.text.t

/**
 * Options for [PopsImage.create]. The names of cue2pops are in brackets.
 * @property gapSeconds Moves the start of all tracks after the first: +2 (gap++), 0 or -2 (gap--) seconds.
 * @property patchVideoMode Changes PAL games to NTSC and moves the picture (vmode).
 * @property enableCheats Unlocks the test menu for saving in the games that are known for it (trainer).
 */
data class PopsOptions(val gapSeconds: Int = 0, val patchVideoMode: Boolean = false, val enableCheats: Boolean = false)

/** Converts PS1 dumps to VCD files for POPS on the PS2 and back. */
object PopsImage {
    private const val SECTOR_SIZE = 2352
    private const val HEADER_SIZE = DiscImage.POPS_HEADER_SIZE
    private const val BLOCK_SIZE = 1 shl 20
    private const val FIRST_ENTRY = 0x1E
    private const val ENTRY_SIZE = 10

    /** Largest number of tracks in the header: it is written with two decimal digits. */
    private const val MAX_TRACKS = 99

    /**
     * Writes a VCD file. The result is the same as that of cue2pops 2.0, except for positions that cue2pops calculates wrong.
     * Sheets with several BIN files are joined on the way.
     */
    fun create(sheet: CueSheet, folder: StorageFolder, name: String, options: PopsOptions, operation: Operation): StorageFile {
        if (sheet.tracks[0].mode != TrackMode.Mode2Raw) throw UserException(t("The first track of {0} is {1}. PS1 discs start with a MODE2/2352 track.", sheet.name, sheet.tracks[0].modeText))
        if (sheet.tracks.any { it.sectorSize != SECTOR_SIZE || it.fileType != CueFileType.Binary }) {
            throw UserException(t("{0} contains tracks that are not stored with 2352 bytes per sector in BIN files.", sheet.name))
        }
        if (sheet.tracks.size > MAX_TRACKS) throw UserException(t("{0} has too many tracks.", sheet.name))
        BinMerger.requireOtherFiles(folder, listOf(name), sheet.allFiles)

        // Position of each file in the joined image.
        val starts = HashMap<StorageFile, Long>()
        var size = 0L
        for (file in sheet.files) {
            starts[file] = size
            size += file.size
        }
        if (size % SECTOR_SIZE != 0L) throw UserException(t("The BIN files of {0} are incomplete. Their size is not a multiple of {1} bytes.", sheet.name, SECTOR_SIZE))
        fun position(index: CueIndex): Long = starts.getValue(index.file) / SECTOR_SIZE + index.sector

        // A single PREGAP is the mark of CDRWIN: the two silent seconds before the first sound track are missing in the file.
        val pregaps = sheet.tracks.count { it.pregap > 0 }
        val postgaps = sheet.tracks.count { it.postgap > 0 }
        val insertGap = pregaps == 1 && postgaps == 0
        if (insertGap) operation.log(t("The sheet was made by CDRWIN. The missing gap of two seconds is inserted before the first sound track."))
        val sectors = size / SECTOR_SIZE + Msf.LEAD_IN * (pregaps + postgaps)
        val firstAudio = sheet.tracks.firstOrNull { it.isAudio }
        val audioStart = if (firstAudio == null) size else position(firstAudio.gap ?: firstAudio.start) * SECTOR_SIZE

        val header = ByteArray(HEADER_SIZE)
        val lastType = typeOf(sheet.tracks.last())
        header[0x00] = 0x41
        header[0x02] = 0xA0.toByte()
        header[0x07] = 0x01
        header[0x08] = 0x20
        header[0x0A] = lastType
        header[0x0C] = 0xA1.toByte()
        header[0x11] = Msf.toBcd(sheet.tracks.last().number)
        header[0x14] = lastType
        header[0x16] = 0xA2.toByte()
        Msf.writeBcd(header, 0x1B, sectors + Msf.LEAD_IN)
        val shift = Msf.LEAD_IN + (if (insertGap) Msf.LEAD_IN else 0) + options.gapSeconds * Msf.PER_SECOND
        sheet.tracks.forEachIndexed { i, track ->
            val entry = FIRST_ENTRY + i * ENTRY_SIZE
            header[entry] = typeOf(track)
            header[entry + 2] = Msf.toBcd(track.number)
            Msf.writeBcd(header, entry + 3, maxOf(0, position(track.gap ?: track.start) + if (i == 0) 0 else shift))
            Msf.writeBcd(header, entry + 7, maxOf(0, position(track.start) + if (i == 0) Msf.LEAD_IN else shift))
        }
        "kHn ".toByteArray().copyInto(header, 0x400)
        header.putI32le(0x408, sectors.toInt())
        header.putI32le(0x40C, sectors.toInt())

        folder.requireSpace(HEADER_SIZE + sectors * SECTOR_SIZE)
        return sheet.files.openJoined().use { input ->
            folder.write(name) { output ->
                output.write(header)
                operation.report(0, size, t("Writing {0}", name))
                val patcher = Patcher(options, operation)
                val block = ByteArray(BLOCK_SIZE)
                var isGapMissing = insertGap
                var done = 0L
                while (done < size) {
                    val length = minOf(BLOCK_SIZE.toLong(), size - done).toInt()
                    input.readFully(done, block, 0, length)
                    if (isGapMissing && done + BLOCK_SIZE >= audioStart) {
                        val before = (audioStart - done).toInt()
                        output.write(block, 0, before)
                        output.writeZeros(Msf.LEAD_IN.toLong() * SECTOR_SIZE)
                        output.write(block, before, length - before)
                        isGapMissing = false
                    } else {
                        // Only the data track contains code. Sound would be damaged by the patches.
                        if (done <= audioStart) patcher.apply(block, length, done)
                        output.write(block, 0, length)
                    }
                    done += length
                    operation.report(done, size)
                }
                patcher.finish()
            }
        }
    }

    /**
     * Writes the BIN file and the CUE sheet of a VCD file.
     * @param cueName Name of the new sheet. The BIN file gets the same name.
     */
    fun extract(source: StorageFile, folder: StorageFolder, cueName: String, operation: Operation): BinCue = source.open().use { input ->
        val binName = BinMerger.binNameOf(cueName)
        val header = input.readUpTo(0, HEADER_SIZE)
        if (!DiscImage.isPops(header)) throw UserException(t("{0} is not a VCD file for POPS.", source.name))
        val size = input.size - HEADER_SIZE
        if (size <= 0 || size % SECTOR_SIZE != 0L) throw UserException(t("{0} is incomplete.", source.name))
        val last = Msf.fromBcd(header.u8(0x11))
        if (last !in 1..MAX_TRACKS) throw UserException(t("The list of tracks in {0} is damaged.", source.name))
        BinMerger.requireOtherFiles(folder, listOf(binName, cueName), listOf(source))

        val text = StringBuilder("FILE \"$binName\" BINARY\r\n")
        for (i in 0 until last) {
            val entry = FIRST_ENTRY + i * ENTRY_SIZE
            var gap = Msf.readBcd(header, entry + 3)
            var start = Msf.readBcd(header, entry + 7)
            if (header[entry + 2] != Msf.toBcd(i + 1) || gap == null || start == null) throw UserException(t("The list of tracks in {0} is damaged at track {1}.", source.name, i + 1))
            val isAudio = header[entry] == 0x01.toByte()
            gap = if (i == 0) 0 else gap - Msf.LEAD_IN
            start = if (i == 0) 0 else start - Msf.LEAD_IN
            if (start < 0 || gap < 0 || start.toLong() * SECTOR_SIZE >= size) throw UserException(t("Track {0} in {1} starts outside of the file.", i + 1, source.name))
            // Dumps without INDEX 00 name the same position twice. The silence before the sound is still there.
            if (isAudio && gap == start && start >= Msf.LEAD_IN && isSilent(input, HEADER_SIZE + (start - Msf.LEAD_IN).toLong() * SECTOR_SIZE)) gap = start - Msf.LEAD_IN
            text.append("  TRACK ${two(i + 1)} ${if (isAudio) "AUDIO" else "MODE2/2352"}\r\n")
            if (gap < start) text.append("    INDEX 00 ${Msf.format(gap)}\r\n")
            text.append("    INDEX 01 ${Msf.format(start)}\r\n")
        }

        folder.requireSpace(size)
        val bin = folder.write(binName) { output -> input.copyTo(output, operation, HEADER_SIZE.toLong(), size, status = t("Writing {0}", binName)) }
        BinCue(folder.write(cueName, text.toString().toByteArray()), listOf(bin))
    }

    private fun typeOf(track: CueTrack): Byte = if (track.isAudio) 0x01 else 0x41

    private fun isSilent(input: RandomSource, position: Long): Boolean = input.readAt(position, Msf.LEAD_IN * SECTOR_SIZE).all { it == 0.toByte() }

    /** A game whose code is changed. [cheat] is the start of the instruction that locks the test menu. */
    private class KnownGame(mark: String, val id: String, val cheat: ByteArray? = null) {
        val mark: ByteArray = mark.toByteArray(Charsets.ISO_8859_1)
    }

    /** The changes that cue2pops makes in the code of a game. They work on blocks of 1 MB, a place on the border of two blocks is not found. */
    private class Patcher(private val options: PopsOptions, private val operation: Operation) {
        private var game: KnownGame? = null
        private var isCheatDone = false
        private var isSwapDone = false
        private var isVideoDone = false

        private val needsSwapFix: Boolean get() = game === discSwapGame

        fun apply(block: ByteArray, length: Int, position: Long) {
            if (position == 0L) identify(block, length)
            if (options.enableCheats && !isCheatDone) game?.cheat?.let { unlock(block, length, it) }
            if (needsSwapFix && !isSwapDone) fixDiscSwap(block, length)
            if (options.patchVideoMode) patchVideo(block, length, position)
        }

        /** Tells what could not be done. */
        fun finish() {
            val game = game
            if (options.enableCheats) {
                if (game == null) {
                    operation.log(t("There are no cheats for this game."))
                } else if (game.cheat == null) {
                    operation.log(t("There are no cheats for {0}.", game.id))
                } else if (!isCheatDone) {
                    operation.log(t("The place for the cheat was not found. The game is unchanged."))
                }
            }
            if (needsSwapFix && !isSwapDone) operation.log(t("The place for the disc swap fix was not found. The game is unchanged."))
            if (options.patchVideoMode && !isVideoDone) operation.log(t("No video mode was found that could be changed."))
        }

        private fun identify(block: ByteArray, length: Int) {
            for (i in 0 until length step 4) {
                val found = games.firstOrNull { block[i] == it.mark[0] && i + it.mark.size <= length && block.hasAt(i, it.mark) } ?: continue
                game = found
                operation.log(t("Recognized game: {0}", found.id))
                return
            }
        }

        private fun unlock(block: ByteArray, length: Int, code: ByteArray) {
            for (i in 0..length - code.size step 4) {
                if (block[i] != code[0] || !block.hasAt(i, code)) continue
                block[i + 2] = 0x22
                isCheatDone = true
                operation.log(t("The test menu for saving is unlocked."))
                return
            }
        }

        private fun fixDiscSwap(block: ByteArray, length: Int) {
            for (i in 0..length - 4 step 4) {
                if (block[i] == 0x78.toByte() && block.hasAt(i, swapCheck)) block[i] = 0x74
                if (i < 8 || block[i] != 0xE8.toByte() || !block.hasAt(i, swapCall)) continue
                block[i - 8] = 0x07
                isSwapDone = true
                operation.log(t("The disc swap of the game is fixed."))
                return
            }
        }

        private fun patchVideo(block: ByteArray, length: Int, position: Long) {
            for (i in 0..length - 8 step 4) {
                if (isPicturePosition(block, i, 0x13) && isPicturePosition(block, i + 4, 0x10)) {
                    block[i] = 0xF8.toByte()
                    block[i + 1] = 0xFF.toByte()
                    block[i + 4] = 0xF8.toByte()
                    block[i + 5] = 0xFF.toByte()
                    operation.log(t("Picture position changed at sector {0}.", (position + i) / SECTOR_SIZE))
                    continue
                }
                if (i + 28 > length || !isVideoMode(block, i)) continue
                isVideoDone = true
                // This game would run at the wrong speed in NTSC.
                val known = game
                if (known === games[0]) {
                    operation.log(t("The video mode of {0} stays as it is. The game does not run at the right speed in NTSC.", known.id))
                    continue
                }
                ntscCode.copyInto(block, i + 12)
                for (place in intArrayOf(i + 2, i + 6, i + 10)) {
                    if (block[place] != 0x24.toByte() || block[place + 1] != 0xAC.toByte()) continue
                    block[place] = 0x20
                    break
                }
                operation.log(t("Video mode changed to NTSC at sector {0}.", (position + i) / SECTOR_SIZE))
            }
        }

        private fun isPicturePosition(code: ByteArray, at: Int, first: Int): Boolean =
            code[at] == first.toByte() && code[at + 1] == 0.toByte() && (code[at + 2] == 0x90.toByte() || code[at + 2] == 0x91.toByte()) && code[at + 3] == 0x24.toByte()

        private fun isVideoMode(code: ByteArray, at: Int): Boolean =
            code[at + 4] == 0x08.toByte() && code.hasAt(at + 4, returnCode) && code[at + 2] != 0xBD.toByte() && code[at + 3] != 0x27.toByte() &&
                code[at + 14] == 0x02.toByte() && code[at + 15] == 0x3C.toByte() && code[at + 18] == 0x42.toByte() && code[at + 19] == 0x8C.toByte() &&
                code.hasAt(at + 20, returnCode) && code.hasAt(at + 24, ByteArray(4)) &&
                intArrayOf(at + 2, at + 6, at + 10).any { code[it] == 0x24.toByte() && code[it + 1] == 0xAC.toByte() }
    }

    private val discSwapGame = KnownGame(" 1999081614163300$", "SLES-02136")

    private val games = listOf(
        KnownGame("SCES-00344      ", "SCES-00344", bytes(0x7C, 0x16, 0x20, 0xAC)),
        KnownGame("SCUS-94900      ", "SCUS-94900", bytes(0x9C, 0x19, 0x20, 0xAC)),
        KnownGame("SCPS_10031      ", "SCPS-10031", bytes(0x84, 0x19, 0x20, 0xAC)),
        discSwapGame,
    )

    // Instructions of the PS1 processor, as they stand in the memory.
    private val swapCheck = bytes(0x78, 0x26, 0x43, 0x8C)
    private val swapCall = bytes(0xE8, 0x75, 0x06, 0x80)
    private val returnCode = bytes(0x08, 0x00, 0xE0, 0x03)
    private val ntscCode = bytes(0, 0, 0, 0, 0, 0, 0x02, 0x24)

    private fun bytes(vararg values: Int) = ByteArray(values.size) { values[it].toByte() }
}
