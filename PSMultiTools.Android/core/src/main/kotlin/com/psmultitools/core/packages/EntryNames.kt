// Ported from LibOrbisPkg, a library for reading and writing PS4 packages, and from LibProsperoPkg, a library for building and inspecting PS5 packages.
// LibOrbisPkg: Copyright (C) maxton and contributors. License: GNU Lesser General Public License, version 3
// LibProsperoPkg: Copyright (C) 2026 SvenGDK. License: GNU General Public License, version 3
package com.psmultitools.core.packages

/** Names of the files in the container of PS4 and PS5 packages. Most packages have a table with the names, the others only have the number of a file. */
internal object EntryNames {
    const val DIGESTS = 0x0001L
    const val ENTRY_KEYS = 0x0010L
    const val IMAGE_KEY = 0x0020L
    const val NAMES = 0x0200L
    const val LICENSE_DAT = 0x0400L
    const val IMAGE_DIGESTS = 0x040AL
    const val PARAM_SFO = 0x1000L
    const val PARAM_JSON = 0x2000L

    private val shared = mapOf(
        DIGESTS to ".digests", ENTRY_KEYS to ".entry_keys", IMAGE_KEY to ".image_key", 0x0080L to ".general_digests", 0x0100L to ".metas", NAMES to ".entry_names",
        LICENSE_DAT to "license.dat", 0x0401L to "license.info", 0x0402L to "nptitle.dat", 0x0403L to "npbind.dat", 0x0404L to "selfinfo.dat", 0x0406L to "imageinfo.dat",
        0x0407L to "target-deltainfo.dat", 0x0408L to "origin-deltainfo.dat", 0x0409L to "psreserved.dat",
        PARAM_SFO to "param.sfo", 0x1001L to "playgo-chunk.dat", 0x1002L to "playgo-chunk.sha", 0x1003L to "playgo-manifest.xml", 0x1004L to "pronunciation.xml", 0x1005L to "pronunciation.sig",
        0x1006L to "pic1.png", 0x1007L to "pubtoolinfo.dat", 0x1008L to "app/playgo-chunk.dat", 0x1009L to "app/playgo-chunk.sha", 0x100AL to "app/playgo-manifest.xml",
        0x100BL to "shareparam.json", 0x100CL to "shareoverlayimage.png", 0x100DL to "save_data.png", 0x100EL to "shareprivacyguardimage.png",
        0x1200L to "icon0.png", 0x1220L to "pic0.png", 0x1240L to "snd0.at9", 0x1260L to "changeinfo/changeinfo.xml", 0x1280L to "icon0.dds", 0x12A0L to "pic0.dds", 0x12C0L to "pic1.dds",
    )

    private val onlyPs5 = mapOf(
        IMAGE_DIGESTS to "imagedigs.dat", PARAM_JSON to "param.json", 0x2010L to "playgo-hash-table.dat", 0x2011L to "playgo-ficm.dat",
        0x2020L to "uds/npbind.dat", 0x2021L to "trophy2/npbind.dat", 0x2040L to "pic2.png", 0x2060L to "pic2.dds",
    )

    /** Name of a file of a PS4 package, or null for an unknown number. */
    fun ofPs4(id: Long): String? = shared[id] ?: numbered(id)

    /** Name of a file of a PS5 package, or null for an unknown number. */
    fun ofPs5(id: Long): String? = onlyPs5[id] ?: shared[id] ?: when (id) {
        in 0x2041..0x205F -> "pic2_${two(id - 0x2041)}.png"
        in 0x2061..0x207F -> "pic2_${two(id - 0x2061)}.dds"
        in 0x1480..0x149F -> "trophy2/trophy${two(id - 0x1480)}.ucp"
        in 0x14A0..0x14BF -> "uds/uds${two(id - 0x14A0)}.ucp"
        else -> numbered(id)
    }

    /** Files that exist for several languages, trophy sets or keyboard layouts have numbers one after the other. */
    private fun numbered(id: Long): String? = when (id) {
        in 0x1201..0x121F -> "icon0_${two(id - 0x1201)}.png"
        in 0x1241..0x125F -> "pic1_${two(id - 0x1241)}.png"
        in 0x1261..0x127F -> "changeinfo/changeinfo_${two(id - 0x1261)}.xml"
        in 0x1281..0x129F -> "icon0_${two(id - 0x1281)}.dds"
        in 0x12C1..0x12DF -> "pic1_${two(id - 0x12C1)}.dds"
        in 0x1400..0x1463 -> "trophy/trophy${two(id - 0x1400)}.trp"
        in 0x1600..0x1609 -> "keymap_rp/0${two(id - 0x1600 + 1)}.png"
        in 0x1610..0x17F9 -> if (id and 15 < 10) "keymap_rp/${two((id - 0x1610) shr 4)}/0${two((id and 15) + 1)}.png" else null
        else -> null
    }

    private fun two(number: Long): String = number.toString().padStart(2, '0')
}
