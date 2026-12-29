package com.psmultitools.core.discs

import com.psmultitools.core.io.StorageFile

/** What the sectors of a track contain. */
enum class TrackMode {
    /** Sound, 2352 bytes per sector (2448 with graphics). */
    Audio,

    /** MODE1/2352: complete sectors, data at byte 16. */
    Mode1Raw,

    /** MODE1/2048: only the data. */
    Mode1,

    /** MODE2/2352 and CDI/2352: complete sectors, data at byte 24. */
    Mode2Raw,

    /** MODE2/2048: only the data. */
    Mode2Form1,

    /** MODE2/2336 and CDI/2336: sectors without the first 16 bytes, data at byte 8. */
    Mode2,
}

/** How a file of a CUE sheet is stored. */
enum class CueFileType {
    Binary,

    /** Sound with swapped bytes. */
    Motorola,
    Wave,
    Aiff,
    Mp3,
}

/** An index of a track. [sector] counts from the start of the file, [discSector] from the start of the disc. */
data class CueIndex(val number: Int, val file: StorageFile, val sector: Int, val discSector: Int)

/** A track of a CUE sheet. */
class CueTrack internal constructor(
    val number: Int,
    val mode: TrackMode,
    /** The type as written in the sheet, for example MODE2/2352. */
    val modeText: String,
    /** Bytes per sector in the file. */
    val sectorSize: Int,
    /** The file with INDEX 01. */
    val file: StorageFile,
    val fileType: CueFileType,
    /** Silent sectors before the track that are not in the file (PREGAP). */
    val pregap: Int,
    /** Silent sectors after the track that are not in the file (POSTGAP). */
    val postgap: Int,
    val indexes: List<CueIndex>,
    /** Number of sectors from INDEX 01 to the next track. */
    val sectorCount: Int,
    /** Position of INDEX 01 in the file, in bytes. */
    val offset: Long,
    /** Other lines of the track: FLAGS, ISRC, TITLE, PERFORMER, SONGWRITER. */
    val texts: Map<String, String>,
) {
    /** INDEX 01, the place where the track starts. */
    val start: CueIndex = indexes.first { it.number == 1 }

    /** INDEX 00, the start of the gap before the track, or null. */
    val gap: CueIndex? get() = indexes.firstOrNull { it.number == 0 }

    /** INDEX 01 on the disc. The first track starts at 0. */
    val startSector: Int get() = start.discSector

    val isAudio: Boolean get() = mode == TrackMode.Audio

    /** Position of the 2048 data bytes inside of a sector. */
    val dataOffset: Int
        get() = when (mode) {
            TrackMode.Mode1Raw -> 16
            TrackMode.Mode2Raw -> 24
            TrackMode.Mode2 -> 8
            else -> 0
        }

    val title: String? get() = texts["TITLE"]

    val performer: String? get() = texts["PERFORMER"]
}
