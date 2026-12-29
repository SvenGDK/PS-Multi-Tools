package com.psmultitools.app.ui

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.PlainTooltip
import androidx.compose.material3.Surface
import androidx.compose.material3.TextButton
import androidx.compose.material3.TooltipAnchorPosition
import androidx.compose.material3.TooltipBox
import androidx.compose.material3.TooltipDefaults
import androidx.compose.material3.rememberTooltipState
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.psmultitools.app.theme.palette

/** Distance between the cards of a page and to the edge of the screen. */
val Gap: Dp = 12.dp
val Edge: Dp = 16.dp

/** A card with a frame, like the ones of the desktop program. */
@Composable
fun AppCard(modifier: Modifier = Modifier, padding: PaddingValues = PaddingValues(16.dp), spacing: Dp = 12.dp, onClick: (() -> Unit)? = null, content: @Composable ColumnScope.() -> Unit) {
    Surface(
        modifier.fillMaxWidth(),
        shape = MaterialTheme.shapes.large,
        color = palette.bgCard,
        contentColor = palette.fg,
        border = BorderStroke(1.dp, palette.line),
    ) {
        Column((if (onClick == null) Modifier else Modifier.clickable(onClick = onClick)).padding(padding), Arrangement.spacedBy(spacing), content = content)
    }
}

/** A card with a title and, if it helps, one sentence about its content. */
@Composable
fun Section(title: String, modifier: Modifier = Modifier, help: String = "", actions: @Composable RowScope.() -> Unit = {}, content: @Composable ColumnScope.() -> Unit) {
    AppCard(modifier) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                Heading(title)
                if (help.isNotEmpty()) Hint(help)
            }
            actions()
        }
        content()
    }
}

@Composable
fun Heading(text: String, modifier: Modifier = Modifier) = Text(text, modifier.semantics { heading() }, style = MaterialTheme.typography.titleMedium, color = palette.fg)

/** Text for explanations. */
@Composable
fun Hint(text: String, modifier: Modifier = Modifier, maxLines: Int = Int.MAX_VALUE) =
    Text(text, modifier, style = MaterialTheme.typography.bodySmall, color = palette.fgDim, maxLines = maxLines, overflow = TextOverflow.Ellipsis)

@Composable
fun ErrorText(text: String?) {
    if (!text.isNullOrEmpty()) Text(text, style = MaterialTheme.typography.bodySmall, color = palette.bad)
}

/** The main action of a page. */
@Composable
fun PrimaryButton(text: String, icon: ImageVector? = null, modifier: Modifier = Modifier, enabled: Boolean = true, onClick: () -> Unit) {
    Button(
        onClick,
        modifier.heightIn(min = 48.dp),
        enabled,
        shape = MaterialTheme.shapes.medium,
        colors = ButtonDefaults.buttonColors(palette.accent, palette.fgOnAccent, palette.bgControl, palette.fgDisabled),
        contentPadding = PaddingValues(horizontal = 18.dp, vertical = 10.dp),
    ) { ButtonContent(text, icon) }
}

@Composable
fun SecondaryButton(text: String, icon: ImageVector? = null, modifier: Modifier = Modifier, enabled: Boolean = true, isDangerous: Boolean = false, onClick: () -> Unit) {
    OutlinedButton(
        onClick,
        modifier.heightIn(min = 48.dp),
        enabled,
        shape = MaterialTheme.shapes.medium,
        colors = ButtonDefaults.outlinedButtonColors(palette.bgControl, if (isDangerous) palette.bad else palette.fg, palette.bgSunken, palette.fgDisabled),
        border = BorderStroke(1.dp, palette.lineStrong),
        contentPadding = PaddingValues(horizontal = 16.dp, vertical = 10.dp),
    ) { ButtonContent(text, icon) }
}

@Composable
private fun RowScope.ButtonContent(text: String, icon: ImageVector?) {
    if (icon != null) {
        Icon(icon, null, Modifier.size(18.dp))
        Spacer(Modifier.width(8.dp))
    }
    Text(text, style = MaterialTheme.typography.labelLarge, maxLines = 2, overflow = TextOverflow.Ellipsis)
}

