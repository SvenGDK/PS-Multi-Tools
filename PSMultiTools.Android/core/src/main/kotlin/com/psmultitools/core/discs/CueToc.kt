package com.psmultitools.core.discs

import com.psmultitools.core.io.UserException
import com.psmultitools.core.text.t

/** A track in a TOC: start of the gap (INDEX 00) and of the track (INDEX 01), counted from the start of the first track. */
data class TocTrack(val gap: Long, val start: Long)

/** Creates the TOC file that the PS1 emulator of the PS4 needs next to a BIN file. The result is the same as that of cue2toc. */
object CueToc {
    private const val ENTRY_SIZE = 10

    /** TOC of a sheet with one BIN file. Join the tracks first when there are several files. */
    fun create(sheet: CueSheet): ByteArray {
        if (sheet.files.size > 1) throw UserException(t("{0} has one BIN file per track. Merge the tracks first.", sheet.name))
        if (sheet.tracks.none { it.mode == TrackMode.Mode2Raw }) throw UserException(t("{0} has no MODE2/2352 track. PS1 discs always have one.", sheet.name))
        val file = sheet.files[0]
        val length = file.size
        if (length % 2352 != 0L) throw UserException(t("The size of {0} is not a multiple of 2352 bytes. It is not a raw CD image or it is incomplete.", file.name))

        // Without INDEX 00 the gap has no length.
        return create(sheet.tracks.map { TocTrack((if (it.pregap > 0) it.start else it.gap ?: it.start).sector.toLong(), it.start.sector.toLong()) }, length / 2352)
    }

    /** TOC of a disc whose content is put together from several files. [sectors] is the size of the disc. */
    fun create(tracks: List<TocTrack>, sectors: Long): ByteArray {
        val toc = ByteArray(ENTRY_SIZE * (3 + tracks.size))
        // First track (always 1) and disc type (CD-XA), number of the last track, end of the disc.
        toc[0] = 0x41
        toc[2] = 0xA0.toByte()
        toc[7] = 0x01
        toc[8] = 0x20
        toc[10] = 0x01
        toc[12] = 0xA1.toByte()
        toc[17] = Msf.toBcd(tracks.size)
        toc[20] = 0x01
        toc[22] = 0xA2.toByte()
        writePosition(toc, 27, sectors)
        tracks.forEachIndexed { i, track ->
            val entry = ENTRY_SIZE * (3 + i)
            toc[entry] = if (i == 0) 0x41 else 0x01
            toc[entry + 2] = Msf.toBcd(i + 1)
            if (i == 0) {
                Msf.writeBcd(toc, entry + 7, Msf.LEAD_IN.toLong())
            } else {
                writePosition(toc, entry + 3, track.gap)
                writePosition(toc, entry + 7, track.start)
            }
        }
        return toc
    }

    /** Writes a position on the disc. A full second is written as frame 75 of the second before, as the PSIO tools do it. */
    private fun writePosition(target: ByteArray, offset: Int, sector: Long) {
        val position = sector + Msf.LEAD_IN
        val isFullSecond = position % Msf.PER_SECOND == 0L
        Msf.writeBcd(target, offset, if (isFullSecond) position - 1 else position)
        if (isFullSecond) target[offset + 2] = 0x75
    }
}
