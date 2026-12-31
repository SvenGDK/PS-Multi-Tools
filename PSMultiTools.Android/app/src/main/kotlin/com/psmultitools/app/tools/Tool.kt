package com.psmultitools.app.tools

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.psmultitools.app.AppHost
import com.psmultitools.app.AppLog
import com.psmultitools.app.jobs.Job
import com.psmultitools.app.jobs.JobKind
import com.psmultitools.app.jobs.JobLog
import com.psmultitools.app.jobs.JobState
import com.psmultitools.app.jobs.ResultState
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.net.LocalNetworkPermissionException
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.describe
import com.psmultitools.core.text.t
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineExceptionHandler
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

/**
 * A tool with its state and page. There is one object for each tool, it is created with the first visit and stays until the app ends.
 * So inputs, results and running jobs survive when the user leaves the page, folds the device or turns it.
 */
abstract class Tool(val info: ToolInfo) {
    /** An error outside of a job belongs on the page, too. It does not end the app. */
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate + CoroutineExceptionHandler { _, error ->
        AppLog.error(info.id, "Error outside of a job", error)
        showError(error)
    })

    val log = JobLog()

    /** The last job, also when it has ended. */
    var job by mutableStateOf<Job?>(null)
        private set

    /** Outcome of the last job, or an error without a job. */
    var result by mutableStateOf<ToolResult?>(null)

    val isBusy: Boolean get() = job?.isActive == true

    /** False, with a message for the user, while a job of this tool is running. */
    protected fun isFree(): Boolean {
        if (isBusy) AppHost.toast(t("The page is still busy. Wait until the job is finished."))
        return !isBusy
    }

    /** Takes over files that the user has opened or shared with the app. */
    open fun open(files: List<StorageEntry>) {}

    /** Another page leads here because of this console. Pages for several consoles change to it, except while they are busy. */
    open fun useConsole(console: ConsoleId) {}

    /** The page is visible now. */
    open fun onShown() {}

    /** The page is not visible any more. Jobs go on. */
    open fun onHidden() {}

    @Composable
    abstract fun Page()

    protected fun launch(block: suspend CoroutineScope.() -> Unit) {
        scope.launch(block = block)
    }

    /**
     * Runs a job and waits for its end. The page shows progress, log, result and errors. Only one job of a tool runs at a time.
     * @param work Runs on a worker thread and may block.
     * @return The result, or null when the job has failed, was cancelled or another one is running.
     */
    protected suspend fun perform(title: String, kind: JobKind = JobKind.Work, keepLog: Boolean = false, work: (Operation) -> ToolResult?): ToolResult? {
        if (isBusy) return null
        if (!keepLog) log.clear()
        result = null
        if (kind == JobKind.Console && !AppHost.permissions.localNetwork()) {
            result = ToolResult(describe(LocalNetworkPermissionException()), ResultState.Bad)
            return null
        }
        if (kind != JobKind.Short) AppHost.permissions.notifications()
        val end = CompletableDeferred<Job>()
        job = AppHost.jobs.start(info.id, title, info.icon, kind, log, end::complete, work)
        val ended = end.await()
        result = ended.result
        if (kind != JobKind.Short) AppHost.onJobEnd(ended)
        return if (ended.state == JobState.Done) ended.result ?: ToolResult("") else null
    }

    /** Runs a short job that gives a value, for example reading a file. Null when it has failed or was cancelled. Then the page shows the reason. */
    protected suspend fun <T : Any> load(title: String, kind: JobKind = JobKind.Short, work: (Operation) -> T): T? {
        var value: T? = null
        perform(title, kind) {
            value = work(it)
            null
        } ?: return null
        return value
    }

    fun cancel() {
        job?.let(AppHost.jobs::cancel)
    }

    protected fun showError(error: Throwable) {
        result = ToolResult(describe(error), ResultState.Bad)
    }
}
