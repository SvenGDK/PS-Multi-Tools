package com.psmultitools.app.tools.media

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledIconButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.material3.IconToggleButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.psmultitools.app.theme.*
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.IconAction
import com.psmultitools.app.ui.IconPlate
import com.psmultitools.app.ui.Notice
import com.psmultitools.app.ui.Text
import com.psmultitools.core.text.t

private val SkipBack get() = AppIcons.draw("SkipBack", "M19 20 9 12l10-8v16ZM5 19V5")
private val SkipForward get() = AppIcons.draw("SkipForward", "M5 4l10 8-10 8V4ZM19 5v14")

/** The sound that is open, with its picture, its place and all buttons. */
@Composable
internal fun PlayerCard(player: Player, modifier: Modifier = Modifier, onPrevious: (() -> Unit)? = null, onNext: (() -> Unit)? = null, hasList: Boolean = false, onRepeat: (Boolean) -> Unit = {}, actions: @Composable RowScope.() -> Unit = {}) = AppCard(modifier, spacing = 10.dp) {
    val item = player.item ?: return@AppCard
    Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
        IconPlate(AppIcons.FileMusic, palette.accentText, palette.accentSoft, 44.dp)
        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
            Text(item.name, style = MaterialTheme.typography.titleMedium, color = palette.fg, maxLines = 2, overflow = TextOverflow.Ellipsis)
            val info = player.info
            if (info != null) Hint(info.toString(), maxLines = 3)
        }
        actions()
    }
    val error = player.error
    if (error != null) {
        Notice(error, AppIcons.CircleExclamationPoint, palette.bad, palette.badSoft)
    }
    Timeline(player, if (player.wave == null) 32.dp else 52.dp)
    PlayerButtons(player, onPrevious, onNext, hasList, onRepeat = onRepeat)
}

/** Repeat, previous, play and next. The order is the same for all languages, like on every other player. */
@Composable
internal fun PlayerButtons(player: Player, onPrevious: (() -> Unit)? = null, onNext: (() -> Unit)? = null, hasList: Boolean = false, modifier: Modifier = Modifier, onRepeat: (Boolean) -> Unit = {}) =
    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
        Row(modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) {
            RepeatButton(player, onRepeat)
            if (hasList) IconAction(SkipBack, t("Previous file"), enabled = onPrevious != null, tint = palette.fg) { onPrevious?.invoke() }
            PlayButton(player)
            if (hasList) IconAction(SkipForward, t("Next file"), enabled = onNext != null, tint = palette.fg) { onNext?.invoke() }
            // Keeps the play button in the middle.
            Spacer(Modifier.size(48.dp))
        }
    }

@Composable
internal fun PlayButton(player: Player, size: Dp = 56.dp) = FilledIconButton(
    player::toggle,
    Modifier.size(size),
    colors = IconButtonDefaults.filledIconButtonColors(palette.accent, palette.fgOnAccent),
) { Icon(if (player.isPlaying) AppIcons.Pause else AppIcons.Play, if (player.isPlaying) t("Pause") else t("Play"), Modifier.size(24.dp)) }

@Composable
internal fun RepeatButton(player: Player, onRepeat: (Boolean) -> Unit = {}) = IconToggleButton(player.repeats, { player.repeat(it); onRepeat(it) }, Modifier.size(48.dp)) {
    val isOn = player.repeats
    Box(Modifier.size(38.dp).background(if (isOn) palette.accent else Color.Transparent, CircleShape), Alignment.Center) {
        Icon(AppIcons.Repeat, t("Repeat"), Modifier.size(20.dp), if (isOn) palette.fgOnAccent else palette.fgDim)
    }
}

/** The place in the sound. A tap or a finger that moves changes it. Time runs from left to right in every language. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun Timeline(player: Player, height: Dp, modifier: Modifier = Modifier) = CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
    val duration = player.duration
    val state = remember { SliderState() }
    // While the finger moves, the bar follows it and not the sound.
    var isMoving by remember { mutableStateOf(false) }
    LaunchedEffect(duration) { snapshotFlow { player.position }.collect { if (!isMoving) state.value = if (duration > 0) it.toFloat() / duration else 0f } }
    val shown = if (isMoving) (state.value * duration).toLong() else player.position
    val text = clockText(shown, duration)
    val name = t("Position")
    Column(modifier, Arrangement.spacedBy(2.dp)) {
        Slider(
            state = state,
            onValueChange = {
                isMoving = true
                state.value = it
            },
            modifier = Modifier.fillMaxWidth().semantics {
                contentDescription = name
                stateDescription = text
            },
            enabled = duration > 0,
            onValueChangeFinished = {
                player.seek((state.value * duration).toLong())
                isMoving = false
            },
            thumb = { Box(Modifier.size(4.dp, height).background(if (duration > 0) palette.accent else palette.fgDisabled, CircleShape)) },
            track = { TimelineTrack(player, it, height) },
        )
        Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween) {
            TimeText(text)
            if (duration > 0) TimeText(clockText(duration, duration))
        }
    }
}

/** All digits have the same width, so the text does not shake while the sound plays. */
@Composable
private fun TimeText(text: String) = Text(text, style = MaterialTheme.typography.labelMedium.copy(fontFeatureSettings = "tnum"), color = palette.fgDim)

/** The loudness of the sound as bars, or a line when it is not known. The repeated part has its own background. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun TimelineTrack(player: Player, state: SliderState, height: Dp) {
    val played = palette.accent
    val rest = if (palette.isDark) palette.fgDisabled else palette.lineStrong
    val wave = player.wave
    val info = player.info
    val loop = info?.loop?.takeIf { player.repeats && it.first in 0..it.last && it.last < info.samples }
    Canvas(Modifier.fillMaxWidth().height(height)) {
        val place = state.coercedValueAsFraction * size.width
        if (loop != null) {
            val start = size.width * loop.first / info.samples
            drawRoundRect(played.copy(alpha = 0.16f), Offset(start, 0f), Size(maxOf(2f, size.width * (loop.last + 1) / info.samples - start), size.height), CornerRadius(4.dp.toPx()))
        }
        if (wave == null) {
            val thickness = 4.dp.toPx()
            val top = (size.height - thickness) / 2
            drawRoundRect(rest, Offset(0f, top), Size(size.width, thickness), CornerRadius(thickness))
            if (place > 0) drawRoundRect(played, Offset(0f, top), Size(place, thickness), CornerRadius(thickness))
            return@Canvas
        }
        val width = 3.dp.toPx()
        val count = (size.width / 5.dp.toPx()).toInt().coerceIn(1, wave.size)
        val step = size.width / count
        for (bar in 0 until count) {
            // Narrow pages have fewer bars than values. The loudest one counts.
            var value = 0f
            for (i in bar * wave.size / count until (bar + 1) * wave.size / count) value = maxOf(value, wave[i])
            val length = maxOf(width, value * (size.height - 8.dp.toPx()))
            val x = bar * step + (step - width) / 2
            drawRoundRect(if (x + width / 2 <= place) played else rest, Offset(x, (size.height - length) / 2), Size(width, length), CornerRadius(width))
        }
    }
}
