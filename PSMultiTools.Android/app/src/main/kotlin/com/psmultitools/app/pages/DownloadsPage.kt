package com.psmultitools.app.pages

import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.ResultState
import com.psmultitools.app.shell.Page
import com.psmultitools.app.storage.FileActions
import com.psmultitools.app.theme.*
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.BottomSpace
import com.psmultitools.app.ui.Chip
import com.psmultitools.app.ui.Edge
import com.psmultitools.app.ui.EmptyState
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.IconAction
import com.psmultitools.app.ui.JobBar
import com.psmultitools.app.ui.LinkButton
import com.psmultitools.app.ui.LocalPageWidth
import com.psmultitools.app.ui.PageFrame
import com.psmultitools.app.ui.ResultContent
import com.psmultitools.app.ui.SearchInput
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.Text
import com.psmultitools.app.ui.WidePage
import com.psmultitools.app.ui.tileRows
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.downloads.DownloadEntry
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t

/** What the page with the downloads shows. It is kept while the user visits other pages. */
object DownloadsState {
    var console by mutableStateOf(ConsoleId.PS5)
        private set
    var category by mutableStateOf<String?>(null)
    var search by mutableStateOf("")

    /** The entry that the search or a job has led to. */
    var target by mutableStateOf<DownloadTarget?>(null)
        private set

    fun show(id: ConsoleId) {
        console = id
        category = null
        search = ""
        target = null
    }

    fun show(entry: DownloadEntry) {
        show(entry.console)
        target = DownloadTarget(entry)
    }
}

/** Each object leads to its entry once, also when the user goes there again. */
class DownloadTarget(val entry: DownloadEntry)

/** Homebrew, exploits, firmware and tools for each console. */
@Composable
fun DownloadsPage() {
    val state = DownloadsState
    val catalog = AppHost.catalog
    val categories = remember(catalog, state.console) { catalog.categoriesOf(state.console) }
    val shown = remember(catalog, state.console, state.category, state.search) { catalog.find(state.console, state.category, state.search) }
    var hasSearch by remember { mutableStateOf(state.search.isNotEmpty()) }
    PageFrame(t("Downloads"), hasBack = false, actions = {
        IconAction(AppIcons.BookOpen, t("Guides")) { AppHost.navigator.open(Page.Guides(state.console)) }
        IconAction(if (hasSearch) AppIcons.X else AppIcons.Search, if (hasSearch) t("Close") else t("Filter downloads")) {
            hasSearch = !hasSearch
            if (!hasSearch) state.search = ""
        }
    }) {
        ConsoleFilter(state.console, hasAll = false) { if (it != null) state.show(it) }
        if (hasSearch) SearchInput(state.search, { state.search = it }, t("Filter downloads"), Modifier.padding(horizontal = Edge, vertical = 4.dp), takesFocus = state.search.isEmpty())
        Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = Edge), Arrangement.spacedBy(8.dp)) {
            Chip("${t("All")} (${categories.sumOf { it.count }})", state.category == null) { state.category = null }
            categories.forEach { category -> Chip(category.label, state.category == category.name) { state.category = category.name } }
        }
        if (shown.isEmpty()) {
            EmptyState(AppIcons.Download, t("No download matches the filter."), "")
            return@PageFrame
        }
        val columns = if (LocalPageWidth.current >= WidePage) 2 else 1
        val list = rememberLazyListState()
        LaunchedEffect(state.target) { state.target?.let { target -> shown.indexOf(target.entry).takeIf { it >= 0 }?.let { list.scrollToItem(it / columns) } } }
        LaunchedEffect(state.console, state.category) { if (state.target == null) list.scrollToItem(0) }
        LazyColumn(Modifier.weight(1f), list, PaddingValues(horizontal = Edge, vertical = 4.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            tileRows(shown, columns) { entry, modifier -> DownloadCard(entry, entry === state.target?.entry, modifier) }
            item { BottomSpace() }
        }
    }
}

@Composable
private fun DownloadCard(entry: DownloadEntry, isHighlighted: Boolean, modifier: Modifier) {
    val job = AppHost.downloads.jobOf(entry)
    AppCard(modifier, PaddingValues(start = 16.dp, end = 8.dp, top = 14.dp, bottom = 8.dp), 6.dp) {
        Text(t(entry.title), Modifier.padding(end = 8.dp), style = MaterialTheme.typography.titleMedium, color = if (isHighlighted) palette.accentText else palette.fg, maxLines = 2, overflow = TextOverflow.Ellipsis)
        Hint(if (entry.author.isEmpty()) t(entry.category) else t("{0} by {1}", t(entry.category), entry.author), Modifier.padding(end = 8.dp))
        entry.note?.let { Text(t(it), Modifier.padding(end = 8.dp), style = MaterialTheme.typography.bodyMedium, color = palette.fgDim) }
        val result = job?.result
        if (job != null && job.isActive) {
            Column(Modifier.padding(end = 8.dp, top = 4.dp), Arrangement.spacedBy(6.dp)) {
                Hint(if (job.isStopping) t("Stopping") else job.progress.status)
                JobBar(job.progress.fraction)
            }
        } else if (result != null) {
            Column(Modifier.padding(end = 8.dp, top = 6.dp, bottom = 4.dp), Arrangement.spacedBy(8.dp)) { ResultContent(result) { AppHost.downloads.close(entry) } }
        }
        Spacer(Modifier.weight(1f))
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Hint(Texts.listOf(listOf(entry.version.ifEmpty { null }, entry.system, if (entry.size > 0) ByteSize.format(entry.size) else null, entry.source.ifEmpty { null })), Modifier.weight(1f))
            entry.page?.let { page -> IconAction(AppIcons.ExternalLink, t("Project page")) { FileActions.browse(page) } }
            if (job != null && job.isActive) {
                LinkButton(t("Cancel"), enabled = !job.isStopping) { AppHost.jobs.cancel(job) }
            } else {
                val hasFailed = result?.state == ResultState.Bad
                SecondaryButton(if (hasFailed) t("Try again") else t("Download"), if (hasFailed) AppIcons.RefreshCw else AppIcons.Download, Modifier.padding(end = 4.dp)) { AppHost.downloads.start(entry) }
            }
        }
    }
}
