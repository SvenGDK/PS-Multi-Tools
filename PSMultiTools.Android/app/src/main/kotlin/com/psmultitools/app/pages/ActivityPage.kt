package com.psmultitools.app.pages

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.Job
import com.psmultitools.app.jobs.JobState
import com.psmultitools.app.jobs.ResultState
import com.psmultitools.app.theme.*
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.BottomSpace
import com.psmultitools.app.ui.Edge
import com.psmultitools.app.ui.EmptyState
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.IconAction
import com.psmultitools.app.ui.JobBar
import com.psmultitools.app.ui.PageFrame
import com.psmultitools.app.ui.Text
import com.psmultitools.app.ui.colorOf
import com.psmultitools.app.ui.iconOf
import com.psmultitools.core.text.Dates
import com.psmultitools.core.text.t

/** Running and finished jobs. */
@Composable
fun ActivityPage() {
    val jobs = AppHost.jobs.jobs
    PageFrame(t("Activity"), hasBack = false, actions = {
        if (jobs.any { !it.isActive }) IconAction(AppIcons.Trash, t("Clear finished")) { AppHost.jobs.clearFinished() }
    }) {
        if (jobs.isEmpty()) {
            EmptyState(AppIcons.Activity, t("Nothing here yet"), t("Start a download or a tool, and its progress shows up here."))
            return@PageFrame
        }
        LazyColumn(Modifier.weight(1f).fillMaxWidth().align(Alignment.CenterHorizontally).widthIn(max = 760.dp), contentPadding = PaddingValues(horizontal = Edge, vertical = 4.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            items(jobs) { JobCard(it) }
            item { BottomSpace() }
        }
    }
}

@Composable
private fun JobCard(job: Job) {
    AppCard(padding = PaddingValues(0.dp)) {
        Column(Modifier.clickable { AppHost.openJob(job) }.padding(start = 16.dp, end = 6.dp, top = 12.dp, bottom = 12.dp), Arrangement.spacedBy(8.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically) {
                when (job.state) {
                    JobState.Running -> Icon(job.icon(), null, Modifier.size(22.dp), palette.accentText)
                    // A result can have a warning, for example when some files are missing. Its text tells the reason.
                    JobState.Done -> (job.result?.state ?: ResultState.Good).let { Icon(iconOf(it), if (it == ResultState.Good) t("Finished") else null, Modifier.size(22.dp), colorOf(it)) }
                    JobState.Failed -> Icon(iconOf(ResultState.Bad), t("Failed"), Modifier.size(22.dp), palette.bad)
                    JobState.Cancelled -> Icon(AppIcons.CircleX, t("Canceled"), Modifier.size(22.dp), palette.fgMuted)
                }
                Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                    Text(job.title, style = MaterialTheme.typography.titleMedium, color = palette.fg, maxLines = 2, overflow = TextOverflow.Ellipsis)
                    val text = if (job.isActive) (if (job.isStopping) t("Stopping") else job.progress.status) else job.result?.message.orEmpty()
                    if (text.isNotEmpty() && text != job.title) Hint(text, maxLines = 3)
                    if (job.isActive && !job.isStopping && job.amount.isNotEmpty()) Hint(job.amount)
                    if (!job.isActive) Hint(Dates.dateTime(job.started))
                }
                if (job.isActive && !job.isStopping) IconAction(AppIcons.X, t("Cancel")) { AppHost.jobs.cancel(job) }
            }
            if (job.isActive) JobBar(job.progress.fraction, Modifier.padding(end = 10.dp))
        }
    }
}
