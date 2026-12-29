package com.psmultitools.core.library

import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t

/** Turns the version numbers and categories of PS4, PSP and PS Vita into readable texts. */
object TitleTexts {
    /** "01.09" becomes "1.09", "03.6000" and "02.600" become "3.60" and "2.60". */
    fun version(version: String): String {
        val text = version.trim()
        val parts = text.split('.')
        val major = parts[0].takeIf { it.isNotEmpty() && it.all(::isDigit) }?.toIntOrNull()
        if (parts.size != 2 || major == null || !parts[1].all(::isDigit)) return text
        val minor = if (parts[1].length > 2 && parts[1].drop(2).all { it == '0' }) parts[1].take(2) else parts[1]
        return "$major.$minor"
    }

    /** Region by the first letters of a content ID such as EP0001-CUSA00001_00-... It is English, show it with t(region). "" when they say nothing. */
    fun contentIdRegion(contentId: String): String = when (contentId.take(2)) {
        "IV" -> mark("Homebrew")
        "UP" -> "USA"
        "EP" -> mark("Europe")
        "JP" -> mark("Japan")
        "HP", "AP" -> mark("Asia")
        "KP" -> mark("Korea")
        "IP" -> mark("International")
        else -> ""
    }

    /** CATEGORY of a PS4 application or package. */
    fun ps4Category(category: String): String = when (category) {
        "ac" -> t("Add-on")
        "bd" -> t("Blu-ray disc")
        "gc" -> t("Game content")
        "gd" -> t("Game")
        "gda" -> t("System app")
        "gdc" -> t("Large app")
        "gdd" -> t("Background app")
        "gde" -> t("Mini app or video service")
        "gdk" -> t("Video service, web app")
        "gdl" -> t("PS Cloud beta app")
        "gdO" -> t("PS2 classic")
        "gp" -> t("Update")
        "gpc" -> t("Update of a large app")
        "gpd" -> t("Update of a background app")
        "gpe" -> t("Update of a mini app")
        "gpk" -> t("Update of a web app")
        "gpl" -> t("Update of a PS Cloud beta app")
        "la" -> t("LiveArea")
        "sd" -> t("Save data")
        else -> unknown(category)
    }

    /** CATEGORY of a PSP game. */
    fun pspCategory(category: String): String = when (category) {
        "UG" -> t("Disc game")
        "PG" -> t("Game update")
        "EG" -> t("Game from the PlayStation Store")
        "MG" -> t("Add-on")
        "MA" -> t("App")
        "ME", "1P" -> t("PS1 classic")
        "MS" -> t("Save data")
        "UV" -> t("UMD video")
        "UA" -> t("UMD audio")
        else -> unknown(category)
    }

    /** CATEGORY of a PS Vita application. */
    fun vitaCategory(category: String): String = when (category) {
        "ac" -> t("Add-on")
        "gc" -> t("Game content")
        "gd" -> t("Game")
        "gda", "gdb" -> t("System app")
        "gdc" -> t("Large app")
        "gdd" -> t("Background app")
        "gp" -> t("Update")
        "gpc" -> t("Update of a large app")
        "gpd" -> t("Update of a background app")
        "sd" -> t("Save data")
        else -> unknown(category)
    }

    private fun unknown(category: String): String = if (category.isEmpty()) "" else t("Unknown ({0})", category)

    private fun isDigit(c: Char): Boolean = c in '0'..'9'
}
