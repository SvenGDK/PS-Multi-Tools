package com.psmultitools.app.jobs

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.vector.ImageVector
import com.psmultitools.core.io.JobProgress
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageEntry

/** What a job needs from the system while the app is in the background. */
enum class JobKind {
    /** Done within a few seconds. The app has to stay open. */
    Short,

    /** Works on files or downloads something. */
    Work,

    /** Exchanges data with a console. */
    Console,

    /** Exchanges data with a device at the USB port. */
    Device;

    /** The system lets the app work with other devices for as long as it takes. Work on files ends after six hours in the background. */
    val hasNoLimit: Boolean get() = this == Console || this == Device
}

enum class JobState {
    Running,
    Done,
    Failed,
    Cancelled,
}

/** A button below a result. */
class ResultAction(val label: String, val icon: () -> ImageVector, val run: () -> Unit)

/** One line of a report below the result. */
class ResultLine(val state: ResultState, val text: String, val detail: String = "")

enum class ResultState {
    Good,
    Warning,
    Bad,
    Unknown,
}

/** Outcome of a job as shown on the page of the tool.
 * @property files Files and folders that were created. */
class ToolResult(
    val message: String,
    val state: ResultState = ResultState.Good,
    val files: List<StorageEntry> = emptyList(),
    val lines: List<ResultLine> = emptyList(),
    val actions: List<ResultAction> = emptyList(),
) {
    /** True for a job that has nothing to tell. */
    val isEmpty: Boolean get() = message.isEmpty() && lines.isEmpty()

    fun withAction(action: ResultAction): ToolResult = ToolResult(message, state, files, lines, actions + action)
}

/** A job with its progress, log and result. Its values change on the main thread. */
class Job internal constructor(val toolId: String, val title: String, val icon: () -> ImageVector, val kind: JobKind, val operation: Operation, val log: JobLog) {
    val started: Long = System.currentTimeMillis()

    var state by mutableStateOf(JobState.Running)
        internal set

    var progress by mutableStateOf(JobProgress(status = title))
        internal set

    /** Amount, speed and remaining time. Empty when the job does not count bytes or its status contains the speed. */
    var amount by mutableStateOf("")
        internal set

    var isStopping by mutableStateOf(false)
        internal set

    /** False for the first moment of a short job. Most of them are done before anybody could read their title, so the page does not change for them. */
    var isShown by mutableStateOf(kind != JobKind.Short)
        internal set

    var result by mutableStateOf<ToolResult?>(null)
        internal set

    val isActive: Boolean get() = state == JobState.Running
}

/** The lines that a job writes. Very long logs lose their beginning. */
class JobLog {
    private val waiting = ArrayList<String>()

    val lines = mutableStateListOf<String>()

    /** Called from any thread. */
    fun add(line: String) {
        val isFirst = synchronized(waiting) {
            waiting += line
            waiting.size == 1
        }
        // Many lines within a short time are shown together.
        if (isFirst) Main.post(100, ::flush)
    }

    fun clear() {
        synchronized(waiting) { waiting.clear() }
        lines.clear()
    }

    internal fun flush() {
        val added = synchronized(waiting) { ArrayList(waiting).also { waiting.clear() } }
        if (added.isEmpty()) return
        lines += added
        if (lines.size > MOST_LINES) lines.removeRange(0, lines.size - MOST_LINES)
    }

    fun toText(): String = lines.joinToString("\n")

    private companion object {
        const val MOST_LINES = 3000
    }
}
