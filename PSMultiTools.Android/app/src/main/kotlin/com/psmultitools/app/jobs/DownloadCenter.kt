package com.psmultitools.app.jobs

import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.ui.graphics.vector.ImageVector
import com.psmultitools.app.AppHost
import com.psmultitools.app.shell.FileOpener
import com.psmultitools.app.shell.nameFor
import com.psmultitools.app.theme.*
import com.psmultitools.core.archives.ArchiveExtractor
import com.psmultitools.core.downloads.DownloadEntry
import com.psmultitools.core.downloads.FileDownload
import com.psmultitools.core.formats.FileInspector
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.Turns
import com.psmultitools.core.io.quietly
import com.psmultitools.core.io.uniqueName
import com.psmultitools.core.io.walk
import com.psmultitools.core.text.t
import java.util.WeakHashMap
import java.util.concurrent.CancellationException

/** Downloads files of the list and extracts archives, at most three at the same time. */
class DownloadCenter {
    private val turns = Turns(3)
    private val jobs = mutableStateMapOf<DownloadEntry, Job>()
    private val entries = WeakHashMap<Job, DownloadEntry>()

    /** The last job of an entry, null when there was none. */
    fun jobOf(entry: DownloadEntry): Job? = jobs[entry]

    fun entryOf(job: Job): DownloadEntry? = entries[job]

    fun start(entry: DownloadEntry) = run(entry, t(entry.title), { AppIcons.Download }) { operation -> turns.take(operation) { download(entry, operation) } }

    /** Removes the result of a finished job from the list. */
    fun close(entry: DownloadEntry) {
        if (jobs[entry]?.isActive == false) jobs.remove(entry)
    }

    private fun run(entry: DownloadEntry, title: String, icon: () -> ImageVector, work: (Operation) -> ToolResult) {
        if (jobs[entry]?.isActive == true) return
        val job = AppHost.jobs.start(ID, title, icon, JobKind.Work, JobLog(), ::onEnd, work)
        jobs[entry] = job
        entries[job] = entry
    }

    private fun onEnd(job: Job) {
        if (job.state == JobState.Cancelled) entries[job]?.let(::close)
        AppHost.onJobEnd(job)
    }

    private fun download(entry: DownloadEntry, operation: Operation): ToolResult {
        operation.begin(t("Connecting"))
        val found = AppHost.resolver.resolve(entry, AppHost.downloadServer, operation)
        val download = FileDownload()
        val remote = download.probe(found.url, operation)
        val folder = AppHost.output.open().folder(FOLDER)
        val name = AppHost.dialogs.ask(operation) { nameFor(folder, FileNames.clean(found.fileName ?: remote.fileName)) } ?: throw CancellationException()
        val file = download.download(found.url, folder, name, operation, found.sha256)
        val actions = buildList {
            if (ArchiveExtractor.isArchive(name)) add(ResultAction(t("Extract"), { AppIcons.FileArchive }) { extract(entry, file, folder) })
            if (hasTool(file)) add(ResultAction(t("Open with"), { AppIcons.Wrench }) { FileOpener.openEntries(listOf(file)) })
        }
        return ToolResult(t("{0} was downloaded.", found.titleOf(entry)), files = listOf(file), actions = actions)
    }

    private fun hasTool(file: StorageFile): Boolean = AppHost.tools.accepting(FileInspector.identify(file)).isNotEmpty()

    /** Extracts an archive into a new folder with its name, next to it. */
    private fun extract(entry: DownloadEntry, archive: StorageFile, folder: StorageFolder) = run(entry, t("Extract {0}", archive.name), { AppIcons.FileArchive }) { operation ->
        val target = folder.folder(folder.uniqueName(ArchiveExtractor.folderName(archive.name), isFolder = true))
        val count = try {
            ArchiveExtractor.extract(archive, target, operation)
        } catch (error: Throwable) {
            quietly { target.delete() }
            throw error
        }
        // Payloads, packages and other files that a tool of the app can use are one tap away.
        val usable = target.walk(operation).map { it.second }.filterIsInstance<StorageFile>().take(MOST_LOOKED_AT).filter(::hasTool).take(MOST_OFFERED).toList()
        ToolResult(
            t(count, "{0} file was extracted.", "{0} files were extracted.", count),
            files = listOf(target),
            actions = usable.map { file -> ResultAction(file.name, { AppIcons.Wrench }) { FileOpener.openEntries(listOf(file)) } },
        )
    }

    companion object {
        const val ID = "downloads"
        private const val FOLDER = "Downloads"
        private const val MOST_LOOKED_AT = 200
        private const val MOST_OFFERED = 6
    }
}
