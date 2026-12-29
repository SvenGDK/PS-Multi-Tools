package com.psmultitools.core.formats

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t

/** A new PARAM.SFO with typical values. */
class SfoPreset internal constructor(private val text: String, val console: ConsoleId, private val build: () -> SfoFile) {
    val name: String get() = t(text)

    fun create(): SfoFile = build()

    override fun toString(): String = text
}

/** Starting points for new files. */
object SfoPresets {
    val all: List<SfoPreset> = listOf(
        SfoPreset(mark("PS4 game or app"), ConsoleId.PS4) { ps4App("gd") },
        SfoPreset(mark("PS4 update"), ConsoleId.PS4) { ps4App("gp") },
        SfoPreset(mark("PS4 add-on"), ConsoleId.PS4) { ps4AddOn() },
        SfoPreset(mark("PS3 HDD game"), ConsoleId.PS3) { ps3Game("HG") },
        SfoPreset(mark("PS3 disc game"), ConsoleId.PS3) { ps3Game("DG") },
        SfoPreset(mark("PS3 game data"), ConsoleId.PS3) { ps3Base("GD") },
        SfoPreset(mark("PSP homebrew"), ConsoleId.PSP) { pspGame("MG", "UCJS10041") },
        SfoPreset(mark("PSP UMD game"), ConsoleId.PSP) { pspDisc() },
        SfoPreset(mark("PS Vita app"), ConsoleId.Vita) { vitaApp() },
    )

    private fun ps4App(category: String): SfoFile = ps4Base(category).apply {
        val isGame = category == "gd"
        set("APP_TYPE", if (isGame) 1 else 0)
        set("APP_VER", if (isGame) "01.00" else "01.01")
        set("ATTRIBUTE", 0)
        set("DOWNLOAD_DATA_SIZE", 0)
        set("PARENTAL_LEVEL", 1)
        set("REMOTE_PLAY_KEY_ASSIGN", 1)
        for (i in 1..7) set("SERVICE_ID_ADDCONT_ADD_$i", "", 20)
        set("SYSTEM_VER", 0)
    }

    private fun ps4AddOn(): SfoFile = ps4Base("ac").apply { set("ATTRIBUTE", 0) }

    private fun ps4Base(category: String): SfoFile = SfoFile().apply {
        set("CATEGORY", category)
        set("CONTENT_ID", "EP0000-CUSA00000_00-0000000000000000")
        set("FORMAT", "obs")
        set("TITLE", t("New title"))
        set("TITLE_ID", "CUSA00000", 12)
        set("VERSION", "01.00")
    }

    private fun ps3Game(category: String): SfoFile = ps3Base(category).apply {
        set("APP_VER", "01.00")
        set("ATTRIBUTE", 0)
        set("BOOTABLE", 1)
        set("PS3_SYSTEM_VER", "01.8000")
        set("RESOLUTION", 0x3F)
        set("SOUND_FORMAT", 0x117)
    }

    private fun ps3Base(category: String): SfoFile = SfoFile().apply {
        set("CATEGORY", category)
        set("PARENTAL_LEVEL", 0)
        set("TITLE", t("New title"))
        set("TITLE_ID", if (category == "DG") "BLES00000" else "NPEB00000")
        set("VERSION", "01.00")
    }

    private fun pspGame(category: String, id: String): SfoFile = SfoFile().apply {
        set("BOOTABLE", 1)
        set("CATEGORY", category)
        set("DISC_ID", id)
        set("DISC_VERSION", "1.00")
        set("PARENTAL_LEVEL", 1)
        set("PSP_SYSTEM_VER", "1.00")
        set("REGION", 0x8000)
        set("TITLE", t("New title"))
    }

    private fun pspDisc(): SfoFile = pspGame("UG", "ULES00000").apply {
        set("DISC_NUMBER", 1)
        set("DISC_TOTAL", 1)
    }

    /** The values that vita-mksfoex of the VitaSDK writes. */
    private fun vitaApp(): SfoFile = SfoFile().apply {
        set("APP_VER", "01.00")
        set("ATTRIBUTE", 0x8000)
        set("ATTRIBUTE2", 0xC)
        set("ATTRIBUTE_MINOR", 0x10)
        set("CATEGORY", "gd")
        set("CONTENT_ID", "", 48)
        set("GC_RO_SIZE", 0)
        set("GC_RW_SIZE", 0)
        set("PARENTAL_LEVEL", 0)
        set("PSP2_DISP_VER", "00.000")
        set("PSP2_SYSTEM_VER", 0)
        set("REGION_DENY", 0)
        set("SAVEDATA_MAX_SIZE", 0x100000)
        set("STITLE", t("New title"))
        set("TITLE", t("New title"))
        set("TITLE_ID", "ABCD00000", 12)
        set("VERSION", "01.00")
    }
}
