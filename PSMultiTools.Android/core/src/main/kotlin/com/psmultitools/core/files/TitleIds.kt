package com.psmultitools.core.files

import com.psmultitools.core.text.mark

/** Every blank that a title can contain, for the inside of [ ] in a pattern. "\s" alone is not the same set on the PC and on Android. */
internal const val BLANKS = "\\s\\u000B\\u0085\\p{Z}"

/** Title IDs of PS1 and PS2 discs, as they stand in file names and lists. */
internal object TitleIds {
    private val anyId = Regex("(?<![A-Z])([A-Z]{4})[_\\- ]?([0-9]{3})\\.?([0-9]{2})(?![0-9])")

    /** Finds an ID in a text: "SLUS_200.62" and "SLUS20062" become "SLUS-20062". Null when there is none. */
    fun normalize(text: String): String? = anyId.find(text.uppercase())?.destructured?.let { (letters, first, last) -> "$letters-$first$last" }

    /** Region of a disc: Europe, US, Japan, Korea, Asia, China, or "" when it is not known. */
    fun regionOf(id: String): String = when (id.take(4).uppercase()) {
        "SLES", "SCES", "SLED", "SCED", "PEPX" -> mark("Europe")
        "SLUS", "SCUS", "PUPX" -> "US"
        "SLPS", "SLPM", "SCPS", "SCPM", "SIPS", "ESPM", "PAPX", "PCPX" -> mark("Japan")
        "SLKA", "SCKA" -> mark("Korea")
        "SLAJ", "SCAJ" -> mark("Asia")
        "SCCS" -> mark("China")
        else -> ""
    }
}
