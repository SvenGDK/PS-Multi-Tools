package com.psmultitools.app.tools.discs

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.JobKind
import com.psmultitools.app.jobs.ResultAction
import com.psmultitools.app.jobs.ResultState
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.shell.nameFor
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.core.discs.JobOutcome
import com.psmultitools.core.discs.MissingFilesException
import com.psmultitools.core.discs.Neighbours
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.PendingFile
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.quietly
import com.psmultitools.core.io.uniqueName
import com.psmultitools.core.text.t
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Base of the tools for disc images and archives: reads details in the background, asks before it replaces files and leaves nothing behind after a failure. */
internal abstract class DiscTool(info: ToolInfo) : Tool(info) {
    private var reading by mutableStateOf<Operation?>(null)
    private var isStarting by mutableStateOf(false)

    /** Name of the folder for the results. It is the same in all languages. */
    protected abstract val folderName: String

    /** True while the app reads details of the chosen file. */
    val isReading: Boolean get() = reading != null

    /** True while a job runs or its questions are open. The user cannot change inputs then. */
    val isLocked: Boolean get() = isBusy || isStarting

    /**
     * Reads details of a chosen file without a progress card. Only the last call counts: it cancels an earlier one and drops its result.
     * @param onEnd Runs on the main thread.
     */
    protected fun <T> read(work: (Operation) -> T, onEnd: (Result<T>) -> Unit) {
        stopReading()
        val operation = Operation()
        reading = operation
        launch {
            val result = withContext(Dispatchers.IO) { runCatching { work(operation) } }
            if (reading !== operation) return@launch
            reading = null
            onEnd(result)
        }
    }

    protected fun stopReading() {
        reading?.cancel()
        reading = null
    }

    /** Result and log of the last job do not belong to the next file. */
    protected fun clearJob() {
        if (isBusy) return
        result = null
        log.clear()
    }

    /** Runs the questions before a job and the job itself. A second tap on the button does nothing. */
    protected fun start(block: suspend () -> Unit) {
        if (isLocked) return
        isStarting = true
        clearJob()
        launch {
            try {
                block()
            } finally {
                isStarting = false
            }
        }
    }

    /** Looks something up before a job starts. */
    protected suspend fun <T> look(work: () -> T): Result<T> = withContext(Dispatchers.IO) { runCatching(work) }

    /** The folder for the results, null when it does not exist yet. */
    protected fun findTarget(): StorageFolder? = AppHost.output.open().find(folderName) as? StorageFolder

    /** Runs a job of the core classes and shows its outcome. */
    protected suspend fun run(title: String, kind: JobKind = JobKind.Work, actions: (JobOutcome) -> List<ResultAction> = { emptyList() }, work: (Operation) -> JobOutcome): ToolResult? =
        perform(title, kind) { operation ->
            val outcome = work(operation)
            val state = if (outcome.isError) ResultState.Bad else if (outcome.isWarning) ResultState.Warning else ResultState.Good
            ToolResult(outcome.message, state, outcome.files.map { if (it is JobFolder) it.folder else it }, actions = actions(outcome))
        }

    /** Like [run] for jobs that write into the folder for results. Deletes the new files again when the job fails or the user cancels it. */
    protected suspend fun write(title: String, actions: (JobOutcome) -> List<ResultAction> = { emptyList() }, kind: JobKind = JobKind.Work, work: (Operation, JobFolder) -> JobOutcome): ToolResult? =
        run(title, kind, actions) { operation -> JobFolder(AppHost.output.open()).orNothing { work(operation, it.folder(folderName)) } }

    /**
     * Gives the name for a new file, which can be another one when the user keeps an existing file. Null when the user cancels.
     * @param find The existing file that is in the way.
     * @param free Another name for the new file.
     */
    protected suspend fun chooseName(name: String, find: (StorageFolder) -> StorageEntry? = { it.find(name) }, free: (StorageFolder) -> String = { it.uniqueName(name) }): String? {
        return runCatching { AppHost.dialogs.nameFor(look { findTarget() }.getOrThrow(), name, find, free) }.getOrElse {
            showError(it)
            null
        }
    }
}

