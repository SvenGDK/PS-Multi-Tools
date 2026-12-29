package com.psmultitools.app.ui

import android.os.SystemClock
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.LocalTextStyle
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.style.TextDirection
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.Job
import com.psmultitools.app.jobs.JobKind
import com.psmultitools.app.jobs.JobLog
import com.psmultitools.app.jobs.ResultLine
import com.psmultitools.app.jobs.ResultState
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.storage.FileActions
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.Tool
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.takeWhile
import kotlinx.coroutines.launch

/** Progress, result and log of the last job of a tool. Nothing is shown before the first job. The page scrolls to a new job and to its result. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun JobPanel(tool: Tool) {
    val job = tool.job
    val result = tool.result
    // What the page shows from the start is no news.
    val old = remember { job to result }
    val part = rememberPagePart()
    val focus = LocalFocusManager.current
    LaunchedEffect(job, result) {
        val isStart = job !== old.first && job?.isActive == true && job.kind != JobKind.Short
        if (isStart) focus.clearFocus()
        if (isStart || (result != null && result !== old.second)) part.show()
    }
    if (tool.hasPanel) Column(part.modifier, Arrangement.spacedBy(Gap)) { JobCards(tool) }
}

/** A part of a page to which the page can scroll. */
@OptIn(ExperimentalFoundationApi::class)
private class PagePart {
    private val view = BringIntoViewRequester()
    private var size by mutableStateOf(IntSize.Zero)

    /** Height of the bar of the system, which covers the lower end of the page. */
    var bar = 0

    val modifier = Modifier.bringIntoViewRequester(view).onSizeChanged { size = it }

    suspend fun show() {
        // A new part gets its size in the next frames, and the progress card gets the line with the amount a second later.
        withFrameNanos { }
        val end = SystemClock.uptimeMillis() + 2000
        snapshotFlow { size }.takeWhile { SystemClock.uptimeMillis() < end }.collect { view.bringIntoView(Rect(0f, 0f, it.width.toFloat(), (it.height + bar).toFloat())) }
    }
}

@Composable
private fun rememberPagePart(): PagePart {
    val part = remember { PagePart() }
    val bar = WindowInsets.navigationBars.getBottom(LocalDensity.current)
    SideEffect { part.bar = bar }
    return part
}

/** True when there is a progress, a result or a log to show. */
val Tool.hasPanel: Boolean get() = isBusy || result?.isEmpty == false || hasLog

/** False for a log that only repeats the result. It says nothing new. */
private val Tool.hasLog: Boolean
    get() {
        val line = log.lines.singleOrNull() ?: return log.lines.isNotEmpty()
        return line != t("Canceled.") && line != t("Error: {0}", result?.message.orEmpty())
    }

/** The cards with progress, result and log, for pages that place them on their own. [JobPanel] also scrolls to them. */
@Composable
fun JobCards(tool: Tool) {
    val job = tool.job
    val result = tool.result
    if (job != null && job.isActive) ProgressCard(job, tool::cancel)
    if (result != null && !result.isEmpty) ResultCard(result) { tool.result = null }
    if (tool.hasLog) LogCard(tool.log, isOpen = false)
}

/** Scrolls the page to this part when it is new. What the page shows from the start is not new. */
@Composable
fun Modifier.scrolledTo(isNew: Boolean): Modifier {
    val part = rememberPagePart()
    LaunchedEffect(isNew) { if (isNew) part.show() }
    return then(part.modifier)
}

@Composable
fun ProgressCard(job: Job, onCancel: () -> Unit) {
    // A short job is mostly done before anybody could read its title.
    var isShown by remember(job) { mutableStateOf(job.kind != JobKind.Short) }
    LaunchedEffect(job) {
        delay(400)
        isShown = true
    }
    if (!isShown) return
    AppCard {
        Row(Modifier.semantics { liveRegion = LiveRegionMode.Polite }, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                Heading(job.title)
                val status = if (job.isStopping) t("Stopping") else job.progress.status
                if (status != job.title) Hint(status, maxLines = 3)
            }
            if (!job.isStopping) SecondaryButton(t("Cancel"), onClick = onCancel)
        }
        JobBar(job.progress.fraction)
        if (job.amount.isNotEmpty() && !job.isStopping) Hint(job.amount)
    }
}

/** A progress bar. Null means that the end is not known. */
@Composable
fun JobBar(fraction: Double?, modifier: Modifier = Modifier, color: Color = palette.accent) {
    if (fraction == null) {
        LinearProgressIndicator(modifier.fillMaxWidth(), color, palette.line, StrokeCap.Round)
    } else {
        val shown by animateFloatAsState(fraction.toFloat())
        LinearProgressIndicator({ shown }, modifier.fillMaxWidth(), color, palette.line, StrokeCap.Round, drawStopIndicator = {})
    }
}

@Composable
internal fun colorOf(state: ResultState): Color = when (state) {
    ResultState.Good -> palette.ok
    ResultState.Warning -> palette.warn
    ResultState.Bad -> palette.bad
    ResultState.Unknown -> palette.fgMuted
}

internal fun iconOf(state: ResultState): ImageVector = when (state) {
    ResultState.Good -> AppIcons.CircleCheck
    ResultState.Warning -> AppIcons.TriangleExclamationPoint
    ResultState.Bad -> AppIcons.CircleExclamationPoint
    ResultState.Unknown -> AppIcons.CircleQuestionMark
}

@Composable
fun ResultCard(result: ToolResult, onClose: (() -> Unit)? = null) = AppCard { ResultContent(result, onClose) }

