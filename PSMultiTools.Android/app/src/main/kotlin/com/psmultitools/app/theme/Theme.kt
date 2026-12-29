package com.psmultitools.app.theme

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Shapes
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.psmultitools.app.tools.ToolGroup
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t

/** Colors of a theme. bg = surfaces, line = borders, fg = text, tint = icon colors by tool group. The names are the ones of the desktop program. */
@Immutable
class Palette(
    val isDark: Boolean,
    val bgApp: Color,
    val bgAppEnd: Color,
    val bgSide: Color,
    val bgCard: Color,
    val bgCardHover: Color,
    val bgSunken: Color,
    val bgControl: Color,
    val bgControlHover: Color,
    val bgControlPressed: Color,
    val bgPopup: Color,
    val bgPopupHover: Color,
    val bgScrim: Color,
    val line: Color,
    val lineStrong: Color,
    val fg: Color,
    val fgDim: Color,
    val fgMuted: Color,
    val fgDisabled: Color,
    val accent: Color,
    val accentHover: Color,
    val accentPressed: Color,
    val accentText: Color,
    val accentSoft: Color,
    val accentSelection: Color,
    val fgOnAccent: Color,
    val ok: Color,
    val warn: Color,
    val bad: Color,
    val okSoft: Color,
    val warnSoft: Color,
    val badSoft: Color,
    val plate: Color,
    val plateEnd: Color,
    val tintBlue: Color,
    val tintBlueSoft: Color,
    val tintViolet: Color,
    val tintVioletSoft: Color,
    val tintTeal: Color,
    val tintTealSoft: Color,
    val tintAmber: Color,
    val tintAmberSoft: Color,
    val tintRose: Color,
    val tintRoseSoft: Color,
) {
    val background: Brush = Brush.linearGradient(listOf(bgApp, bgAppEnd))

    /** One color for the bars of the system and for places that need a solid color. */
    val solid: Color = if (bgApp == bgAppEnd) bgApp else Color(0xFF0B1A35)

    val plateBrush: Brush = Brush.verticalGradient(listOf(plate, plateEnd))

    fun tint(group: ToolGroup): Color = when (group) {
        ToolGroup.Editors -> tintViolet
        ToolGroup.Connection -> tintTeal
        ToolGroup.DiscImages, ToolGroup.Drives -> tintAmber
        ToolGroup.Sound -> tintRose
        else -> tintBlue
    }

    fun tintSoft(group: ToolGroup): Color = when (group) {
        ToolGroup.Editors -> tintVioletSoft
        ToolGroup.Connection -> tintTealSoft
        ToolGroup.DiscImages, ToolGroup.Drives -> tintAmberSoft
        ToolGroup.Sound -> tintRoseSoft
        else -> tintBlueSoft
    }

    /** The colors for the standard controls of Material Design. */
    fun toColorScheme(): ColorScheme {
        val card = bgCard.compositeOver(solid)
        val control = bgControl.compositeOver(solid)
        val base = if (isDark) darkColorScheme() else lightColorScheme()
        return base.copy(
            primary = accent,
            onPrimary = fgOnAccent,
            primaryContainer = accentSoft.compositeOver(card),
            onPrimaryContainer = accentText,
            inversePrimary = accentText,
            secondary = accentText,
            onSecondary = if (isDark) solid else fgOnAccent,
            secondaryContainer = accentSoft.compositeOver(card),
            onSecondaryContainer = accentText,
            tertiary = tintTeal,
            onTertiary = solid,
            tertiaryContainer = tintTealSoft.compositeOver(card),
            onTertiaryContainer = tintTeal,
            background = solid,
            onBackground = fg,
            surface = solid,
            onSurface = fg,
            surfaceVariant = control,
            onSurfaceVariant = fgDim,
            surfaceTint = Color.Transparent,
            inverseSurface = if (isDark) fg else Color(0xFF1D2A43),
            inverseOnSurface = if (isDark) solid else Color(0xFFE8EEF8),
            error = bad,
            onError = if (isDark) solid else fgOnAccent,
            errorContainer = badSoft.compositeOver(card),
            onErrorContainer = bad,
            outline = lineStrong,
            outlineVariant = line,
            scrim = bgScrim,
            surfaceBright = control,
            surfaceDim = solid,
            surfaceContainerLowest = bgSunken.compositeOver(solid),
            surfaceContainerLow = bgPopup,
            surfaceContainer = card,
            surfaceContainerHigh = bgPopup,
            surfaceContainerHighest = control,
        )
    }
}

