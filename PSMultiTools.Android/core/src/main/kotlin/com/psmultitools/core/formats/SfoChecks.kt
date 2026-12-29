package com.psmultitools.core.formats

import com.psmultitools.core.text.t

/** Finds values a console will not accept. The file can be saved anyway. */
object SfoChecks {
    private val titleId = Regex("[A-Z]{4}[0-9]{5}")
    private val contentId = Regex("[A-Z]{2}[A-Z0-9]{4}-[A-Z0-9]{9}_[0-9]{2}-[A-Z0-9_]{16}")
    private val longVersion = Regex("""[0-9]{2}\.[0-9]{2}""")
    private val shortVersion = Regex("""[0-9]\.[0-9]{2}""")
    private val ps3Firmware = Regex("""[0-9]{2}\.[0-9]{4}""")
    private val vitaFirmware = Regex("""[0-9]{2}\.[0-9]{3}""")
    private val communicationId = Regex("NPWR[0-9]{5}_[0-9]{2}")

    /** A hint about the value of a key, or null when it looks right. */
    fun check(sfo: SfoFile, key: String): String? {
        val text = (sfo.find(key)?.takeIf { !it.isNumber } ?: return null).text
        if (text.isEmpty()) return if (key in setOf("TITLE", "TITLE_ID", "CATEGORY", "DISC_ID")) t("This value should not be empty.") else null
        return when (key) {
            "TITLE_ID", "DISC_ID" -> if (titleId.matches(text) || text == "MSTKUPDATE") null else t("Expected: four letters and five digits.")
            "CONTENT_ID" -> checkContentId(text, sfo.text("TITLE_ID"))
            "VERSION", "APP_VER", "TARGET_APP_VER" -> if (longVersion.matches(text)) null else t("Expected a format such as 01.00.")
            "DISC_VERSION", "PSP_SYSTEM_VER" -> if (shortVersion.matches(text)) null else t("Expected a format such as 1.00.")
            "PS3_SYSTEM_VER" -> if (ps3Firmware.matches(text)) null else t("Expected a format such as 04.8000.")
            "PSP2_DISP_VER" -> if (vitaFirmware.matches(text)) null else t("Expected a format such as 03.600.")
            "NP_COMMUNICATION_ID" -> if (communicationId.matches(text)) null else t("Expected a format such as NPWR00001_00.")
            else -> null
        }
    }

    private fun checkContentId(text: String, titleId: String): String? = when {
        !contentId.matches(text) && text.length == 36 -> t("Expected a format such as EP0001-ABCD00001_00-0000000000000000.")
        !contentId.matches(text) -> t("A content ID has 36 characters, but this one has {0}.", text.length)
        titleId.length == 9 && text.substring(7, 16) != titleId -> t("The title ID in it is {0}, but the parameter TITLE_ID is {1}.", text.substring(7, 16), titleId)
        else -> null
    }
}
