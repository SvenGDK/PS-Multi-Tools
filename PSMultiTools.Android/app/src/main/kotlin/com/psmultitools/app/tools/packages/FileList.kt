package com.psmultitools.app.tools.packages

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.isImeVisible
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.CheckboxDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.TriStateCheckbox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.state.ToggleableState
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.psmultitools.app.theme.*
import com.psmultitools.app.ui.CodeText
import com.psmultitools.app.ui.Edge
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.IconAction
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.RowDivider
import com.psmultitools.app.ui.SearchInput
import com.psmultitools.app.ui.Text
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.Counts
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import java.util.BitSet
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext

/**
 * A file in a list that the user chooses from.
 * @property detail More about the file in its line, for example its place in the package.
 */
internal class ListedFile(val path: String, val size: Long, val isEncrypted: Boolean = false, val detail: String = "")

/**
 * One line of a list: a file, or a folder with all files from [first] up to [end].
 * @property place Folder of a file that the search has found, else "".
 */
internal class FileRow(val name: String, val place: String, val first: Int, val end: Int, val size: Long, val isFolder: Boolean, val isEncrypted: Boolean)

/**
 * The files of a package with folders, search and selection.
 * Large games have more than 100,000 files. So the list sorts them once, a folder is a range of them, and the selection has one bit for each file.
 */
internal class FileList(files: List<ListedFile>) {
    val files: List<ListedFile> = files.sortedWith { a, b -> comparePaths(a.path, b.path) }
    val size: Long = files.sumOf { it.size }

    /** The open folder with a slash at the end, "" for the top. */
    var folder by mutableStateOf("")
        private set
    var search by mutableStateOf("")

    /** Whether the keyboard is open for the search. */
    var isTyping by mutableStateOf(false)

    /** The lines of the open folder or what the search has found in it. [refresh] fills them. */
    var rows by mutableStateOf(emptyList<FileRow>())
        private set
    private var shown: Pair<String, String>? = null

    private var marks by mutableStateOf(BitSet())
    var count by mutableIntStateOf(0)
        private set
    var chosenSize by mutableLongStateOf(0)
        private set

    val chosen: List<ListedFile> get() = marks.stream().toArray().map { files[it] }

    fun open(row: FileRow) {
        folder += row.name + "/"
    }

    fun openUpper() {
        folder = folder.dropLast(1).substringBeforeLast('/', "").let { if (it.isEmpty()) "" else "$it/" }
    }

    fun stateOf(row: FileRow): ToggleableState {
        val next = marks.nextSetBit(row.first)
        return when {
            next < 0 || next >= row.end -> ToggleableState.Off
            marks.nextClearBit(row.first) >= row.end -> ToggleableState.On
            else -> ToggleableState.Indeterminate
        }
    }

    fun toggle(row: FileRow) = select(listOf(row), stateOf(row) != ToggleableState.On)

    fun clear() = select(listOf(FileRow("", "", 0, files.size, 0, isFolder = true, isEncrypted = false)), false)

    fun select(rows: List<FileRow>, isOn: Boolean) {
        val changed = marks.clone() as BitSet
        rows.forEach { changed.set(it.first, it.end, isOn) }
        marks = changed
        count = changed.cardinality()
        chosenSize = changed.stream().mapToLong { files[it].size }.sum()
    }

    /** Fills [rows] after a change. */
    suspend fun refresh() {
        val wanted = folder to search.trim()
        if (shown == wanted) return
        rows = withContext(Dispatchers.Default) {
            val first = indexOf(wanted.first)
            val end = if (wanted.first.isEmpty()) files.size else indexOf(wanted.first + Char.MAX_VALUE)
            if (wanted.second.isEmpty()) linesOf(wanted.first.length, first, end) else find(wanted.second, wanted.first.length, first, end)
        }
        shown = wanted
    }

    private fun linesOf(prefix: Int, first: Int, end: Int): List<FileRow> {
        val folders = ArrayList<FileRow>()
        val own = ArrayList<FileRow>()
        var at = first
        while (at < end) {
            val file = files[at]
            val slash = file.path.indexOf('/', prefix)
            if (slash < 0) {
                own += FileRow(file.path.substring(prefix), "", at, ++at, file.size, isFolder = false, file.isEncrypted)
                continue
            }
            val path = file.path.substring(0, slash + 1)
            val start = at
            var size = 0L
            while (at < end && files[at].path.startsWith(path)) size += files[at++].size
            folders += FileRow(path.substring(prefix, slash), "", start, at, size, isFolder = true, isEncrypted = false)
        }
        val byName = Texts.collator()
        return folders.sortedWith { a, b -> byName.compare(a.name, b.name) } + own.sortedWith { a, b -> byName.compare(a.name, b.name) }
    }

    private suspend fun find(text: String, prefix: Int, first: Int, end: Int): List<FileRow> = withContext(Dispatchers.Default) {
        val found = ArrayList<FileRow>()
        for (at in first until end) {
            // The next letter of the user makes the rest of this search needless.
            if (at and 0xFFF == 0) ensureActive()
            val file = files[at]
            if (file.path.indexOf(text, prefix, ignoreCase = true) < 0) continue
            val name = file.path.lastIndexOf('/') + 1
            found += FileRow(file.path.substring(name), file.path.substring(minOf(prefix, name), name).trimEnd('/'), at, at + 1, file.size, isFolder = false, file.isEncrypted)
        }
        found
    }

