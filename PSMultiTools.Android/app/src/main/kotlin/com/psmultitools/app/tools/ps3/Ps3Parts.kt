package com.psmultitools.app.tools.ps3

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.unit.dp
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.ResultState
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.theme.palette
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.ui.Edge
import com.psmultitools.app.ui.Gap
import com.psmultitools.app.ui.LogCard
import com.psmultitools.app.ui.ProgressCard
import com.psmultitools.app.ui.ResultCard
import com.psmultitools.core.Outcome
import com.psmultitools.core.OutcomeState
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.quietly
import com.psmultitools.core.io.uniqueName
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.supervisorScope

/** The outcome of a job in words for the page. */
internal fun Outcome.toResult(): ToolResult = ToolResult(
    message,
    when (state) {
        OutcomeState.Good -> ResultState.Good
        OutcomeState.Warning -> ResultState.Warning
        OutcomeState.Bad -> ResultState.Bad
    },
    files,
)

/** Runs a job that fills a new folder in the output folder. */
internal fun <T> inNewFolder(name: String, work: (StorageFolder) -> T): T = AppHost.output.open().let { it.fill(it.uniqueName(FileNames.clean(name), isFolder = true), work) }

/** Runs a job that fills a folder. When it fails or is canceled, nothing is left of a folder that is new. */
internal fun <T> StorageFolder.fill(name: String, work: (StorageFolder) -> T): T {
    val isNew = find(name) == null
    val folder = folder(name)
    try {
        return work(folder)
    } catch (error: Throwable) {
        if (isNew) quietly { folder.delete() }
        throw error
    }
}

/**
 * Progress and result at the lower edge of a page that is one long list, so they are visible at every position of the list. The log comes along when it tells more than the result.
 * @param isLowest True when nothing else stands between them and the bar of the system.
 */
@Composable
internal fun JobDock(tool: Tool, isLowest: Boolean = false) {
    val job = tool.job?.takeIf { it.isActive }
    val result = tool.result?.takeIf { it.message.isNotEmpty() || it.lines.isNotEmpty() }
    if (job == null && result == null) return
    val frame = Modifier.fillMaxWidth().background(palette.bgSunken)
    val highest = minOf(300.dp, LocalWindowInfo.current.containerDpSize.height / 2)
    Column((if (isLowest) frame.navigationBarsPadding() else frame).heightIn(max = highest).verticalScroll(rememberScrollState()).padding(horizontal = Edge, vertical = 10.dp), Arrangement.spacedBy(Gap)) {
        if (job != null) ProgressCard(job, tool::cancel)
        if (result != null) ResultCard(result) { tool.result = null }
        if (tool.log.lines.size > 1) LogCard(tool.log, isOpen = false)
    }
}

/** Takes away what the last job has left on the page. */
internal fun Tool.clearResult() {
    result = null
    log.clear()
}

/** Runs blocking work without a job, for questions that the user has not asked for. It ends when the coroutine is canceled. */
internal suspend fun <T> inBackground(threads: CoroutineDispatcher = Dispatchers.IO, work: (Operation) -> T): T = supervisorScope {
    val operation = Operation()
    val answer = async(threads) { work(operation) }
    try {
        answer.await()
    } catch (error: CancellationException) {
        operation.cancel()
        throw error
    }
}
