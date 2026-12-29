package com.psmultitools.core.ps5

import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.u16be
import com.psmultitools.core.io.u32be
import com.psmultitools.core.text.t

/** What a page needs to show a font file. */
object FontSample {
    /** Lines of sample text with their size, for a picture that is [WIDTH] wide. Lines of wide fonts have to be made smaller. */
    val lines = listOf(
        "ABCDEFGHIJKLM" to 72,
        "NOPQRSTUVWXYZ" to 72,
        "abcdefghijklmnopqrstuvwxyz" to 52,
        "0123456789  .,;:!?  ()[]{}  +-*/=  @#$%&" to 40,
        "The quick brown fox jumps over the lazy dog" to 40,
        "ÄÖÜäöüß  ÀÉÈÊÇÑñ  ¿¡" to 40,
    )

    const val WIDTH = 1400

    private const val FAMILY = 1
    private const val WINDOWS = 3
    private const val MACINTOSH = 1
    private const val ENGLISH = 0x409

    /** The name of a TrueType or OpenType font. */
    fun nameOf(file: StorageFile): String = file.open().use { source ->
        try {
            readName(source)
        } catch (error: IndexOutOfBoundsException) {
            throw UserException(t("This file is not a readable font."), error)
        } ?: throw UserException(t("This file is not a readable font."))
    }

    private fun readName(source: RandomSource): String? {
        var start = 0L
        var header = source.readUpTo(0, 16)
        if (header.hasAt(0, "ttcf")) {
            // A collection: the first font is shown.
            start = header.u32be(12)
            header = source.readUpTo(start, 16)
        }
        if (header.u32be(0) != 0x00010000L && !header.hasAt(0, "OTTO") && !header.hasAt(0, "true")) return null
        val list = source.readUpTo(start + 12, header.u16be(4) * 16)
        val place = (0 until list.size / 16).firstOrNull { list.hasAt(it * 16, "name") } ?: return null
        val table = source.readUpTo(list.u32be(place * 16 + 8), minOf(list.u32be(place * 16 + 12), 1L shl 20).toInt())
        val texts = table.u16be(4)
        return (0 until table.u16be(2)).map { 6 + it * 12 }.filter { table.u16be(it + 6) == FAMILY }
            .maxByOrNull { (if (table.u16be(it) == WINDOWS) 2 else 0) + (if (table.u16be(it + 4) == ENGLISH) 1 else 0) }
            ?.let { String(table, texts + table.u16be(it + 10), table.u16be(it + 8), if (table.u16be(it) == MACINTOSH) Charsets.ISO_8859_1 else Charsets.UTF_16BE) }
    }
}