    /** Position of the first file whose path is not in front of [path]. */
    private fun indexOf(path: String): Int = files.binarySearch { if (comparePaths(it.path, path) < 0) -1 else 1 }.inv()

    private companion object {
        /** The slash comes before all other characters, so the files of a folder stand together. */
        fun comparePaths(a: String, b: String): Int {
            for (i in 0 until minOf(a.length, b.length)) {
                if (a[i] == b[i]) continue
                return if (a[i] == '/') -1 else if (b[i] == '/') 1 else a[i].compareTo(b[i])
            }
            return a.length - b.length
        }
    }
}

/** Keeps the lines of a list up to date. The way back of the system leads to the upper folder first. */
@Composable
internal fun FileListEffects(list: FileList) {
    LaunchedEffect(list, list.folder, list.search) { list.refresh() }
    BackHandler(list.folder.isNotEmpty()) { list.openUpper() }
}

/**
 * Search, folders and files of a list, for a page that scrolls. The page also needs [FileListEffects].
 * @param state The state of the page. The search moves to its upper end when the user types, because the keyboard needs the lower half.
 * @param header Key of a row that stays at the upper end.
 */
@OptIn(ExperimentalLayoutApi::class)
internal fun LazyListScope.fileRows(list: FileList, state: LazyListState, isEnabled: Boolean = true, header: Any? = null) {
    item(SEARCH) {
        var isFocused by remember { mutableStateOf(false) }
        val isTyping = isFocused && WindowInsets.isImeVisible
        LaunchedEffect(isTyping) {
            list.isTyping = isTyping
            // The room below the rows has to exist first.
            if (isTyping) withFrameNanos { }
            if (isTyping) state.showSearch(header)
        }
        DisposableEffect(list) { onDispose { list.isTyping = false } }
        Row(Modifier.padding(bottom = 8.dp, start = 4.dp), Arrangement.spacedBy(4.dp), Alignment.CenterVertically) {
            val rows = list.rows
            val isAll = rows.isNotEmpty() && rows.all { list.stateOf(it) == ToggleableState.On }
            val mark = if (isAll) ToggleableState.On else if (rows.any { list.stateOf(it) != ToggleableState.Off }) ToggleableState.Indeterminate else ToggleableState.Off
            val label = if (isAll) t("Select none") else t("Select all")
            Checkmark(mark, isEnabled && rows.isNotEmpty(), Modifier.semantics { contentDescription = label }) { list.select(rows, !isAll) }
            SearchInput(list.search, { list.search = it }, t("Filter by name"), Modifier.weight(1f).onFocusChanged { isFocused = it.hasFocus })
        }
    }
    if (list.folder.isNotEmpty()) item("files.upper") { UpperRow(list) }
    val rows = list.rows
    if (rows.isEmpty() && list.search.isNotBlank()) item("files.none") { Hint(t("Nothing found."), Modifier.padding(horizontal = 16.dp, vertical = 12.dp)) }
    itemsIndexed(rows, { _, row -> "${row.first}/${row.isFolder}" }, { _, _ -> "file" }) { index, row -> FileLine(list, row, Modifier.cardPart(index, rows.size), isEnabled) }
    // With few rows the search could not move to the upper end otherwise.
    if (list.isTyping) item("files.room") { Spacer(Modifier.fillParentMaxHeight(0.8f)) }
}

private const val SEARCH = "files.search"

private suspend fun LazyListState.showSearch(header: Any?) {
    val rows = layoutInfo.visibleItemsInfo
    val search = rows.firstOrNull { it.key == SEARCH } ?: return
    animateScrollToItem(search.index, -(rows.firstOrNull { it.key == header }?.size ?: 0))
}

@Composable
private fun Checkmark(state: ToggleableState, isEnabled: Boolean, modifier: Modifier = Modifier, onClick: (() -> Unit)?) = Box(Modifier.size(48.dp), Alignment.Center) {
    TriStateCheckbox(state, onClick, modifier, isEnabled, CheckboxDefaults.colors(palette.accent, palette.lineStrong, palette.fgOnAccent))
}

/**
 * Rows that follow each other look like one card.
 * @param hasLines Whether thin lines are between the rows.
 */
@Composable
internal fun Modifier.cardPart(index: Int, count: Int, hasLines: Boolean = false): Modifier {
    val isFirst = index == 0
    val isLast = index == count - 1
    val top = if (isFirst) CORNER else 0.dp
    val bottom = if (isLast) CORNER else 0.dp
    val line = palette.line
    return fillMaxWidth().clip(RoundedCornerShape(top, top, bottom, bottom)).background(palette.bgCard).drawWithContent {
        drawContent()
        // The border of the whole card. The row cuts off the part outside of it.
        val width = 1.dp.toPx()
        val corner = CORNER.toPx()
        val start = if (isFirst) width / 2 else -2 * corner
        val end = if (isLast) size.height - width / 2 else size.height + 2 * corner
        drawRoundRect(line, Offset(width / 2, start), Size(size.width - width, end - start), CornerRadius(corner - width / 2), Stroke(width))
        if (hasLines && !isLast) drawLine(line, Offset(0f, size.height - width / 2), Offset(size.width, size.height - width / 2), width)
    }
}

