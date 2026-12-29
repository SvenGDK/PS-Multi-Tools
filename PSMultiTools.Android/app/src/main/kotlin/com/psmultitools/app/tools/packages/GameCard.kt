package com.psmultitools.app.tools.packages

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.psmultitools.app.theme.*
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.GameIcon
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.IconPlate
import com.psmultitools.app.ui.Notice
import com.psmultitools.app.ui.Text
import com.psmultitools.app.ui.rememberPicture
import com.psmultitools.core.formats.FileInspector
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.packages.PackageInfo
import com.psmultitools.core.text.t

/**
 * What the pages show of a package or game: its picture, title and the most important facts.
 * @property ids Title ID or content ID.
 * @property tags Short facts such as "Game", "Europe" and the size.
 */
internal class GameHead(val title: String, val ids: String, val tags: List<String>, val icon: ByteArray?)

/**
 * What a page knows of a package before the start.
 * @property warning Something that the user should know, for example that the file is incomplete.
 * @property isLocked True when the package needs a passcode or a key that the app does not have.
 */
internal class PackageCard(val head: GameHead, val warning: String? = null, val isLocked: Boolean = false)

/**
 * Reads the card of a package. Runs on a worker thread.
 * @param more More tags that only the tool knows.
 */
internal fun cardOf(chosen: ChosenPackage, isLocked: Boolean = false, more: List<String> = emptyList()): PackageCard = chosen.read { file, neighbours -> cardOf(file, neighbours, describeParts(chosen), isLocked, more) }

internal fun cardOf(file: StorageFile, neighbours: StorageFolder?, size: String, isLocked: Boolean = false, more: List<String> = emptyList()): PackageCard =
    PackageInfo.open(file, FileInspector.identify(file), neighbours).use { info ->
        val tags = listOf(info.consoleName, t(info.kind), t(info.format), t(info.region), size) + more
        PackageCard(GameHead(info.title, info.contentId.ifEmpty { info.titleId }, tags, info.readIcon()), info.warning ?: if (info.files.isEmpty()) info.filesProblem else null, isLocked)
    }

/** Reads the card of a folder with a game. Runs on a worker thread. */
internal fun cardOf(folder: StorageFolder): PackageCard = PackageInfo.open(folder, FileInspector.identify(folder)).use { info ->
    PackageCard(GameHead(info.title, info.contentId.ifEmpty { info.titleId }, listOf(info.consoleName, t(info.kind), t(info.region)), info.readIcon()), info.warning)
}

@Composable
internal fun GameCard(head: GameHead, fallback: ImageVector = AppIcons.Package, content: @Composable ColumnScope.() -> Unit = {}) = AppCard {
    Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
        PackageIcon(head.icon, fallback, 72.dp)
        SelectionContainer(Modifier.weight(1f)) {
            Text(head.title, style = MaterialTheme.typography.titleMedium, color = palette.fg, maxLines = 5, overflow = TextOverflow.Ellipsis)
        }
    }
    Tags(head.tags)
    // The IDs are long. Beside the icon they would break in the middle.
    if (head.ids.isNotEmpty()) SelectionContainer { Hint(head.ids) }
    content()
}

/** Icons are square on newer consoles and wide on PS3 and PSP. */
@Composable
internal fun PackageIcon(data: ByteArray?, fallback: ImageVector, size: Dp) {
    val picture = rememberPicture(data, 320)
    if (data == null) {
        IconPlate(fallback, palette.accentText, palette.accentSoft, size)
        return
    }
    if (picture == null || picture.width < picture.height * 1.3f) {
        GameIcon(data, fallback, size)
        return
    }
    val width = size * 1.4f
    Image(picture, null, Modifier.size(width, width * picture.height.toFloat() / picture.width).clip(MaterialTheme.shapes.small), contentScale = ContentScale.Crop)
}

/** True when a text needs more lines than this in a width. */
@Composable
internal fun isLongerThan(lines: Int, text: String, style: TextStyle, width: Dp): Boolean {
    val measurer = rememberTextMeasurer()
    val pixels = with(LocalDensity.current) { width.roundToPx().coerceAtLeast(1) }
    return remember(measurer, lines, text, style, pixels) { measurer.measure(text, style, constraints = Constraints(maxWidth = pixels)).lineCount > lines }
}

/** Short facts next to each other. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun Tags(tags: List<String>) {
    val shown = tags.filter { it.isNotEmpty() }
    if (shown.isEmpty()) return
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        shown.forEach { Text(it, Modifier.clip(MaterialTheme.shapes.small).background(palette.bgSunken).padding(horizontal = 9.dp, vertical = 4.dp), style = MaterialTheme.typography.labelMedium, color = palette.fgDim) }
    }
}

/** Something that the user should know before the start. */
@Composable
internal fun WarningNotice(text: String, content: @Composable ColumnScope.() -> Unit = {}) = Notice(text, AppIcons.TriangleExclamationPoint, palette.warn, palette.warnSoft, content = content)

@Composable
internal fun InfoNotice(text: String, content: @Composable ColumnScope.() -> Unit = {}) = Notice(text, AppIcons.Info, palette.accentText, palette.accentSoft, content = content)
