package com.psmultitools.app.tools.packages

import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.JobKind
import com.psmultitools.app.jobs.JobState
import com.psmultitools.app.jobs.ResultAction
import com.psmultitools.app.jobs.ResultLine
import com.psmultitools.app.jobs.ResultState
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.shell.Existing
import com.psmultitools.app.shell.askToReplace
import com.psmultitools.app.shell.nameFor
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.DiskFolder
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.uniqueName
import com.psmultitools.core.io.walk
import com.psmultitools.core.io.write
import com.psmultitools.core.packages.CheckReport
import com.psmultitools.core.packages.CheckState
import com.psmultitools.core.text.t
import java.io.Closeable
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Folder for the results of the package tools, below the folder of the app. */
internal const val PACKAGES = "Packages"

/** Runs inside of a job, because older versions of Android ask for a permission here. */
internal fun packagesFolder(): StorageFolder = AppHost.output.open().folder(PACKAGES)

/** The name of a package without the number of its part, for a folder with its content. */
internal fun folderNameOf(file: String): String = FileNames.clean(FileNames.stem(file).removeSuffix("_sc").removeSuffix("_0"))

/** The place of a file of a package in its folder, with names that every file system accepts. */
internal fun placeOf(name: String): String = FileNames.partsInside(name).joinToString("/")

internal const val SENDER = "ps5.pkg-sender"

/** A button of a result that opens another tool with files. Null when the app does not have this tool. */
internal fun nextStep(toolId: String, label: String, files: List<StorageEntry>): ResultAction? =
    AppHost.tools.find(toolId)?.let { tool -> ResultAction(label, tool.icon) { AppHost.openTool(toolId, files) } }

/** The report of a check as result of a job. */
internal fun resultOf(report: CheckReport, actions: List<ResultAction>) =
    ToolResult(report.summary, stateOf(report.state), lines = report.lines.map { ResultLine(stateOf(it.state), it.name, it.text) }, actions = actions)

private fun stateOf(state: CheckState): ResultState = when (state) {
    CheckState.Right -> ResultState.Good
    CheckState.Warning -> ResultState.Warning
    CheckState.Wrong -> ResultState.Bad
    CheckState.Unknown -> ResultState.Unknown
}

/** Runs work for the page itself, without lines in the log. The log is for the jobs of the user. */
internal fun <T> readQuietly(operation: Operation, work: (Operation) -> T): T {
    val quiet = Operation()
    return operation.guard(Closeable(quiet::cancel)) { work(quiet) }
}

/** Common parts of the tools that read packages and write into the folder "Packages". */
internal abstract class PackageTool(info: ToolInfo) : Tool(info) {
    /** Why the last job has failed, for the place on the page that it belongs to. The panel does not repeat it. */
    protected fun takeError(): String? {
        val message = result?.message.takeIf { job?.state == JobState.Failed }
        result = null
        log.clear()
        return message
    }

    /** The folder "Packages" when it exists already. */
    private fun findPackages(): StorageFolder? = AppHost.output.find()?.find(PACKAGES) as? StorageFolder

    /**
     * Files that are in the way of new ones.
     * @property isLocked True when they belong to another app, for example to an earlier installation of this one. The app cannot replace them.
     * @property free Name of a new folder.
     */
    protected class Taken(val title: String, val question: String, val isLocked: Boolean, val free: String)

    /** The name of the folder for new files: [name], or a free one when the old files stay. Null when the user cancels. */
    protected suspend fun folderFor(name: String, find: (Operation) -> Taken?): String? {
        val found = load(t("Reading the folder")) { listOfNotNull(find(it)) } ?: return null
        val taken = found.firstOrNull() ?: return name
        if (taken.isLocked) return taken.free
        return when (AppHost.dialogs.askToReplace(taken.title, taken.question, taken.free)) {
            Existing.Replace -> name
            Existing.KeepBoth -> taken.free
            null -> null
        }
    }

    /**
     * The folder below "Packages" for files of a package.
     * @param files The paths of the new files.
     * @param isAll True for the complete content of a package, which does not belong between other files.
     */
    protected suspend fun folderFor(name: String, files: List<String>, isAll: Boolean): String? = folderFor(name) { operation ->
        findPackages()?.let { packages -> packages.find(name)?.let { old -> findTaken(old, files, isAll, operation) { packages.uniqueName(name, isFolder = true) } } }
    }

    private fun findTaken(old: StorageEntry, files: List<String>, isAll: Boolean, operation: Operation, free: () -> String): Taken? {
        if (old !is StorageFolder || old.hasLocked(files)) return Taken("", "", isLocked = true, free())
        if (isAll) {
            if (!old.isFilled(operation)) return null
            return Taken(t("Folder is not empty"), t("{0} already contains files. New files are added. Files with the same name are replaced.", old.location), isLocked = false, free())
        }
        // One look at the whole folder. A search for each file would take minutes with a hundred thousand files.
        val wanted = files.mapTo(HashSet()) { placeOf(it).lowercase() }
        val count = old.walk(operation).count { (path, _) -> path.lowercase() in wanted }
        if (count == 0) return null
        return Taken(t("Replace files"), t(count, "{0} of the files is already in {1}. Replace it?", "{0} of the files are already in {1}. Replace them?", count, old.location), isLocked = false, free())
    }

    /** True when another app owns files with these names. Android hides them in lists of files, but finds them by their name. */
    private fun StorageFolder.hasLocked(files: List<String>): Boolean = this is DiskFolder && files.take(MOST_CHECKS).any { DiskFile(File(file, placeOf(it))).isLocked }

    protected fun StorageFolder.isFilled(operation: Operation): Boolean = walk(operation).any { it.second is StorageFile }

    /** The name for a new package in the folder "Packages". Null when the user cancels. */
    protected suspend fun packageName(name: String): String? = newName(name) { findPackages() }

    /**
     * The name for a new file. The user decides about another file with this name, only one with the same content needs no question.
     * @param data The content when it is known already.
     */
    private suspend fun newName(name: String, data: ByteArray? = null, folder: () -> StorageFolder?): String? = try {
        AppHost.dialogs.nameFor(withContext(Dispatchers.IO) { folder() }, name, { place -> place.find(name)?.takeUnless { data != null && it.has(data) } })
    } catch (error: Exception) {
        showError(error)
        null
    }

    /** Saves a small file that the page has already into the folder of a package. */
    protected suspend fun saveSmall(folder: String, name: String, data: ByteArray, title: String, actions: (StorageFile) -> List<ResultAction> = { emptyList() }) {
        val free = newName(name, data) { findPackages()?.find(folder) as? StorageFolder } ?: return
        perform(title, JobKind.Short) {
            val file = packagesFolder().folder(folder).write(free, data)
            ToolResult(t("{0} was saved.", free), files = listOf(file), actions = actions(file))
        }
    }

    /** True for a file of this app with this content. */
    protected fun StorageEntry.has(data: ByteArray): Boolean = this is StorageFile && !isLocked && size == data.size.toLong() && open().use { it.readAt(0, data.size) }.contentEquals(data)

    private companion object {
        /** The files of one job have the same owner, so not every file needs a check. */
        const val MOST_CHECKS = 5000
    }
}