/** A button without frame for less important actions. */
@Composable
fun LinkButton(text: String, icon: ImageVector? = null, modifier: Modifier = Modifier, enabled: Boolean = true, onClick: () -> Unit) {
    TextButton(onClick, modifier.heightIn(min = 44.dp), enabled, shape = MaterialTheme.shapes.medium, colors = ButtonDefaults.textButtonColors(contentColor = palette.accentText, disabledContentColor = palette.fgDisabled), contentPadding = PaddingValues(horizontal = 12.dp, vertical = 8.dp)) {
        ButtonContent(text, icon)
    }
}

/** For a [LinkButton] below other content: its text starts where the content starts, and only the highlight of a touch reaches further. */
fun Modifier.flush(): Modifier = offset(x = (-12).dp)

/** A button that only has an icon. The label appears after a long press and is read by the screen reader. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun IconAction(icon: ImageVector, label: String, modifier: Modifier = Modifier, enabled: Boolean = true, tint: Color = palette.fgDim, onClick: () -> Unit) {
    TooltipBox(
        TooltipDefaults.rememberTooltipPositionProvider(TooltipAnchorPosition.Above),
        tooltip = { PlainTooltip { Text(label) } },
        state = rememberTooltipState(),
    ) {
        IconButton(onClick, modifier, enabled) { Icon(icon, label, Modifier.size(22.dp), if (enabled) tint else palette.fgDisabled) }
    }
}

/** An icon on a colored plate. */
@Composable
fun IconPlate(icon: ImageVector, color: Color, background: Color, size: Dp = 40.dp) {
    Box(Modifier.size(size).clip(RoundedCornerShape(size * 0.28f)).background(background), Alignment.Center) {
        Icon(icon, null, Modifier.size(size * 0.52f), color)
    }
}

/** A row of a list with an icon, a title and more information. */
@Composable
fun ListRow(
    title: String,
    modifier: Modifier = Modifier,
    text: String = "",
    leading: (@Composable () -> Unit)? = null,
    trailing: (@Composable RowScope.() -> Unit)? = null,
    maxTextLines: Int = 2,
    enabled: Boolean = true,
    onClick: (() -> Unit)? = null,
) {
    Row(
        modifier.fillMaxWidth().then(if (onClick == null) Modifier else Modifier.clickable(enabled, onClick = onClick)).heightIn(min = 56.dp).padding(horizontal = 16.dp, vertical = 10.dp),
        Arrangement.spacedBy(14.dp),
        Alignment.CenterVertically,
    ) {
        leading?.invoke()
        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
            Text(title, style = MaterialTheme.typography.bodyLarge, color = if (enabled) palette.fg else palette.fgDisabled, maxLines = 2, overflow = TextOverflow.Ellipsis)
            if (text.isNotEmpty()) Hint(text, maxLines = maxTextLines)
        }
        trailing?.invoke(this)
    }
}

/** Says what an empty page or list is for and what to do next. */
@Composable
fun EmptyState(icon: ImageVector, title: String, text: String, modifier: Modifier = Modifier, action: @Composable ColumnScope.() -> Unit = {}) {
    Column(modifier.fillMaxWidth().padding(horizontal = 28.dp, vertical = 36.dp), Arrangement.spacedBy(10.dp), Alignment.CenterHorizontally) {
        IconPlate(icon, palette.accentText, palette.accentSoft, 56.dp)
        Text(title, style = MaterialTheme.typography.titleMedium, color = palette.fg, textAlign = TextAlign.Center)
        if (text.isNotEmpty()) Text(text, style = MaterialTheme.typography.bodyMedium, color = palette.fgDim, textAlign = TextAlign.Center)
        action()
    }
}

/** A colored line with an icon: a hint, a warning or an error that stays on the page. */
@Composable
fun Notice(text: String, icon: ImageVector, color: Color, background: Color, modifier: Modifier = Modifier, content: @Composable ColumnScope.() -> Unit = {}) {
    Row(modifier.fillMaxWidth().clip(MaterialTheme.shapes.medium).background(background).padding(horizontal = 14.dp, vertical = 12.dp), Arrangement.spacedBy(12.dp)) {
        Icon(icon, null, Modifier.padding(top = 1.dp).size(20.dp), color)
        Column(Modifier.weight(1f), Arrangement.spacedBy(6.dp)) {
            Text(text, style = MaterialTheme.typography.bodyMedium, color = palette.fg)
            content()
        }
    }
}
