package com.psmultitools.app.tools

import androidx.annotation.DrawableRes
import com.psmultitools.app.R
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t

/** Names and picture of a console. */
class ConsoleInfo private constructor(val id: ConsoleId, val name: String, val fullName: String, private val text: String, @get:DrawableRes val picture: Int) {
    val description: String get() = t(text)

    companion object {
        val all = listOf(
            ConsoleInfo(ConsoleId.PS5, "PS5", "PlayStation 5", mark("Backups, packages, payloads and console tools"), R.drawable.console_ps5),
            ConsoleInfo(ConsoleId.PS4, "PS4", "PlayStation 4", mark("Packages, payloads and homebrew"), R.drawable.console_ps4),
            ConsoleInfo(ConsoleId.PS3, "PS3", "PlayStation 3", mark("Backups, ISO and package tools, webMAN MOD"), R.drawable.console_ps3),
            ConsoleInfo(ConsoleId.PS2, "PS2", "PlayStation 2", mark("Backups, disc image tools, memory cards and homebrew"), R.drawable.console_ps2),
            ConsoleInfo(ConsoleId.PS1, "PS1", "PlayStation", mark("Backups, disc image tools and homebrew"), R.drawable.console_ps1),
            ConsoleInfo(ConsoleId.PSP, "PSP", "PlayStation Portable", mark("Backups, CSO and PBP tools, homebrew"), R.drawable.console_psp),
            ConsoleInfo(ConsoleId.Vita, "PS Vita", "PlayStation Vita", mark("Backups, packages and homebrew"), R.drawable.console_psv),
            ConsoleInfo(ConsoleId.PSX, "PSX DVR", "PSX (DESR)", mark("Install games and homebrew on the internal drive"), R.drawable.console_psx),
        )

        fun of(id: ConsoleId): ConsoleInfo = all.first { it.id == id }

        /** The consoles that the app connects to. */
        val connected = listOf(ConsoleId.PS5, ConsoleId.PS4, ConsoleId.PS3)
    }
}
