package com.psmultitools.core.packages

import com.psmultitools.core.text.mark

/** Region of a game from its ids. */
object PackageRegions {
    /**
     * "America", "Europe", "Japan", "Asia", "Korea", "China", "International" or "" when the ids do not tell it. The result is good for t(variable).
     * @param contentId For example EP0001-NPEB00001_00-0000000000000000. Its first letter names the store.
     * @param titleId For example BLES00001. The third letter of disc and store ids names the region.
     */
    fun of(contentId: String, titleId: String): String {
        if (contentId.length == 36 && contentId[1] == 'P') nameOf(contentId[0]).let { if (it.isNotEmpty()) return it }
        if (titleId.length != 9) return ""
        if (titleId.startsWith("PCS")) {
            return when (titleId[3]) {
                'A', 'E' -> mark("America")
                'B', 'F' -> mark("Europe")
                'C', 'G' -> mark("Japan")
                'D', 'H' -> mark("Asia")
                'I' -> mark("International")
                else -> ""
            }
        }
        return if (titleId.take(2) in prefixes) nameOf(titleId[2]) else ""
    }

    private val prefixes = setOf("BL", "BC", "NP", "UL", "UC", "SL", "SC", "MR")

    private fun nameOf(letter: Char): String = when (letter) {
        'U' -> mark("America")
        'E' -> mark("Europe")
        'J' -> mark("Japan")
        'A', 'H' -> mark("Asia")
        'K' -> mark("Korea")
        'C' -> mark("China")
        'I' -> mark("International")
        else -> ""
    }
}
