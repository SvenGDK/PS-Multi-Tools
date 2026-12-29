// Ported from LibOrbisPkg, Copyright (c) 2018-2020 Maxton. License: LGPL-3.0
// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GPL-3.0
package com.psmultitools.core.extract

/** The names of the metadata files that packages store with a number only. */
internal object EntryNames {
    private val PS4: Map<Long, String> by lazy { HashMap<Long, String>().apply { addShared(this) } }
    private val PS5: Map<Long, String> by lazy { HashMap<Long, String>().apply { addShared(this); addPs5(this) } }

    /** Null when the number is not known. */
    fun ofPs4(id: Long): String? = PS4[id]

    /** Null when the number is not known. */
    fun ofPs5(id: Long): String? = PS5[id]

    private fun addShared(names: MutableMap<Long, String>) {
        names[0x1] = ".digests"
        names[0x10] = ".entry_keys"
        names[0x20] = ".image_key"
        names[0x80] = ".general_digests"
        names[0x100] = ".metas"
        names[0x200] = ".entry_names"
        addRow(names, 0x400, "license.dat", "license.info", "nptitle.dat", "npbind.dat", "selfinfo.dat", null, "imageinfo.dat", "target-deltainfo.dat", "origin-deltainfo.dat", "psreserved.dat")
        addRow(
            names, 0x1000, "param.sfo", "playgo-chunk.dat", "playgo-chunk.sha", "playgo-manifest.xml", "pronunciation.xml", "pronunciation.sig", "pic1.png", "pubtoolinfo.dat",
            "app/playgo-chunk.dat", "app/playgo-chunk.sha", "app/playgo-manifest.xml", "shareparam.json", "shareoverlayimage.png", "save_data.png", "shareprivacyguardimage.png",
        )
        addLanguages(names, 0x1200, "icon0", ".png")
        names[0x1220] = "pic0.png"
        names[0x1240] = "snd0.at9"
        for (i in 0 until LANGUAGES) names[0x1241L + i] = "pic1_${two(i)}.png"
        addLanguages(names, 0x1260, "changeinfo/changeinfo", ".xml")
        addLanguages(names, 0x1280, "icon0", ".dds")
        names[0x12A0] = "pic0.dds"
        addLanguages(names, 0x12C0, "pic1", ".dds")
        for (i in 0 until 100) names[0x1400L + i] = "trophy/trophy${two(i)}.trp"
        for (i in 0 until 10) names[0x1600L + i] = "keymap_rp/0${two(i + 1)}.png"
        for (language in 0 until LANGUAGES) for (i in 0 until 10) names[0x1610L + language * 16 + i] = "keymap_rp/${two(language)}/0${two(i + 1)}.png"
    }

    private fun addPs5(names: MutableMap<Long, String>) {
        names[0x40A] = "imagedigs.dat"
        for (i in 0 until 32) {
            names[0x1480L + i] = "trophy2/trophy${two(i)}.ucp"
            names[0x14A0L + i] = "uds/uds${two(i)}.ucp"
        }
        names[0x2000] = "param.json"
        addRow(names, 0x2010, "playgo-hash-table.dat", "playgo-ficm.dat")
        addRow(names, 0x2020, "uds/npbind.dat", "trophy2/npbind.dat")
        addLanguages(names, 0x2040, "pic2", ".png")
        addLanguages(names, 0x2060, "pic2", ".dds")
    }

    private fun addRow(names: MutableMap<Long, String>, first: Long, vararg row: String?) {
        for ((i, name) in row.withIndex()) if (name != null) names[first + i] = name
    }

    /** A file for all languages, and behind it one for each language. */
    private fun addLanguages(names: MutableMap<Long, String>, first: Long, name: String, extension: String) {
        names[first] = name + extension
        for (i in 0 until LANGUAGES) names[first + 1 + i] = "${name}_${two(i)}$extension"
    }

    private fun two(number: Int): String = number.toString().padStart(2, '0')

    private const val LANGUAGES = 31
}
