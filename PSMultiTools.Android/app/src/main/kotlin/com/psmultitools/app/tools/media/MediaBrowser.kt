package com.psmultitools.app.tools.media

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyGridState
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.ui.ActionBar
import com.psmultitools.app.ui.ChipChoice
import com.psmultitools.app.ui.Edge
import com.psmultitools.app.ui.Gap
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.IconAction
import com.psmultitools.app.ui.LocalPageWidth
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.SearchInput
import com.psmultitools.app.ui.Text
import com.psmultitools.app.ui.WidePage
import com.psmultitools.app.ui.hasLargeText
import com.psmultitools.app.ui.isLowWindow
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.indexOf
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t

/** What a tool does with the files of its [MediaBrowser]. */
internal interface MediaActions {
    /** The ways to save one file, the usual one first. */
    fun savesOf(item: MediaItem): List<MediaSave>

    /** Saves the chosen files. */
    fun save(items: List<MediaItem>)

    fun share(items: List<MediaItem>)
}

/** One way to save a file, for example "Save as PNG". */
internal class MediaSave(val label: String, val run: () -> Unit)

/** The files of a folder or resource file with their filter, the chosen ones and the open one. It belongs to a tool, so nothing changes when the user turns the device. */
internal class MediaBrowser {
    val player = Player()
    val thumbnails = Thumbnails()
    val grid = LazyGridState()

    var items by mutableStateOf<List<MediaItem>>(emptyList())
        private set

    /** Null shows files of all kinds. */
    var kind by mutableStateOf<MediaKind?>(null)
    var search by mutableStateOf("")
    private var selected by mutableStateOf<Set<MediaItem>>(emptySet())

    /** The file in the viewer or beside the list. */
    var current by mutableStateOf<MediaItem?>(null)
        private set

    /** True when the open file fills the screen. Narrow pages have no other place for it. */
    var isFullScreen by mutableStateOf(false)

    /** Width and height of the pictures that were open already. */
    val pictureSizes = mutableStateMapOf<String, String>()

    /** The files that match the filter. */
    val shown: List<MediaItem> by derivedStateOf {
        val text = search.trim()
        items.filter { (kind == null || it.kind == kind) && it.path.contains(text, ignoreCase = true) }
    }

    /** The kinds with their number of files. */
    val kinds: Map<MediaKind, Int> by derivedStateOf { items.groupingBy { it.kind }.eachCount().toSortedMap() }

    /** The chosen files that the user can see. Files that the filter hides stay chosen, but nothing happens to them. */
    val chosen: List<MediaItem> by derivedStateOf { if (selected.isEmpty()) emptyList() else shown.filter { it in selected } }

    fun show(files: List<MediaItem>) {
        close()
        thumbnails.clear()
        pictureSizes.clear()
        items = files
        if (kind != null && files.none { it.kind == kind }) kind = null
        search = ""
        selected = emptySet()
        grid.requestScrollToItem(0)
    }

    fun isSelected(item: MediaItem): Boolean = item in selected

    fun select(item: MediaItem) {
        selected = if (item in selected) selected - item else selected + item
    }

    fun selectAll() {
        selected = shown.toSet()
    }

    fun selectNone() {
        selected = emptySet()
    }

    /** Opens a file. A tap on the open sound or video stops it or goes on. */
    fun open(item: MediaItem) {
        if (item === current) {
            if (item.playable != null) player.toggle()
            return
        }
        current = item
        item.playable?.let { player.open(it, plays = true) } ?: player.close()
    }

    /** Opens the next file after a swipe. It only plays when the one before has played. */
    fun move(item: MediaItem) {
        if (item === current) return
        val plays = player.isPlaying
        current = item
        item.playable?.let { player.open(it, plays) } ?: player.close()
    }

    fun close() {
        current = null
        isFullScreen = false
        player.close()
    }

    /** Size of the picture and of the file. */
    fun detailOf(item: MediaItem): String = Texts.listOf(listOfNotNull(pictureSizes[item.key], ByteSize.format(item.size)))

    /** Brings the open file into view in the list. */
    fun scrollToCurrent() {
        val index = shown.indexOf(current) + 1
        val visible = grid.layoutInfo.visibleItemsInfo
        if (index > 0 && visible.none { it.index == index }) grid.requestScrollToItem(index)
    }
}

/**
 * The files of a tool: a list, on wide pages with the open file beside it, and the viewer.
 * @param header What stands above the files.
 */
@Composable
internal fun ColumnScope.MediaPage(browser: MediaBrowser, tool: Tool, actions: MediaActions, saveLabel: String, header: @Composable ColumnScope.() -> Unit) {
    val width = LocalPageWidth.current
    val isWide = width >= WidePage
    Row(Modifier.weight(1f)) {
        Box(Modifier.weight(1f)) {
            MediaGrid(browser, Modifier.fillMaxSize(), header) {
                browser.open(it)
                if (!isWide) browser.isFullScreen = true
            }
            // The cards of a job stand above the files. After a long way down the list the user only sees this message.
            val isBelowHeader by remember(browser) { derivedStateOf { browser.grid.firstVisibleItemIndex > 0 } }
            val place = Modifier.align(Alignment.BottomCenter)
            if (isBelowHeader && !browser.isFullScreen) JobMessage(tool, if (browser.chosen.isEmpty()) place.navigationBarsPadding() else place)
        }
        if (isWide) MediaPane(browser, actions, Modifier.width((width * 0.45f).coerceIn(300.dp, 560.dp)).padding(end = Edge, top = 4.dp, bottom = 12.dp).navigationBarsPadding())
    }
    val chosen = browser.chosen
    BackHandler(chosen.isNotEmpty()) { browser.selectNone() }
    if (chosen.isNotEmpty()) SelectionBar(browser, chosen, actions, saveLabel, !tool.isBusy)
    if (browser.current != null && (browser.isFullScreen || !isWide)) {
        MediaViewer(browser, tool, actions) {
            browser.scrollToCurrent()
            if (isWide) browser.isFullScreen = false else browser.close()
        }
    }
}