/** A folder that remembers what a job creates in it. */
internal class JobFolder private constructor(val folder: StorageFolder, private val record: Record, private val isNew: Boolean) : StorageFolder by folder {
    private class Record {
        val made = mutableListOf<StorageEntry>()
        var files = 0
    }

    constructor(folder: StorageFolder) : this(folder, Record(), false)

    /** Number of files that are complete. */
    val fileCount: Int get() = record.files

    override fun folder(name: String): JobFolder {
        val isMissing = !isNew && folder.find(name) == null
        val child = folder.folder(name)
        if (isMissing) record.made += child
        return JobFolder(child, record, isNew || isMissing)
    }

    override fun create(name: String): PendingFile {
        // A new folder goes as a whole. A file that replaces another one stays, because nothing brings the older one back.
        val isKept = isNew || folder.find(name) != null
        val file = folder.create(name)
        return object : PendingFile by file {
            override fun commit(): StorageFile = file.commit().also {
                record.files++
                if (!isKept) record.made += it
            }
        }
    }

    /** Deletes the new files and folders. */
    fun undo() = record.made.asReversed().forEach { quietly { it.delete() } }

    /** Runs a job that writes into this folder. When it fails, it leaves nothing behind. */
    inline fun <T> orNothing(block: (JobFolder) -> T): T = try {
        block(this)
    } catch (error: Throwable) {
        undo()
        throw error
    }
}

/** A chosen file with the files next to it. A file from the system picker does not know its folder, so files that it needs may be missing at first. */
internal class SourceState {
    var file by mutableStateOf<StorageFile?>(null)
        private set

    /** Files that the user has chosen together with it or added later. */
    var others by mutableStateOf(emptyList<StorageFile>())
        private set
    var folder by mutableStateOf<StorageFolder?>(null)
        private set
    var error by mutableStateOf<String?>(null)
    var missing by mutableStateOf<MissingFilesException?>(null)

    /** Not 0 when the page has to scroll to the field, because the user has to do something there. */
    var calls by mutableIntStateOf(0)

    /** A new object each time, because the files may have changed since the last look. */
    val near: Neighbours get() = Neighbours(folder, others)

    fun set(file: StorageFile?, others: List<StorageFile> = emptyList()) {
        this.file = file
        this.others = others
        folder = null
        error = null
        missing = null
    }

    fun add(files: List<StorageFile>) {
        others = others.filter { old -> files.none { it.name == old.name } } + files
        missing = null
    }

    fun use(folder: StorageFolder) {
        this.folder = folder
        missing = null
    }

    /** The file, or null without one or when files next to it are missing. Then the page shows what to do. */
    fun require(): StorageFile? {
        if (file == null) error = t("Choose a file.")
        if (file != null && missing == null) return file
        calls++
        return null
    }
}

/** The name of a new file. The page suggests one for every source, and the user can change it. */
internal class NameState {
    var text by mutableStateOf("")
        private set
    var error by mutableStateOf<String?>(null)
        private set

    fun set(name: String) {
        text = name
        error = null
    }

    /** The name with one of the extensions, null when it is empty. A name without any of them gets the first one. */
    fun find(vararg extensions: String): String? {
        val name = FileNames.clean(text, "")
        if (name.isEmpty() || extensions.any { name.equals(it, ignoreCase = true) }) return null
        return if (extensions.any { name.endsWith(it, ignoreCase = true) }) name else name + extensions[0]
    }

    /** Like [find], but an empty name gets an error at the field. */
    fun require(vararg extensions: String): String? {
        val name = find(*extensions)
        if (name == null) error = t("Enter a name.")
        return name
    }
}
