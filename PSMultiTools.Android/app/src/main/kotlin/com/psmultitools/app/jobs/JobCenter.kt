package com.psmultitools.app.jobs

import android.content.Context
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.ui.graphics.vector.ImageVector
import com.psmultitools.app.AppHost
import com.psmultitools.app.AppLog
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.SpeedMeter
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.describe
import com.psmultitools.core.text.t
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.util.concurrent.CancellationException

/** Runs jobs on worker threads and lists them on the page Activity. Jobs do not depend on a page: they go on when the user leaves it or folds the device. */
class JobCenter(private val context: Context) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    /** Newest first. */
    val jobs = mutableStateListOf<Job>()

    val running: List<Job> get() = jobs.filter { it.isActive }

    /**
     * Starts a job.
     * @param work Runs on a worker thread and may block. An exception ends the job with its message.
     * @param onEnd Runs on the main thread.
     */
    fun start(toolId: String, title: String, icon: () -> ImageVector, kind: JobKind, log: JobLog, onEnd: (Job) -> Unit = {}, work: (Operation) -> ToolResult?): Job {
        val job = Job(toolId, title, icon, kind, Operation(log::add), log)
        if (kind != JobKind.Short) {
            jobs.add(0, job)
            if (jobs.size > MOST_JOBS) jobs.lastOrNull { !it.isActive }?.let { jobs.remove(it) }
            Notifications.clearResult(context, toolId)
            JobService.start(context)
        }
        val watcher = scope.launch {
            launch {
                delay(SHORT)
                job.isShown = true
            }
            launch {
                val meter = SpeedMeter()
                while (true) {
                    job.amount = meter.describe(job.progress)
                    delay(1000)
                }
            }
            job.operation.progress.collectLatest { if (it.status.isNotEmpty() || it.fraction != null) job.progress = it }
        }
        scope.launch {
            try {
                val result = withContext(Dispatchers.IO) { work(job.operation) }
                job.result = result
                job.state = if (result?.state == ResultState.Bad) JobState.Failed else JobState.Done
                if (result != null) AppHost.output.announce(result.files)
            } catch (error: Throwable) {
                if (job.operation.isCancelled || error is CancellationException) {
                    log.add(t("Canceled."))
                    job.result = ToolResult(if (job.kind == JobKind.Console) t("Canceled.") else t("Canceled. Unfinished files were removed."), ResultState.Warning)
                    job.state = JobState.Cancelled
                } else {
                    val message = describe(error)
                    log.add(t("Error: {0}", message))
                    log.flush()
                    // Errors for the user belong to normal work, everything else may be a fault of the app.
                    val steps = (listOf(title) + log.lines.takeLast(LINES_IN_FILE)).joinToString("\n")
                    if (error is UserException) AppLog.info(toolId, steps, error.cause) else AppLog.error(toolId, steps, error)
                    job.result = ToolResult(message, ResultState.Bad)
                    job.state = JobState.Failed
                }
            } finally {
                watcher.cancel()
                log.flush()
                // The page of the tool shows what the job has read. The list has nothing to add.
                if (job.state == JobState.Done && job.result == null) jobs.remove(job)
                onEnd(job)
            }
        }
        return job
    }

    fun cancel(job: Job) {
        if (!job.isActive) return
        job.isStopping = true
        // Closing a connection counts as network traffic, which Android does not allow on the main thread.
        scope.launch(Dispatchers.IO) { job.operation.cancel() }
    }

    fun cancelAll(kind: JobKind? = null) = running.filter { kind == null || it.kind == kind }.forEach(::cancel)

    fun clearFinished() {
        jobs.removeAll { !it.isActive }
    }

    private companion object {
        /** Milliseconds before a page shows a short job. */
        const val SHORT = 400L
        const val MOST_JOBS = 60
        const val LINES_IN_FILE = 40
    }
}