/** Message, files, report and buttons of a result, for a card that has other content, too. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun ResultContent(result: ToolResult, onClose: (() -> Unit)? = null) {
    Row(Modifier.semantics { liveRegion = LiveRegionMode.Polite }, Arrangement.spacedBy(12.dp)) {
        Icon(iconOf(result.state), null, Modifier.padding(top = 1.dp).size(22.dp), colorOf(result.state))
        SelectionContainer(Modifier.weight(1f)) { Text(result.message, style = MaterialTheme.typography.bodyLarge, color = palette.fg) }
        if (onClose != null) IconAction(AppIcons.X, t("Close"), Modifier.size(28.dp), onClick = onClose)
    }
    if (result.files.isNotEmpty()) SelectionContainer { Column { placesOf(result.files).forEach { Hint(it) } } }
    ReportLines(result.lines)
    val canShare = result.files.any { FileActions.canShare(it) }
    if (result.actions.isNotEmpty() || result.files.isNotEmpty()) {
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            result.actions.forEach { SecondaryButton(it.label, it.icon(), onClick = it.run) }
            if (result.files.isNotEmpty()) SecondaryButton(t("Open folder"), AppIcons.FolderOpen) { FileActions.showFolder(result.files.first()) }
            if (canShare) SecondaryButton(t(mark("button", "Share")), AppIcons.Share2) { FileActions.share(result.files) }
        }
    }
}

/** The place of a file. For several files the folder that they have in common, and the first names. */
private fun placesOf(files: List<StorageEntry>): List<String> {
    val paths = files.map { it.location.split('/') }
    if (paths.size == 1) return listOf(files[0].location)
    var same = 0
    while (paths.all { it.size > same + 1 && it[same] == paths[0][same] }) same++
    val names = Texts.firstOf(paths.map { it.drop(same).joinToString("/") }, 3)
    return if (same == 0) listOf(names) else listOf(paths[0].take(same).joinToString("/"), names)
}

/** The lines of a check with their icons. */
@Composable
fun ReportLines(lines: List<ResultLine>) {
    if (lines.isEmpty()) return
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        lines.forEach { line ->
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Icon(iconOf(line.state), null, Modifier.padding(top = 1.dp).size(18.dp), colorOf(line.state))
                Column(Modifier.weight(1f)) {
                    Text(line.text, style = MaterialTheme.typography.bodyMedium, color = palette.fg)
                    if (line.detail.isNotEmpty()) Hint(line.detail)
                }
            }
        }
    }
}

/** The log of a tool. It opens with a tap on its title. */
@Composable
fun LogCard(log: JobLog, isOpen: Boolean) {
    if (log.lines.isEmpty()) return
    var isExpanded by rememberSaveable { mutableStateOf(isOpen) }
    AppCard(Modifier.animateContentSize(), spacing = 8.dp) {
        Row(Modifier.fillMaxWidth().clickable(onClickLabel = if (isExpanded) t("Close") else t("Open"), role = Role.Button) { isExpanded = !isExpanded }.heightIn(min = 32.dp), verticalAlignment = Alignment.CenterVertically) {
            Heading(t(mark("the messages of a tool", "Log")), Modifier.weight(1f))
            if (isExpanded) CopyAction(log::toText)
            Icon(if (isExpanded) AppIcons.ChevronUp else AppIcons.ChevronDown, null, Modifier.size(20.dp), palette.fgDim)
        }
        // On a low screen the page keeps some room around the lines, because a swipe over them moves only the lines.
        AnimatedVisibility(isExpanded) { LogLines(log, Modifier.heightIn(max = minOf(360.dp, windowHeight() * 0.45f))) }
        if (!isExpanded) Text(log.lines.last(), style = MaterialTheme.typography.bodySmall, color = palette.fgMuted, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

/** The lines of a log. The list follows new lines as long as the user has not scrolled up. */
@Composable
fun LogLines(log: JobLog, modifier: Modifier = Modifier) {
    val list = rememberLazyListState()
    var follows by remember { mutableStateOf(true) }
    LaunchedEffect(list) {
        launch { snapshotFlow { list.isScrollInProgress to list.canScrollForward }.collect { (moves, hasMore) -> if (!hasMore) follows = true else if (moves) follows = false } }
        // A long log drops its first lines, so its size alone does not show that there are new ones.
        snapshotFlow { log.lines.toList() }.collect { if (follows && it.isNotEmpty()) list.requestScrollToItem(it.size - 1) }
    }
    SelectionContainer(modifier.fillMaxWidth().clip(MaterialTheme.shapes.small).background(palette.bgSunken)) {
        LazyColumn(Modifier.padding(horizontal = 12.dp, vertical = 8.dp), list) {
            itemsIndexed(log.lines) { _, line -> CodeText(line) }
        }
    }
}

@Composable
fun CodeText(text: String, color: Color = palette.fgDim) =
    Text(text, color = color, fontFamily = FontFamily.Monospace, fontSize = 12.sp, lineHeight = 17.sp, style = LocalTextStyle.current.copy(textDirection = TextDirection.Ltr))

/** Copies a text to the clipboard. */
@Composable
fun CopyAction(text: () -> String) = IconAction(AppIcons.Copy, t("Copy")) { FileActions.copy(text()) }

/** Names and values, for example the details of a package. A value can be selected with a long press. */
@Composable
fun DetailList(rows: List<com.psmultitools.core.DetailRow>, modifier: Modifier = Modifier) {
    SelectionContainer(modifier) {
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            rows.forEach { row ->
                Column(Modifier.fillMaxWidth()) {
                    Text(row.label, style = MaterialTheme.typography.labelMedium, color = palette.fgMuted)
                    Text(row.value, style = MaterialTheme.typography.bodyMedium, color = palette.fg)
                }
            }
        }
    }
}

/** Shows errors that have no job, for example at the start of a page. */
fun toastError(error: Throwable) = AppHost.toast(com.psmultitools.core.io.describe(error))
