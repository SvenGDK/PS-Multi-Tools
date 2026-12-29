package com.psmultitools.core.discs

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.u8
import com.psmultitools.core.text.mark
import java.io.IOException

/** Title IDs of PS1 and PS2 discs. */
object DiscIds {
    private const val TEXT_SEARCH_SIZE = 7L shl 20

    /** Longest boot line that is found when it stands on the border of two blocks. */
    private const val OVERLAP = 256

    private val anyId = Regex("(?<![A-Z])([A-Z]{4})[_\\- ]?([0-9]{3})\\.?([0-9]{2})(?![0-9])")
    private val wholeId = Regex("[A-Z]{4}[_\\-]?[0-9]{3}\\.?[0-9]{2}(;1)?", RegexOption.IGNORE_CASE)

    /** Names on the memory card: region letters "BI", "BA" or "BE", then the id. */
    private val saveFileId = Regex("B[IAE](S[LCI][PUEK][SMDA]-?[0-9]{5})")

    /** The value behind BOOT or BOOT2 in SYSTEM.CNF. */
    private class BootLine(val value: String, val isPs2: Boolean)

    /** Title ID of a PS1 or PS2 disc as "SLES-01234", null when there is none. */
    fun read(disc: DiscImage): String? {
        val boot = bootFile(disc)
        if (boot != null) normalize(boot.substringAfterLast('/'))?.let { return it }
        // Early games start PSX.EXE. Some of them have a file or a disc label with the id, others only the names of their memory card files.
        if (!disc.fileExists("SYSTEM.CNF") && !disc.fileExists("PSX.EXE")) return null
        val names = sequenceOf(disc.volumeLabel) + disc.files().filter { !it.isFolder }.map { it.name }
        names.firstOrNull { wholeId.matches(it) }?.let { return normalize(it) }
        val program = if (boot != null && disc.fileExists(boot)) boot else "PSX.EXE"
        val code = disc.readFile(program, 4 shl 20) ?: return null
        return saveFileId.find(String(code, Charsets.ISO_8859_1))?.let { normalize(it.groupValues[1]) }
    }

    /** The program that SYSTEM.CNF starts, as path on the disc, for example "SLES_012.34". Null when there is no SYSTEM.CNF. */
    fun bootFile(disc: DiscImage): String? = bootEntry(disc)?.value

    /** True when SYSTEM.CNF names a PS2 program (BOOT2). */
    fun isPs2(disc: DiscImage): Boolean = bootEntry(disc)?.isPs2 == true

    /**
     * Title ID of an image file. Looks into the file system first. When it cannot be read, the start of the file is searched for the boot line.
     * @param near The files next to it. Only a CUE sheet needs them.
     * @param wholeFile Searches the complete file instead of the first 7 MB. That takes a while.
     * @param operation Stops the search when it is cancelled.
     */
    fun find(file: StorageFile, near: Neighbours = Neighbours.None, wholeFile: Boolean = false, operation: Operation? = null): String? {
        val id = DiscImage.tryOpen(file, near)?.use { disc ->
            try {
                read(disc)
            } catch (_: IOException) {
                null // The program of the game is cut off. The boot line may still be there.
            } catch (_: UserException) {
                null
            }
        }
        if (id != null || CueSheet.isSheet(file.name)) return id
        return try {
            file.open().use { searchText(it, if (wholeFile) it.size else TEXT_SEARCH_SIZE, operation) }
        } catch (_: IOException) {
            null
        } catch (_: SecurityException) {
            null
        }
    }

