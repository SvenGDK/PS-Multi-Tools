package com.psmultitools.app.shell

import android.content.res.Configuration
import android.content.res.Resources
import android.graphics.Color
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.enableEdgeToEdge
import com.psmultitools.app.AppHost

/**
 * Draws the app behind the bars of the system and gives them dark icons on bright themes. The theme of the app decides, not the one of the system.
 * The window calls this once at its start and after every change of the theme. The system itself repeats the first call after a change of its own settings.
 */
fun ComponentActivity.styleSystemBars() = enableEdgeToEdge(
    SystemBarStyle.auto(Color.TRANSPARENT, Color.TRANSPARENT, ::isDark),
    SystemBarStyle.auto(Color.argb(0xE6, 0xFF, 0xFF, 0xFF), Color.argb(0x80, 0x1B, 0x1B, 0x1B), ::isDark),
)

private fun isDark(resources: Resources): Boolean =
    AppHost.settings.current.theme.palette(resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES).isDark