/** The themes to choose from. */
enum class ThemeChoice(private val text: String, private val help: String) {
    Automatic(mark("Automatic"), mark("Midnight or Light, like the system")),
    Midnight(mark("Midnight"), mark("Dark navy with blue tiles")),
    Graphite(mark("Graphite"), mark("Neutral gray, tool icons colored by group")),
    DeepBlue(mark("Deep blue"), mark("Blue gradient behind translucent cards")),
    Light(mark("Light"), mark("Bright surfaces for daylight")),
    ;

    val label: String get() = t(text)

    val description: String get() = t(help)

    fun palette(isSystemDark: Boolean): Palette = when (this) {
        Automatic -> if (isSystemDark) Palettes.Midnight else Palettes.Light
        Midnight -> Palettes.Midnight
        Graphite -> Palettes.Graphite
        DeepBlue -> Palettes.DeepBlue
        Light -> Palettes.Light
    }
}

private val LocalPalette = staticCompositionLocalOf { Palettes.Midnight }

/** The colors of the current theme. */
val palette: Palette
    @Composable
    @ReadOnlyComposable
    get() = LocalPalette.current

private val shapes = Shapes(
    extraSmall = RoundedCornerShape(8.dp),
    small = RoundedCornerShape(10.dp),
    medium = RoundedCornerShape(14.dp),
    large = RoundedCornerShape(18.dp),
    extraLarge = RoundedCornerShape(24.dp),
)

private val typography = Typography().run {
    copy(
        headlineMedium = headlineMedium.copy(fontSize = 26.sp, lineHeight = 32.sp, fontWeight = FontWeight.Bold),
        headlineSmall = headlineSmall.copy(fontSize = 22.sp, lineHeight = 28.sp, fontWeight = FontWeight.Bold),
        titleLarge = titleLarge.copy(fontSize = 20.sp, lineHeight = 26.sp, fontWeight = FontWeight.SemiBold),
        titleMedium = titleMedium.copy(fontSize = 16.sp, lineHeight = 22.sp, fontWeight = FontWeight.SemiBold, letterSpacing = 0.sp),
        titleSmall = titleSmall.copy(fontWeight = FontWeight.SemiBold, letterSpacing = 0.sp),
        bodyLarge = bodyLarge.copy(letterSpacing = 0.sp),
        bodyMedium = bodyMedium.copy(letterSpacing = 0.sp),
        bodySmall = bodySmall.copy(fontSize = 13.sp, lineHeight = 18.sp, letterSpacing = 0.sp),
        labelLarge = labelLarge.copy(fontWeight = FontWeight.SemiBold, letterSpacing = 0.sp),
        labelMedium = labelMedium.copy(letterSpacing = 0.sp),
        labelSmall = labelSmall.copy(letterSpacing = 0.sp),
    )
}

@Composable
fun AppTheme(theme: ThemeChoice, content: @Composable () -> Unit) {
    val palette = theme.palette(isSystemInDarkTheme())
    val colors = remember(palette) { palette.toColorScheme() }
    // Without the color of the content, the marks of a press and of the keyboard focus are black in every theme.
    CompositionLocalProvider(LocalPalette provides palette, LocalContentColor provides palette.fg) {
        MaterialTheme(colors, shapes = shapes, typography = typography, content = content)
    }
}