@Composable
private fun SelectionBar(browser: MediaBrowser, chosen: List<MediaItem>, actions: MediaActions, saveLabel: String, enabled: Boolean) = ActionBar {
    IconAction(AppIcons.X, t("Select none")) { browser.selectNone() }
    Text(t(chosen.size, "{0} selected", "{0} selected", chosen.size), Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge, color = palette.fg, maxLines = 2)
    if (chosen.size < browser.shown.size) IconAction(AppIcons.ListChecks, t("Select all")) { browser.selectAll() }
    IconAction(AppIcons.Share2, t(mark("button", "Share")), enabled = enabled) { actions.share(chosen) }
    PrimaryButton(saveLabel, AppIcons.Save, enabled = enabled) { actions.save(chosen) }
}

@Composable
private fun MediaGrid(browser: MediaBrowser, modifier: Modifier, header: @Composable ColumnScope.() -> Unit, onOpen: (MediaItem) -> Unit) {
    val shown = browser.shown
    LazyVerticalGrid(
        GridCells.Adaptive(if (hasLargeText) 150.dp else 100.dp),
        modifier.fillMaxHeight(),
        browser.grid,
        PaddingValues(Edge, 4.dp, Edge, 12.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        item("header", { GridItemSpan(maxLineSpan) }) { Column(verticalArrangement = Arrangement.spacedBy(Gap), content = header) }
        if (shown.isEmpty() && browser.items.isNotEmpty()) item("empty", { GridItemSpan(maxLineSpan) }) { Hint(t("Nothing matches the filter."), Modifier.padding(vertical = 12.dp)) }
        items(shown, { it.key }, contentType = { it.view }) { MediaTile(browser, it, onOpen) }
    }
}

/** Search and filter by kind. */
@Composable
internal fun MediaFilter(browser: MediaBrowser, placeholder: String) {
    SearchInput(browser.search, { browser.search = it }, placeholder)
    val kinds = browser.kinds
    // On devices that lie on their side, the kinds stay in one line to leave room for the files.
    val isLow = isLowWindow()
    val row = if (isLow) Modifier.horizontalScroll(rememberScrollState()) else Modifier
    if (kinds.size > 1) ChipChoice(browser.kind, listOf(null) + kinds.keys, { browser.kind = it }, row) { kind -> if (kind == null) "${t("All")} (${browser.items.size})" else "${kind.label} (${kinds[kind]})" }
}

@Composable
private fun MediaTile(browser: MediaBrowser, item: MediaItem, onOpen: (MediaItem) -> Unit) {
    val isSelected = browser.isSelected(item)
    val isOpen = item === browser.current
    val haptics = LocalHapticFeedback.current
    Column(
        Modifier.clip(MaterialTheme.shapes.small)
            .combinedClickable(
                onLongClickLabel = t("Select"),
                onLongClick = {
                    haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                    browser.select(item)
                },
            ) { if (browser.chosen.isEmpty()) onOpen(item) else browser.select(item) }
            .semantics { selected = isSelected },
        Arrangement.spacedBy(3.dp),
    ) {
        val picture = browser.thumbnails.of(item)
        val frame = Modifier.fillMaxWidth().aspectRatio(1f).clip(MaterialTheme.shapes.small).background(groundOf(picture.takeIf { item.view == MediaKind.Picture }))
        Box(if (isSelected || isOpen) frame.border(2.dp, palette.accent, MaterialTheme.shapes.small) else frame, Alignment.Center) {
            when {
                picture == null -> Icon(item.view.icon, null, Modifier.size(30.dp), palette.fgMuted)
                item.view == MediaKind.Font -> Image(picture, null, Modifier.fillMaxSize(), colorFilter = ColorFilter.tint(palette.fg))
                // Tiny textures would be points on a screen with small pixels.
                maxOf(picture.width, picture.height) < 96 -> Image(picture, null, Modifier.fillMaxSize(0.5f), filterQuality = FilterQuality.None)
                else -> Image(picture, null, Modifier.fillMaxSize())
            }
            if (item.view == MediaKind.Video && picture != null) TileMark(AppIcons.Play, Modifier.align(Alignment.Center), Color(0xA6000000), Color.White, 34.dp)
            if (isSelected) TileMark(AppIcons.Check, Modifier.align(Alignment.TopEnd).padding(6.dp), palette.accent, palette.fgOnAccent, 24.dp)
        }
        Column(Modifier.padding(start = 2.dp, end = 2.dp, bottom = 4.dp)) {
            Text(item.name, style = MaterialTheme.typography.bodySmall, color = palette.fg, maxLines = 1, overflow = TextOverflow.MiddleEllipsis)
            Text(ByteSize.format(item.size), style = MaterialTheme.typography.labelSmall, color = palette.fgMuted, maxLines = 1)
        }
    }
}

@Composable
private fun TileMark(icon: ImageVector, modifier: Modifier, ground: Color, color: Color, size: Dp) =
    Box(modifier.size(size).background(ground, CircleShape), Alignment.Center) { Icon(icon, null, Modifier.size(size * 0.6f), color) }

/** The color behind a picture. Icons with transparent parts are white or black, so they need something in between. */
@Composable
internal fun groundOf(picture: ImageBitmap?): Color = if (picture != null && picture.hasAlpha) Color(0xFF7B8594) else palette.bgControl