    /** Searches for a line such as "BOOT = cdrom:\SLUS_005.94;1" and returns its id. */
    internal fun searchText(data: RandomSource, length: Long, operation: Operation? = null): String? {
        val buffer = ByteArray((1 shl 20) + OVERLAP)
        var kept = 0
        var done = 0L
        while (done < length) {
            operation?.throwIfCancelled()
            val read = data.read(done, buffer, kept, minOf((buffer.size - kept).toLong(), length - done).toInt())
            if (read <= 0) break
            done += read
            val filled = kept + read
            bootLines(buffer, filled).firstNotNullOfOrNull { normalize(cleanBootPath(it.value).substringAfterLast('/')) }?.let { return it }
            kept = minOf(OVERLAP, filled)
            System.arraycopy(buffer, filled - kept, buffer, 0, kept)
        }
        return null
    }

    /** Finds an id in a text: "cdrom0:\SLUS_200.62;1" and "SLUS20062" become "SLUS-20062". Null when there is none. */
    fun normalize(text: String): String? = anyId.find(text.uppercase())?.destructured?.let { (letters, first, last) -> "$letters-$first$last" }

    /** "SLUS-20062" as the name of the boot file: "SLUS_200.62". Other texts stay as they are. */
    fun toBootName(id: String): String = anyId.matchEntire(id)?.destructured?.let { (letters, first, last) -> "${letters}_$first.$last" } ?: id

    /** Region of an id: Europe, US, Japan, Korea, Asia, China, or "" when it is not known. The text is translated where it is shown. */
    fun regionOf(id: String): String = when (if (id.length < 4) "" else id.take(4).uppercase()) {
        "SLES", "SCES", "SLED", "SCED", "PEPX" -> mark("Europe")
        "SLUS", "SCUS", "PUPX" -> "US"
        "SLPS", "SLPM", "SCPS", "SCPM", "SIPS", "ESPM", "PAPX", "PCPX" -> mark("Japan")
        "SLKA", "SCKA" -> mark("Korea")
        "SLAJ", "SCAJ" -> mark("Asia")
        "SCCS" -> mark("China")
        else -> ""
    }

    private fun bootEntry(disc: DiscImage): BootLine? {
        val text = disc.readFile("SYSTEM.CNF", 64 shl 10) ?: return null
        val lines = bootLines(text, text.size)
        // BOOT2 starts the PS2 program. A disc with both lines is a PS2 disc.
        val line = lines.firstOrNull { it.isPs2 } ?: lines.firstOrNull() ?: return null
        return BootLine(cleanBootPath(line.value).ifEmpty { return null }, line.isPs2)
    }

    /** Finds all places of the form "BOOT2 = value". Images are searched completely, so this works on bytes. */
    private fun bootLines(data: ByteArray, count: Int): List<BootLine> {
        val lines = mutableListOf<BootLine>()
        fun isLetter(at: Int, letter: Char) = data.u8(at) or 0x20 == letter.code
        fun skipSpaces(from: Int): Int {
            var at = from
            while (at < count && (data[at] == ' '.code.toByte() || data[at] == '\t'.code.toByte())) at++
            return at
        }
        var i = 0
        while (i + 5 < count) {
            val start = i++
            if (!isLetter(start, 'b') || !isLetter(start + 1, 'o') || !isLetter(start + 2, 'o') || !isLetter(start + 3, 't')) continue
            if (start > 0 && isWordLetter(data.u8(start - 1))) continue
            val isPs2 = data[start + 4] == '2'.code.toByte()
            var at = skipSpaces(if (isPs2) start + 5 else start + 4)
            if (at >= count || data[at] != '='.code.toByte()) continue
            at = skipSpaces(at + 1)
            val value = at
            while (at < count && data[at] in 0x21..0x7E) at++
            if (at == value) continue
            lines += BootLine(String(data, value, at - value, Charsets.ISO_8859_1), isPs2)
            i = at
        }
        return lines
    }

    private fun isWordLetter(code: Int): Boolean = code == '_'.code || Character.isLetterOrDigit(code)

    private fun cleanBootPath(value: String): String =
        value.trim('"', '\u0000').substringAfter(':').substringBefore(';').split('/', '\\').filter { it.isNotEmpty() }.joinToString("/")
}
