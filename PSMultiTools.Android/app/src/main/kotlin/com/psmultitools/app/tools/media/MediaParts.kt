package com.psmultitools.app.tools.media

import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.runtime.Composable
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.ResultAction
import com.psmultitools.app.jobs.ResultState
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.ui.JobPanel
import com.psmultitools.app.ui.LocalPageWidth
import com.psmultitools.app.ui.ToolPage
import com.psmultitools.app.ui.WidePage
import com.psmultitools.core.Outcome
import com.psmultitools.core.OutcomeState
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.describe
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import kotlinx.coroutines.CancellationException
import java.io.File

/** Folder for converted sounds, pictures and resource files below the output folder. */
internal const val CONVERTED = "Converted"

/** The outcome of a function of the core as the result of a tool. */
internal fun Outcome.toResult(actions: List<ResultAction> = emptyList()): ToolResult {
    val shown = when (state) {
        OutcomeState.Good -> ResultState.Good
        OutcomeState.Warning -> ResultState.Warning
        OutcomeState.Bad -> ResultState.Bad
    }
    return ToolResult(message, shown, files, actions = actions)
}

/** Shows why the app cannot open a file. A running job keeps its place on the page. */
internal fun Tool.showProblem(text: String) {
    if (isBusy) AppHost.toast(text) else result = ToolResult(text, ResultState.Bad)
}

/** A form with two parts. Wide pages show the second one next to the first, with the progress and the result below it. */
@Composable
internal fun FormPage(tool: Tool, first: @Composable ColumnScope.() -> Unit, second: @Composable ColumnScope.() -> Unit) {
    val isWide = LocalPageWidth.current >= WidePage
    ToolPage(
        tool,
        hasPanel = false,
        side = {
            if (isWide) second()
            JobPanel(tool)
        },
    ) {
        first()
        if (!isWide) second()
    }
}

/** Free names for many new files in one folder. This reads its content once, because that can take long on Android. */
internal class FreeNames(private val folder: StorageFolder) {
    private val taken by lazy { folder.list().mapTo(HashSet()) { it.name.lowercase() } }

    /** The name itself, or "name (2).ext" when the folder has a file with this name. */
    fun next(name: String): String {
        val (stem, extension) = FileNames.split(name)
        return generateSequence(1) { it + 1 }.map { if (it == 1) name else "$stem ($it)$extension" }.first { !isHidden(it) && taken.add(it.lowercase()) }
    }

    /** Android leaves files of other apps and of earlier installations out of the list, but it knows that they exist. */
    private fun isHidden(name: String): Boolean = folder is DiskFolder && File(folder.file, name).exists()
}

/** Runs one step for each file. A file that fails does not stop the others: the log names the reason. A single file reports its error itself. */
internal fun <T> forEachFile(files: List<T>, operation: Operation, nameOf: (T) -> String, step: (T, Operation) -> Unit): List<String> {
    val failed = ArrayList<String>()
    files.forEachIndexed { index, file ->
        val part = operation.part(index.toDouble() / files.size, (index + 1.0) / files.size)
        try {
            if (files.size > 1) part.report(0, 1, nameOf(file))
            step(file, part)
        } catch (error: Throwable) {
            // A picture that is too large for the memory does not stop the others.
            val isForFile = error is Exception && error !is CancellationException || error is OutOfMemoryError
            if (!isForFile || files.size == 1) throw error
            // Many messages name the file already.
            val reason = describe(error)
            operation.log(if (nameOf(file) in reason) reason else Texts.titled(nameOf(file), reason))
            failed += nameOf(file)
        }
    }
    return failed
}

/** The result of [forEachFile]. It names the first files that failed. */
internal fun resultOf(text: String, files: List<StorageEntry>, failed: List<String>): ToolResult {
    if (failed.isEmpty()) return ToolResult(text, files = files)
    val problem = t(failed.size, "{0} file failed: {1}. The log shows the reasons.", "{0} files failed: {1}. The log shows the reasons.", failed.size, Texts.firstOf(failed, 3))
    return if (files.isEmpty()) ToolResult(problem, ResultState.Bad) else ToolResult(Texts.sentences(text, problem), ResultState.Warning, files)
}