private val CORNER = 18.dp

@Composable
private fun UpperRow(list: FileList) = Row(
    Modifier.fillMaxWidth().padding(bottom = 8.dp).clip(MaterialTheme.shapes.medium).clickable(role = Role.Button) { list.openUpper() }.heightIn(min = 48.dp).padding(horizontal = 14.dp),
    Arrangement.spacedBy(14.dp),
    Alignment.CenterVertically,
) {
    Icon(AppIcons.ArrowUp, t("Parent folder"), Modifier.size(20.dp), palette.accentText)
    Text(list.folder.trimEnd('/'), style = MaterialTheme.typography.bodyMedium, color = palette.fg, maxLines = 2, overflow = TextOverflow.StartEllipsis)
}

@Composable
private fun FileLine(list: FileList, row: FileRow, modifier: Modifier, isEnabled: Boolean) = Row(
    (if (row.isFolder) modifier.clickable { list.open(row) } else modifier.toggleable(list.stateOf(row) == ToggleableState.On, isEnabled, Role.Checkbox) { list.toggle(row) })
        .heightIn(min = 56.dp).padding(start = 4.dp, end = 14.dp),
    Arrangement.spacedBy(8.dp),
    Alignment.CenterVertically,
) {
    // The row of a folder opens it, so only the box selects its files.
    if (row.isFolder) Checkmark(list.stateOf(row), isEnabled, Modifier.semantics { contentDescription = row.name }) { list.toggle(row) } else Checkmark(list.stateOf(row), isEnabled, onClick = null)
    Icon(if (row.isFolder) AppIcons.Folder else iconOf(row.name), null, Modifier.size(20.dp), if (row.isFolder) palette.accentText else palette.fgMuted)
    Column(Modifier.weight(1f).padding(vertical = 8.dp), Arrangement.spacedBy(1.dp)) {
        Text(row.name, style = MaterialTheme.typography.bodyMedium, color = palette.fg, maxLines = 2, overflow = TextOverflow.Ellipsis)
        Hint(Texts.listOf(if (row.isFolder) listOf(Counts.files(row.end - row.first), ByteSize.format(row.size)) else listOf(ByteSize.format(row.size), list.files[row.first].detail)))
        if (row.place.isNotEmpty()) Hint(row.place, maxLines = 2)
    }
    if (row.isEncrypted) Icon(AppIcons.Lock, t("Encrypted"), Modifier.size(18.dp), palette.fgMuted)
    if (row.isFolder) Icon(AppIcons.ChevronRight, null, Modifier.size(18.dp), palette.fgMuted)
}

private fun iconOf(name: String): ImageVector = when (name.substringAfterLast('.', "").lowercase()) {
    "png", "jpg", "dds", "gim" -> AppIcons.FileImage
    "at3", "at9", "wav" -> AppIcons.FileMusic
    "txt", "xml", "json", "sfo" -> AppIcons.FileText
    else -> AppIcons.File
}

/** Tells how much the user has selected, with the button for it. Without a selection there is no bar. */
@Composable
internal fun SelectionBar(list: FileList, action: String, icon: ImageVector, isEnabled: Boolean, onClick: () -> Unit) {
    if (list.count == 0) return
    Surface(color = palette.bgPopup, contentColor = palette.fg) {
        RowDivider()
        Row(Modifier.fillMaxWidth().navigationBarsPadding().padding(start = 4.dp, end = Edge, top = 8.dp, bottom = 8.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
            IconAction(AppIcons.X, t("Select none")) { list.clear() }
            val text = t("{0} selected, {1}", Texts.number(list.count.toLong()), ByteSize.format(list.chosenSize))
            Text(text, Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium, maxLines = 2, overflow = TextOverflow.Ellipsis)
            PrimaryButton(action, icon, enabled = isEnabled, onClick = onClick)
        }
    }
}

/** Rows of a list without a selection. */
internal fun <T> LazyListScope.cardRows(name: String, rows: List<T>, row: @Composable (T, Modifier) -> Unit) =
    itemsIndexed(rows, { index, _ -> "$name.$index" }, { _, _ -> name }) { index, item -> row(item, Modifier.cardPart(index, rows.size, hasLines = true)) }

/** Lines of a text such as param.json, in letters of the same width. */
internal fun LazyListScope.codeRows(name: String, lines: List<String>) = items(lines.size, { "$name.$it" }, { name }) { index ->
    val card = Modifier.cardPart(index, lines.size).padding(top = if (index == 0) 10.dp else 0.dp, bottom = if (index == lines.size - 1) 10.dp else 0.dp)
    SelectionContainer { Box(card.padding(horizontal = 14.dp, vertical = 1.dp)) { CodeText(lines[index].ifEmpty { " " }, palette.fg) } }
}
