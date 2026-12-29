package com.psmultitools.core.files

import com.psmultitools.core.json.JsonGroup
import com.psmultitools.core.json.JsonRules
import com.psmultitools.core.text.mark

/** The groups of a library. The names are English, show them with t(group). */
internal object BackupGroups {
    val GAMES = mark("Games")
    val UPDATES = mark("Updates")
    val ADD_ONS = mark("Add-ons")
    val APPS = mark("Apps")
    val HOMEBREW = mark("Homebrew")
    val PS1_CLASSICS = mark("PS1 classics")
    val VIDEOS = mark("Videos")
    val THEMES = mark("Themes")
    val OTHERS = mark("Others")
    const val MOBILE = "PlayStation Mobile"

    /** Content types of PS Vita packages. */
    private const val THEME_TYPE = 0x1FL
    private const val MOBILE_TYPE = 0x18L
    private const val MOBILE_UNITY_TYPE = 0x1DL

    /** PS3 programs that are no games: players, services and PlayStation Home. */
    private val ps3Apps = setOf("AM", "AP", "AS", "AT", "AV", "BV", "HM", "WT")

    fun ofPs3(category: String, isUpdate: Boolean = false): String = if (isUpdate) UPDATES else if (category in ps3Apps) APPS else GAMES

    /**
     * @param isPs1 True when the game is a PS1 disc in a PBP file.
     * @param isPackage Add-ons from the store have the same category as programs on a Memory Stick.
     */
    fun ofPsp(category: String, isPs1: Boolean = false, isPackage: Boolean = false): String = when {
        isPs1 -> PS1_CLASSICS
        category == "UG" || category == "EG" -> GAMES
        category == "ME" || category == "1P" -> PS1_CLASSICS
        category == "PG" -> UPDATES
        category == "MG" || category == "MA" -> if (isPackage) ADD_ONS else HOMEBREW
        category == "UV" || category == "UA" -> VIDEOS
        else -> OTHERS
    }

    fun ofVita(category: String, contentType: Long = 0): String = when {
        contentType == THEME_TYPE -> THEMES
        contentType == MOBILE_TYPE || contentType == MOBILE_UNITY_TYPE -> MOBILE
        category == "gd" -> GAMES
        category == "gp" -> UPDATES
        category == "ac" -> ADD_ONS
        else -> OTHERS
    }

    fun ofPs4(category: String): String = when (category) {
        "gd", "gdO" -> GAMES
        "gp" -> UPDATES
        "ac" -> ADD_ONS
        else -> OTHERS
    }

    /** An extracted application of the PS5. */
    fun ofPs5(param: JsonGroup, contentId: String, titleId: String): String {
        val category = param.number("applicationCategoryType") ?: 0
        if (category != 0L || titleId.startsWith("NPXS", ignoreCase = true)) return APPS
        // Homebrew has no real content ID, or an SDK version of zero and no address for updates. Repacked games can have a zero as well, but they keep the address.
        val sdk = param.text("sdkVersion")
        val hasNoSdk = sdk.isNotEmpty() && JsonRules.firmwareText(sdk).isEmpty()
        return if (isHomebrew(contentId) || (hasNoSdk && param.text("versionFileUri").isBlank())) HOMEBREW else GAMES
    }

    /** A package of the PS5 with the English name of its type. */
    fun ofPs5(type: String, contentId: String): String = when {
        type == "Update" -> UPDATES
        type == "Add-on" -> ADD_ONS
        type.isNotEmpty() && type != "Game" -> APPS
        isHomebrew(contentId) -> HOMEBREW
        else -> GAMES
    }

    private fun isHomebrew(contentId: String): Boolean = contentId.isBlank() || contentId.startsWith("IV", ignoreCase = true)
}
