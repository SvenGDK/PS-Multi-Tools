package com.psmultitools.core.files

import com.psmultitools.core.io.FileNames
import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.Charset

/** A file of a CUE sheet as the renaming needs it. Files in other folders keep their names. */
internal class SheetEntry(val name: String, val track: Int, val isInFolder: Boolean)

/** A CUE sheet with the names of its files, in their order. */
internal class Sheet(val files: List<SheetEntry>, val trackCount: Int, val hasData: Boolean = true)

/** Knows which files belong together and how their names are built. */
internal object RenameFiles {
    /** Files next to a disc image that are found by its name. */
    private val companionExtensions = setOf(
        ".jpg", ".jpeg", ".png", ".webp", ".key", ".dkey", ".ird", ".sbi", ".cu2", ".toc", ".lsd", ".sub", ".ccd", ".img", ".mds", ".md5", ".sha1", ".sfv", ".txt", ".nfo", ".xml",
    )

    private val splitPart = Regex("(_([0-9]{1,3}|sc)\\.pkg|\\.iso\\.[0-9]{1,3})$", RegexOption.IGNORE_CASE)
    private val fileLine = Regex("(\\uFEFF?[ \\t]*FILE[ \\t]+)(\"[^\"\\r]*\"|[^$BLANKS]+)([ \\t]+[A-Za-z0-9_]+[ \\t]*\\r?)", RegexOption.IGNORE_CASE)

    /** The name of a split file without its number, for example "Game" of "Game_0.pkg" and "Game.iso.0". Null for other names. */
    fun stemOfPart(name: String): String? = splitPart.find(name)?.let { name.substring(0, it.range.first) }

    /** The files of a split package or image that [name] is a part of. Empty when it stands alone: "Update_2.pkg" without "Update_0.pkg" is a normal file. */
    fun partsOf(name: String, names: List<String>): List<String> {
        val stem = stemOfPart(name) ?: return emptyList()
        val isPackage = isPackage(name)
        val parts = names.filter { stemOfPart(it).equals(stem, ignoreCase = true) && isPackage(it) == isPackage }.sortedBy { it.uppercase() }
        return if (!isPackage || (parts.size > 1 && parts.any { it.endsWith("_0.pkg", ignoreCase = true) })) parts else emptyList()
    }

    /** Covers, keys and similar files with the same name: "Game.jpg" and "Game.iso.jpg". */
    fun companionsOf(name: String, stem: String, names: List<String>): List<String> = names.filter { other ->
        val rest = FileNames.stem(other)
        !other.equals(name, ignoreCase = true) && FileNames.extension(other) in companionExtensions && (rest.equals(stem, ignoreCase = true) || rest.equals(name, ignoreCase = true))
    }

    /** New name of a file that belongs to an entry: the stem is replaced, everything behind it stays. */
    fun newNameFor(name: String, oldStem: String, newStem: String): String =
        if (name.startsWith(oldStem, ignoreCase = true)) newStem + name.substring(oldStem.length) else newStem + FileNames.split(name).second

    /** New names of the track files of a sheet, as Redump names them. Null for a file that keeps its name. */
    fun trackNames(sheet: Sheet, newStem: String): List<String?> = sheet.files.map { file ->
        if (!file.isInFolder) return@map null
        val number = if (sheet.files.size == 1) "" else " (Track ${file.track.toString().padStart(if (sheet.trackCount > 9) 2 else 1, '0')})"
        newStem + number + FileNames.split(file.name).second
    }

    /** Replaces the file names in a sheet. All other bytes stay as they are, also in old code pages. */
    fun replaceNames(data: ByteArray, sheet: Sheet, names: List<String?>): ByteArray {
        val charset = charsetOf(data)
        val lines = String(data, charset).split('\n').toMutableList()
        val found = lines.indices.filter { fileLine.matches(lines[it]) }
        // A sheet can name the same file in several lines. Then the names tell which one is meant.
        val isInOrder = found.size == names.size
        for ((place, line) in found.withIndex()) {
            val (start, old, end) = fileLine.matchEntire(lines[line])!!.destructured
            val name = old.trim('"').substringAfterLast('/').substringAfterLast('\\')
            val index = if (isInOrder) place else sheet.files.indexOfFirst { it.name.equals(name, ignoreCase = true) }
            lines[line] = "$start\"${names.getOrNull(index) ?: continue}\"$end"
        }
        val text = lines.joinToString("\n")
        // New names may contain letters that the old code page of the sheet does not have.
        return text.toByteArray(if (charset == Charsets.ISO_8859_1 && text.any { it > '\u00FF' }) Charsets.UTF_8 else charset)
    }

    fun isPackage(name: String): Boolean = name.endsWith(".pkg", ignoreCase = true)

    private fun charsetOf(data: ByteArray): Charset {
        fun startsWith(first: Int, second: Int) = data.size > 1 && data[0] == first.toByte() && data[1] == second.toByte()
        if (startsWith(0xFF, 0xFE)) return Charsets.UTF_16LE
        if (startsWith(0xFE, 0xFF)) return Charsets.UTF_16BE
        return try {
            Charsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(data))
            Charsets.UTF_8
        } catch (_: CharacterCodingException) {
            // Every byte is one letter there, so nothing gets lost.
            Charsets.ISO_8859_1
        }
    }
}
