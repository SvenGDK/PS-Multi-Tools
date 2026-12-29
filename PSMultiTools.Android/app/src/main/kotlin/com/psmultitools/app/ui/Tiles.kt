package com.psmultitools.app.ui

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.imageResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ConsoleInfo
import com.psmultitools.app.tools.ToolInfo

/** A tile for the main actions of the start page. */
@Composable
fun ActionTile(title: String, text: String, icon: ImageVector, color: Color, background: Color, modifier: Modifier = Modifier, onClick: () -> Unit) {
    Surface(onClick, modifier.fillMaxWidth(), shape = MaterialTheme.shapes.large, color = palette.bgCard, contentColor = palette.fg, border = BorderStroke(1.dp, palette.line)) {
        Column(Modifier.padding(14.dp), Arrangement.spacedBy(10.dp)) {
            IconPlate(icon, color, background, 42.dp)
            Column(Modifier.heightIn(min = 58.dp), Arrangement.spacedBy(2.dp)) {
                Text(title, style = MaterialTheme.typography.titleMedium, maxLines = 2, overflow = TextOverflow.Ellipsis)
                Hint(text, maxLines = 3)
            }
        }
    }
}

/** The picture of a console on the colored plate of the theme. */
@Composable
fun ConsolePlate(console: ConsoleInfo, size: Dp) {
    Box(Modifier.size(size).clip(RoundedCornerShape(size * 0.24f)).background(palette.plateBrush), Alignment.Center) { ConsoleImage(console, Modifier.fillMaxSize().padding(size * 0.12f)) }
}

@Composable
fun ConsoleImage(console: ConsoleInfo, modifier: Modifier = Modifier) = Image(ImageBitmap.imageResource(console.picture), null, modifier, contentScale = ContentScale.Fit, filterQuality = FilterQuality.High)

/** A console with its picture and what the app offers for it. */
@Composable
fun ConsoleTile(console: ConsoleInfo, text: String, modifier: Modifier = Modifier, onClick: () -> Unit) {
    Surface(onClick, modifier.fillMaxWidth(), shape = MaterialTheme.shapes.large, color = palette.bgCard, contentColor = palette.fg, border = BorderStroke(1.dp, palette.line)) {
        Column {
            Box(Modifier.fillMaxWidth().height(92.dp).background(palette.plateBrush), Alignment.Center) { ConsoleImage(console, Modifier.fillMaxWidth().height(66.dp)) }
            Column(Modifier.padding(horizontal = 14.dp, vertical = 10.dp), Arrangement.spacedBy(1.dp)) {
                Text(console.name, style = MaterialTheme.typography.titleMedium)
                Hint(text, maxLines = 2)
            }
        }
    }
}

/** A tool with icon and name, and with more information where there is room. */
@Composable
fun ToolTile(tool: ToolInfo, modifier: Modifier = Modifier, text: String = tool.summary, onClick: () -> Unit) {
    Surface(onClick, modifier.fillMaxWidth(), shape = MaterialTheme.shapes.large, color = palette.bgCard, contentColor = palette.fg, border = BorderStroke(1.dp, palette.line)) {
        Row(Modifier.heightIn(min = 72.dp).padding(horizontal = 14.dp, vertical = 12.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
            IconPlate(tool.icon(), palette.tint(tool.group), palette.tintSoft(tool.group), 42.dp)
            Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                Text(tool.name, style = MaterialTheme.typography.titleMedium, maxLines = 2, overflow = TextOverflow.Ellipsis)
                Hint(text, maxLines = 3)
            }
        }
    }
}

/** A title between the groups of a page. */
@Composable
fun GroupTitle(text: String, modifier: Modifier = Modifier, trailing: @Composable () -> Unit = {}) {
    Row(modifier.fillMaxWidth().padding(top = 8.dp).heightIn(min = 40.dp), Arrangement.SpaceBetween, Alignment.CenterVertically) {
        Heading(text, Modifier.weight(1f))
        trailing()
    }
}

/**
 * A row that can be clicked, inside a card with several rows.
 * @param inset Space at both sides, 0 in a card that has this space already.
 */
@Composable
fun CardRow(title: String, text: String, icon: ImageVector, modifier: Modifier = Modifier, trailing: ImageVector? = AppIcons.ChevronRight, inset: Dp = 16.dp, onClick: () -> Unit) {
    Row(modifier.fillMaxWidth().clickable(onClick = onClick).heightIn(min = 60.dp).padding(horizontal = inset, vertical = 10.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
        Icon(icon, null, Modifier.size(22.dp), palette.accentText)
        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
            Text(title, style = MaterialTheme.typography.bodyLarge, color = palette.fg)
            if (text.isNotEmpty()) Hint(text)
        }
        if (trailing != null) Icon(trailing, null, Modifier.size(18.dp), palette.fgMuted)
    }
}
