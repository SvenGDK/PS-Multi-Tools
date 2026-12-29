package com.psmultitools.app.ui

import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.selection.toggleable
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CheckboxDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.psmultitools.app.theme.*
import com.psmultitools.core.text.t

/**
 * A card that shows its content after a tap on its title, for options that most people never need.
 * @param summary What the content is set to. It is only shown while the card is closed.
 */
@Composable
fun ExpandCard(title: String, modifier: Modifier = Modifier, summary: String = "", isOpenAtFirst: Boolean = false, content: @Composable ColumnScope.() -> Unit) {
    var isOpen by rememberSaveable { mutableStateOf(isOpenAtFirst) }
    AppCard(modifier.animateContentSize(), PaddingValues(0.dp), 0.dp) {
        Row(
            Modifier.fillMaxWidth().clickable(onClickLabel = if (isOpen) t("Close") else t("Open"), role = Role.Button) { isOpen = !isOpen }.heightIn(min = 56.dp).padding(horizontal = 16.dp, vertical = 10.dp),
            Arrangement.spacedBy(12.dp),
            Alignment.CenterVertically,
        ) {
            Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                Heading(title)
                if (!isOpen && summary.isNotEmpty()) Hint(summary, maxLines = 2)
            }
            Icon(if (isOpen) AppIcons.ChevronUp else AppIcons.ChevronDown, null, Modifier.size(20.dp), palette.fgDim)
        }
        if (isOpen) Column(Modifier.padding(start = 16.dp, end = 16.dp, bottom = 16.dp), Arrangement.spacedBy(12.dp), content = content)
    }
}

/** A card with rows that reach its edges. Put a [RowDivider] between them. */
@Composable
fun ListCard(modifier: Modifier = Modifier, content: @Composable ColumnScope.() -> Unit) = AppCard(modifier, PaddingValues(0.dp), 0.dp, content = content)

@Composable
fun RowDivider(modifier: Modifier = Modifier) = HorizontalDivider(modifier, color = palette.line)

/** Draws one card behind several items of a list, so long cards are built only as far as they are visible. */
@Composable
fun Modifier.cardPart(isFirst: Boolean, isLast: Boolean): Modifier {
    val fill = palette.bgCard
    val line = palette.line
    return fillMaxWidth().clipToBounds().drawBehind {
        val radius = 18.dp.toPx()
        val stroke = 1.dp.toPx()
        // The corners of the other parts lie outside of the visible area.
        val top = if (isFirst) stroke / 2 else -2 * radius
        val bottom = if (isLast) size.height - stroke / 2 else size.height + 2 * radius
        val area = Size(size.width - stroke, bottom - top)
        drawRoundRect(fill, Offset(stroke / 2, top), area, CornerRadius(radius))
        drawRoundRect(line, Offset(stroke / 2, top), area, CornerRadius(radius), Stroke(stroke))
    }.padding(start = 16.dp, end = 16.dp, top = if (isFirst) 16.dp else 6.dp, bottom = if (isLast) 16.dp else 6.dp)
}

/** A row of a list that can be ticked. The whole row reacts. */
@Composable
fun CheckRow(
    isOn: Boolean,
    onChange: (Boolean) -> Unit,
    title: String,
    modifier: Modifier = Modifier,
    text: String = "",
    enabled: Boolean = true,
    leading: (@Composable () -> Unit)? = null,
    trailing: (@Composable RowScope.() -> Unit)? = null,
) {
    Row(
        modifier.fillMaxWidth().toggleable(isOn, enabled, Role.Checkbox, onValueChange = onChange).heightIn(min = 52.dp).padding(start = 12.dp, end = 12.dp, top = 6.dp, bottom = 6.dp),
        Arrangement.spacedBy(12.dp),
        Alignment.CenterVertically,
    ) {
        Checkbox(isOn, null, enabled = enabled, colors = CheckboxDefaults.colors(palette.accent, palette.lineStrong, palette.fgOnAccent))
        leading?.invoke()
        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
            Text(title, style = MaterialTheme.typography.bodyLarge, color = if (enabled) palette.fg else palette.fgDisabled, maxLines = 2, overflow = TextOverflow.Ellipsis)
            if (text.isNotEmpty()) Hint(text, maxLines = 3)
        }
        trailing?.invoke(this)
    }
}

/** Rows of tiles for lists that scroll. All tiles of one row have the same height. */
fun <T : Any> LazyListScope.tileRows(items: List<T>, columns: Int, key: ((T) -> Any)? = null, tile: @Composable (T, Modifier) -> Unit) {
    items(items.chunked(columns), if (key == null) null else ({ row -> key(row.first()) })) { row -> TileRow(row, columns, tile) }
}

/** One row of tiles with the same height. */
@Composable
fun <T> TileRow(tiles: List<T>, columns: Int, tile: @Composable (T, Modifier) -> Unit) {
    if (columns == 1) {
        tile(tiles.first(), Modifier)
        return
    }
    Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min), Arrangement.spacedBy(Gap)) {
        tiles.forEach { tile(it, Modifier.weight(1f).fillMaxHeight()) }
        repeat(columns - tiles.size) { Spacer(Modifier.weight(1f)) }
    }
}
