package com.psmultitools.core.discs

import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.readAll
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.u32le
import com.psmultitools.core.text.t
import java.io.IOException

/** Files that a sheet or a split image needs were not found. The user can choose them, or the folder with them. */
class MissingFilesException(val names: List<String>, message: String) : UserException(message)

/** CUE sheet with one or several files. */
class CueSheet private constructor(
    /** The sheet, or the image itself when it has no sheet. */
    val file: StorageFile,
    val tracks: List<CueTrack>,
    /** The files in the order of the sheet, without duplicates. */
    val files: List<StorageFile>,
    /** Lines that belong to the whole disc: CATALOG, TITLE, PERFORMER, SONGWRITER. */
    val texts: Map<String, String>,
) {
    val name: String get() = file.name

    /** Sectors of the disc, with the gaps that are not in the files. */
    val sectorCount: Int get() = tracks.last().let { sectors(it.startSector.toLong() + it.sectorCount + it.postgap) }

    /** The first track with data, or null for an audio CD. */
    val dataTrack: CueTrack? get() = tracks.firstOrNull { !it.isAudio }

    /** The sheet and all its files, for copying a backup. */
    val allFiles: List<StorageFile> get() = if (file in files) files else listOf(file) + files

    companion object {
        private const val MAX_SIZE = 1L shl 20

        /** Reads a sheet, finds its files (also when upper and lower case differ) and calculates all positions. */
        fun load(file: StorageFile, near: Neighbours = Neighbours.None): CueSheet {
            if (file.size > MAX_SIZE) throw UserException(t("{0} is too large for a CUE sheet.", file.name))
            val data = file.open().use { it.readAll() }

            // Old sheets are not UTF-8. The right code page is the one that leads to existing files.
            var missing: List<String>? = null
            for (text in decode(data)) {
                val sheet = CueText.parse(text, file, near)
                if (sheet.missing.isEmpty()) return sheet.build()
                if (missing == null) missing = sheet.missing
            }
            throw MissingFilesException(
                missing!!,
                when {
                    near.isUnknown -> unseenText(file.name)
                    missing.size == 1 -> t("Could not read {0}: the file \"{1}\" is missing. It has to be in the folder of the CUE sheet.", file.name, missing[0])
                    else -> t(
                        missing.size, "Could not read {0}: {1} file is missing, for example \"{2}\". It has to be in the folder of the CUE sheet.",
                        "Could not read {0}: {1} files are missing, for example \"{2}\". They have to be in the folder of the CUE sheet.", file.name, missing.size, missing[0],
                    )
                },
            )
        }

        /** Opens a sheet, or an image without sheet. The sheet that belongs to a BIN file is used when it exists, otherwise the image counts as one track. */
        fun open(file: StorageFile, near: Neighbours = Neighbours.None): CueSheet {
            if (isSheet(file.name)) return load(file, near)
            return findFor(file, near)?.let { load(it, near) } ?: fromImage(file)
        }

        /** A sheet for an image without CUE file: one data track with the whole file. */
        fun fromImage(file: StorageFile): CueSheet = file.open().use { image ->
            fun hasVolume(sectorSize: Int, offset: Int) = image.readUpTo(16L * sectorSize + offset + 1, 5).hasAt(0, "CD001")
            val head = image.readUpTo(0, 16)
            val mode = when {
                head.size == 16 && head.hasAt(0, DiscImage.SYNC) -> if (head[15] == 1.toByte()) TrackMode.Mode1Raw else TrackMode.Mode2Raw
                hasVolume(2048, 0) -> TrackMode.Mode1
                hasVolume(2336, 8) -> TrackMode.Mode2
                else -> throw UserException(t("{0} is not a CD image and has no CUE sheet.", file.name))
            }
            val (text, size) = when (mode) {
                TrackMode.Mode1Raw -> "MODE1/2352" to 2352
                TrackMode.Mode2Raw -> "MODE2/2352" to 2352
                TrackMode.Mode1 -> "MODE1/2048" to 2048
                else -> "MODE2/2336" to 2336
            }
            val index = CueIndex(1, file, 0, 0)
            CueSheet(file, listOf(CueTrack(1, mode, text, size, file, CueFileType.Binary, 0, 0, listOf(index), sectors(image.size / size), 0, emptyMap())), listOf(file), emptyMap())
        }

        /** The CUE sheet that belongs to a BIN file: same name, or the first sheet next to it that names the file. Null when there is none. */
        fun findFor(file: StorageFile, near: Neighbours): StorageFile? {
            val sheets = near.files.filter { isSheet(it.name) }
            val stem = FileNames.stem(file.name)
            return sheets.firstOrNull { FileNames.stem(it.name).equals(stem, ignoreCase = true) } ?: sheets.firstOrNull { sheet ->
                try {
                    load(sheet, near).files.any { it.name.equals(file.name, ignoreCase = true) && it.size == file.size }
                } catch (_: UserException) {
                    false // A broken sheet of another game.
                } catch (_: IOException) {
                    false
                }
            }
        }

        fun isSheet(name: String): Boolean = FileNames.extension(name) == ".cue"

        /** Sheets are text files without a mark for their encoding. The most probable one comes first. */
        private fun decode(data: ByteArray): Sequence<String> = sequence {
            if (data.hasAt(0, "\u00FF\u00FE")) {
                yield(String(data, 2, data.size - 2, Charsets.UTF_16LE))
                return@sequence
            }
            if (data.hasAt(0, "\u00FE\u00FF")) {
                yield(String(data, 2, data.size - 2, Charsets.UTF_16BE))
                return@sequence
            }
            val start = if (data.hasAt(0, "\u00EF\u00BB\u00BF")) 3 else 0
            decodeUtf8(data, start)?.let { yield(it) }
            if (data.all { it >= 0 }) return@sequence
            for (charset in sequenceOf(LegacyText.ofSystem(), LegacyText.windows(1252), LegacyText.windows(932)).filterNotNull().distinct()) {
                yield(String(data, start, data.size - start, charset))
            }
        }
    }

    /** The lines of a sheet before the positions are known. */
    private class CueText(private val file: StorageFile, private val near: Neighbours) {
        private val tracks = mutableListOf<Entry>()
        private val texts = texts()
        private val files = mutableListOf<Pair<StorageFile, CueFileType>>()
        val missing = mutableListOf<String>()

        fun build(): CueSheet {
            val positions = tracks.map { arrayOfNulls<Position>(it.indexes.size) }
            val ends = LongArray(tracks.size)
            val places = List(files.size) { mutableListOf<Place>() }
            tracks.forEachIndexed { t, track -> track.indexes.forEachIndexed { i, index -> places[index.file] += Place(t, i, index.sector) } }
            var disc = 0L
            var gaps = 0L
            files.forEachIndexed { f, (file, type) ->
                val sound = if (type == CueFileType.Wave) waveData(file) else DiscPart(0, file.size)
                var offset = 0L
                var before = 0
                var size = places[f].firstOrNull()?.let { tracks[it.track].sectorSize } ?: RAW_SIZE
                places[f].forEachIndexed { i, place ->
                    val track = tracks[place.track]
                    if (place.sector < before) throw UserException(t("Could not read {0}: the positions of track {1} are not in order.", this.file.name, track.number))
                    // Tracks of one file may have different sector sizes, so the bytes are counted track by track.
                    offset += (place.sector - before).toLong() * size
                    before = place.sector
                    size = track.sectorSize
                    if (offset > sound.length) {
                        throw UserException(t("Could not read {0}: track {1} starts after the end of {2}. The file is incomplete.", this.file.name, track.number, file.name))
                    }
                    if (place.index == 0) {
                        // The two seconds before the first track are always there and do not count.
                        if (place.track > 0) gaps += tracks[place.track - 1].postgap + track.pregap
                        if (i > 0) ends[places[f][i - 1].track] = place.sector.toLong()
                    }
                    positions[place.track][place.index] = Position(sound.offset + offset, sectors(disc + place.sector + gaps))
                }
                val total = before + (sound.length - offset) / size
                places[f].lastOrNull()?.let { ends[it.track] = total }
                disc += total
            }

            val result = tracks.mapIndexed { t, track ->
                val main = track.indexes.indexOfFirst { it.number == 1 }
                val index = track.indexes[main]
                val (file, type) = files[index.file]
                CueTrack(
                    track.number, track.mode, track.modeText, track.sectorSize, file, type, track.pregap, track.postgap,
                    track.indexes.mapIndexed { i, it -> CueIndex(it.number, files[it.file].first, it.sector, positions[t][i]!!.discSector) },
                    sectors(ends[t] - index.sector), positions[t][main]!!.offset, track.texts,
                )
            }
            return CueSheet(file, result, files.map { it.first }.distinct(), texts)
        }

        private fun read(text: String) {
            val names = mutableListOf<Pair<String, CueFileType>>()
            text.lineSequence().forEachIndexed { i, raw ->
                val number = i + 1
                val line = raw.trimSpaces().trim('\uFEFF', '\u0000', '\u001A')
                val space = line.indexOfAny(SPACES)
                val command = (if (space < 0) line else line.substring(0, space)).uppercase()
                val rest = if (space < 0) "" else line.substring(space + 1).trimSpaces()
                when (command) {
                    "FILE" -> names += splitFile(rest)
                    "TRACK" -> {
                        if (names.isEmpty()) throw error(number, t("TRACK comes before FILE"))
                        tracks += parseTrack(number, rest)
                    }
                    "INDEX", "PREGAP", "POSTGAP" -> {
                        val track = tracks.lastOrNull() ?: throw error(number, t("{0} comes before TRACK", command))
                        val parts = rest.split(*SPACES).filter { it.isNotEmpty() }
                        val position = Msf.parse(parts.lastOrNull().orEmpty()) ?: throw error(number, t("\"{0}\" is not a position in the form MM:SS:FF", rest))
                        when (command) {
                            "PREGAP" -> track.pregap = position
                            "POSTGAP" -> track.postgap = position
                            else -> {
                                val index = if (parts.size == 2) digits(parts[0]) else null
                                track.indexes += Index(index ?: throw error(number, t("INDEX needs a number and a position")), names.size - 1, position)
                            }
                        }
                    }
                    "CATALOG", "TITLE", "PERFORMER", "SONGWRITER", "ISRC", "FLAGS", "CDTEXTFILE" -> (tracks.lastOrNull()?.texts ?: texts)[command] = rest.trim('"')
                }
            }
            if (tracks.isEmpty()) throw UserException(t("Could not read {0}: it contains no tracks. It is not a CUE sheet.", file.name))
            for (track in tracks) if (track.indexes.none { it.number == 1 }) throw UserException(t("Could not read {0}: track {1} has no INDEX 01.", file.name, track.number))
            for ((name, type) in names) resolve(name, names.size == 1)?.let { files += it to type } ?: run { missing += name.split('/', '\\').last().replace("\u0000", "") }
        }

        private fun splitFile(rest: String): Pair<String, CueFileType> {
            val quote = rest.indexOf('"')
            val end = rest.lastIndexOf('"')
            val space = rest.lastIndexOfAny(SPACES)
            val (name, type) = when {
                quote >= 0 && end > quote -> rest.substring(quote + 1, end) to rest.substring(end + 1)
                space < 0 -> rest to ""
                else -> rest.substring(0, space) to rest.substring(space)
            }
            return name.trimSpaces() to when (type.trimSpaces().uppercase()) {
                "WAVE" -> CueFileType.Wave
                "MOTOROLA" -> CueFileType.Motorola
                "AIFF" -> CueFileType.Aiff
                "MP3" -> CueFileType.Mp3
                else -> CueFileType.Binary
            }
        }

        private fun parseTrack(line: Int, rest: String): Entry {
            val parts = rest.split(*SPACES).filter { it.isNotEmpty() }
            val number = parts.firstOrNull()?.let { digits(it) }
            if (parts.size < 2 || number == null) throw error(line, t("TRACK needs a number and a type"))
            val (mode, size) = when (parts[1].uppercase()) {
                "AUDIO" -> TrackMode.Audio to RAW_SIZE
                "CDG" -> TrackMode.Audio to 2448
                "MODE1/2352" -> TrackMode.Mode1Raw to RAW_SIZE
                "MODE1/2048" -> TrackMode.Mode1 to 2048
                "MODE2/2352", "CDI/2352" -> TrackMode.Mode2Raw to RAW_SIZE
                "MODE2/2048" -> TrackMode.Mode2Form1 to 2048
                "MODE2/2336", "CDI/2336" -> TrackMode.Mode2 to 2336
                else -> throw error(line, t("the track type {0} is not supported", parts[1]))
            }
            return Entry(number, mode, parts[1], size)
        }

        /** The path in the sheet counts first, then the same name next to the sheet, then a file that is called like the sheet. */
        private fun resolve(name: String, isOnlyFile: Boolean): StorageFile? {
            near.findAt(name)?.let { return it }
            near.find(name.split('/', '\\').last())?.let { return it }
            return if (isOnlyFile) listOf(".bin", ".img", ".iso").firstNotNullOfOrNull { near.find(FileNames.stem(file.name) + it) } else null
        }

        private fun error(line: Int, text: String) = UserException(t("Could not read {0}, line {1}: {2}.", file.name, line, text))

        companion object {
            fun parse(text: String, file: StorageFile, near: Neighbours): CueText = CueText(file, near).apply { read(text) }
        }
    }

    private class Place(val track: Int, val index: Int, val sector: Int)

    private class Position(val offset: Long, val discSector: Int)

    private class Index(val number: Int, val file: Int, val sector: Int)

    private class Entry(val number: Int, val mode: TrackMode, val modeText: String, val sectorSize: Int) {
        var pregap = 0
        var postgap = 0
        val indexes = mutableListOf<Index>()
        val texts = texts()
    }
}

private const val RAW_SIZE = 2352
private const val MAX_CHUNKS = 1000
private val SPACES = charArrayOf(' ', '\t')

private fun texts() = LinkedHashMap<String, String>()

/** No disc has more sectors than fit into 31 bits. Larger numbers come from damaged sheets. */
private fun sectors(count: Long): Int = count.coerceIn(0, Int.MAX_VALUE.toLong()).toInt()

/** Position and length of the sound in a WAV file. */
private fun waveData(file: StorageFile): DiscPart = CachedSource(file.open()).use { source ->
    var position = 12L
    var chunks = 0
    while (position + 8 <= source.size && chunks++ < MAX_CHUNKS) {
        val head = source.readAt(position, 8)
        val length = head.u32le(4)
        if (head.hasAt(0, "data")) return DiscPart(position + 8, minOf(length, source.size - position - 8))
        position += 8 + length + (length and 1)
    }
    throw UserException(t("{0} is not a WAV file.", file.name))
}
