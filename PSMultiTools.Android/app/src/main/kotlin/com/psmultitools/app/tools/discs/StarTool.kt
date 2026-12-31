package com.psmultitools.app.tools.discs

import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.runtime.Composable
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.FolderState
import com.psmultitools.core.discs.ExistingFiles
import com.psmultitools.core.discs.JobOutcome
import com.psmultitools.core.io.JobFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.ps2.ArchiveRow
import com.psmultitools.core.ps2.StarJobs
import com.psmultitools.core.text.t

/** STAR packages of the PSX package manager. */
internal class StarTool(info: ToolInfo) : ArchiveTool(info) {
    private val source = FolderState()

    override fun readRows(file: StorageFile): List<ArchiveRow> = StarJobs.read(file)

    override fun folderNameOf(archive: String): String = StarJobs.folderName(archive)

    override fun existing(file: StorageFile, folder: StorageFolder, selection: Set<Int>?, operation: Operation): ExistingFiles? = StarJobs.existing(file, folder, selection, operation)

    /** A package with a damaged file stops there. The files before it are complete, so they stay. */
    override fun extract(file: StorageFile, folder: JobFolder, selection: Set<Int>?, operation: Operation): JobOutcome = try {
        StarJobs.extract(file, folder, selection, operation)
    } catch (error: UserException) {
        if (folder.fileCount == 0) throw error
        JobOutcome(error.message.orEmpty(), listOf(folder), isError = true)
    }

    override fun create() = start {
        val folder = source.require()
        if (folder == null) {
            calls++
            return@start
        }
        val wanted = name.require(".star") ?: return@start
        val target = chooseName(wanted) ?: return@start
        write(t("Creating {0}", target)) { operation, output -> StarJobs.create(folder, output, target, operation) }
    }

    @Composable
    override fun ColumnScope.CreateFields() =
        FolderChoice(source, t("Folder with the files"), t("metadata.xml and install.txt of a package belong directly in this folder."), !isLocked) { folder ->
            if (folder != null) name.set(StarJobs.archiveName(folder.name))
        }
}
