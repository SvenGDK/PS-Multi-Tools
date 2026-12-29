package com.psmultitools.core.discs

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.TargetStream
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.putU16le
import com.psmultitools.core.io.readFully
import com.psmultitools.core.io.requireSpace
import com.psmultitools.core.io.write
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t

/** What to write for the data tracks of a disc. */
enum class DataTrackOutput(private val title: String, private val explanation: String) {
    /** The 2048 data bytes of each sector. The result is an ISO that can be opened and mounted. */
    Iso(mark("ISO, 2048 bytes per sector"), mark("The result can be opened and mounted.")),

    /** The first 2336 bytes of each sector, as "bchunk -p" does it. Only for programs that ask for this form. */
    Raw2336(mark("Raw, 2336 bytes per sector"), mark("As \"bchunk -p\" writes it. No program can mount this file. Only for tools that ask for it.")),
    None(mark("Leave out"), mark("Only the sound is written.")),
    ;

    val label: String get() = t(title)

    val help: String get() = t(explanation)
}

/** What to write for the sound tracks of a disc. */
enum class AudioTrackOutput(private val title: String) {
    Wave("WAV"),

    /** The samples without header (44.1 kHz, 16 bit, stereo). */
    Cdr(mark("CDR, without header")),
    None(mark("Leave out")),
    ;

    val label: String get() = if (this == Wave) title else t(title)
}

/** Writes the tracks of a CUE sheet into separate files: "Name01.iso", "Name02.wav" and so on. */
object TrackExporter {
    private const val BATCH_SECTORS = 256
    private const val AUDIO_SECTOR_SIZE = 2352
    private const val WAVE_HEADER_SIZE = 44

    /** Names of the files that [export] writes with the same values. */
    fun targets(sheet: CueSheet, name: String, data: DataTrackOutput, audio: AudioTrackOutput): List<String> =
        sheet.tracks.filter { isWanted(it, data, audio) }.map { nameOf(it, name, audio) }

    /** Writes the tracks. Existing files are replaced. */
    fun export(sheet: CueSheet, folder: StorageFolder, name: String, data: DataTrackOutput, audio: AudioTrackOutput, operation: Operation): List<StorageFile> {
        val tracks = sheet.tracks.filter { isWanted(it, data, audio) }
        if (tracks.isEmpty()) throw UserException(t("There is no track to write with these options."))
        for (track in tracks) {
            if (track.fileType == CueFileType.Aiff || track.fileType == CueFileType.Mp3) {
                throw UserException(t("Track {0} is stored as {1}. Only BIN and WAV files can be converted.", track.number, track.fileType.name.uppercase()))
            }
            if (!track.isAudio && data == DataTrackOutput.Raw2336 && track.sectorSize != 2352) {
                throw UserException(t("Track {0} has no complete sectors ({1}). It can only be written as ISO.", track.number, track.modeText))
            }
        }
        BinMerger.requireOtherFiles(folder, tracks.map { nameOf(it, name, audio) }, sheet.allFiles)

        val total = maxOf(1, tracks.sumOf { it.sectorCount.toLong() * sizeOfSector(it, data) })
        var done = 0L
        val files = mutableListOf<StorageFile>()
        for (track in tracks) {
            val fileName = nameOf(track, name, audio)
            val skip = if (track.isAudio || data == DataTrackOutput.Raw2336) 0 else track.dataOffset
            val take = sizeOfSector(track, data)
            val before = done
            val length = track.sectorCount.toLong() * take
            operation.report(done, total, t("Writing {0}", fileName))
            folder.requireSpace(length)
            files += folder.write(fileName) { output ->
                if (track.isAudio && audio == AudioTrackOutput.Wave) output.write(waveHeader(length))
                copySectors(track, skip, take, output) { sectors -> operation.report(before + sectors.toLong() * take, total) }
            }
            done += length
            operation.log(t("Track {0}: {1}, {2}, {3}", two(track.number), track.modeText, Msf.format(track.sectorCount), fileName))
        }
        return files
    }

    private fun isWanted(track: CueTrack, data: DataTrackOutput, audio: AudioTrackOutput): Boolean = if (track.isAudio) audio != AudioTrackOutput.None else data != DataTrackOutput.None

    private fun sizeOfSector(track: CueTrack, data: DataTrackOutput): Int = if (track.isAudio) AUDIO_SECTOR_SIZE else if (data == DataTrackOutput.Raw2336) 2336 else DiscImage.SECTOR_SIZE

    private fun nameOf(track: CueTrack, name: String, audio: AudioTrackOutput): String =
        name + two(track.number) + if (!track.isAudio) ".iso" else if (audio == AudioTrackOutput.Wave) ".wav" else ".cdr"

    private fun copySectors(track: CueTrack, skip: Int, take: Int, output: TargetStream, report: (Int) -> Unit) = track.file.open().use { input ->
        val source = ByteArray(BATCH_SECTORS * track.sectorSize)
        val target = ByteArray(BATCH_SECTORS * take)
        var done = 0
        while (done < track.sectorCount) {
            val count = minOf(BATCH_SECTORS, track.sectorCount - done)
            input.readFully(track.offset + done.toLong() * track.sectorSize, source, 0, count * track.sectorSize)
            for (i in 0 until count) System.arraycopy(source, i * track.sectorSize + skip, target, i * take, take)
            if (track.fileType == CueFileType.Motorola) swapBytes(target, count * take)
            output.write(target, 0, count * take)
            done += count
            report(done)
        }
    }

    private fun swapBytes(data: ByteArray, count: Int) {
        for (i in 0 until count - 1 step 2) {
            val first = data[i]
            data[i] = data[i + 1]
            data[i + 1] = first
        }
    }

    /** Header of a WAV file with the sound format of a CD. */
    private fun waveHeader(length: Long): ByteArray {
        val header = ByteArray(WAVE_HEADER_SIZE)
        "RIFF".toByteArray().copyInto(header)
        header.putI32le(4, (length + 36).toInt())
        "WAVEfmt ".toByteArray().copyInto(header, 8)
        header.putI32le(16, 16)
        header.putU16le(20, 1)
        header.putU16le(22, 2)
        header.putI32le(24, 44100)
        header.putI32le(28, 44100 * 4)
        header.putU16le(32, 4)
        header.putU16le(34, 16)
        "data".toByteArray().copyInto(header, 36)
        header.putI32le(40, length.toInt())
        return header
    }
}
