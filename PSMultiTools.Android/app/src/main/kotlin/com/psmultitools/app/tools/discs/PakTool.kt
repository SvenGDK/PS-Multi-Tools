package com.psmultitools.app.tools.discs

import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.runtime.Composable
import com.psmultitools.app.jobs.JobKind
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.FileInput
import com.psmultitools.app.ui.FileState
import com.psmultitools.app.ui.FolderState
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.onlyFiles
import com.psmultitools.core.discs.ExistingFiles
import com.psmultitools.core.discs.JobOutcome
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.JobFolder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.ps2.ArchiveRow
import com.psmultitools.core.ps2.PakJobs
import com.psmultitools.core.text.t

/** PAK archives of PS2 utility discs and PSX update discs. */
internal class PakTool(info: ToolInfo) : ArchiveTool(info) {
    private val manifest = FileState()
    private val source = FolderState()

    override fun open(files: List<StorageEntry>) {
        if (!isFree()) return
        val list = files.onlyFiles().firstOrNull { FileNames.extension(it.name) in manifests } ?: return super.open(files)
        show(isCreating = true)
        manifest.set(list)
        name.set(PakJobs.archiveName(list.name))
    }

    override fun readRows(file: StorageFile): List<ArchiveRow> = PakJobs.read(file)

    override fun folderNameOf(archive: String): String = PakJobs.folderName(archive)

    override fun existing(file: StorageFile, folder: StorageFolder, selection: Set<Int>?, operation: Operation): ExistingFiles? = PakJobs.existing(file, folder, selection, operation)

    override fun extract(file: StorageFile, folder: JobFolder, selection: Set<Int>?, operation: Operation): JobOutcome = PakJobs.extract(file, folder, selection, operation)

    private fun saveManifest() = start {
        val file = archiveFile ?: return@start
        val target = chooseName(PakJobs.manifestName(file.name)) ?: return@start
        write(t("Saving {0}", target), kind = JobKind.Short) { _, folder -> PakJobs.saveManifest(file, folder, target) }
    }

    override fun create() = start {
        val list = manifest.require()
        val folder = source.require()
        if (list == null || folder == null) {
            calls++
            return@start
        }
        val wanted = name.require(".pak") ?: return@start
        val target = chooseName(wanted) ?: return@start
        write(t("Creating {0}", target)) { operation, output -> PakJobs.create(list, folder, output, target, operation) }
    }

    @Composable
    override fun ColumnScope.ArchiveActions() {
        SecondaryButton(t("Save manifest"), AppIcons.ScrollText, enabled = !isLocked, onClick = ::saveManifest)
        Hint(t("Saves the list of files that is needed to create the archive again"))
    }

    @Composable
    override fun ColumnScope.CreateFields() {
        FileInput(
            manifest, t("Manifest"),
            t("Text file with one line per file: path, semicolon and four letters, for example \"IMG/LOGO.GF;DATA\". \"Save manifest\" writes such a file for an existing archive."),
            !isLocked, canClear = true,
        ) { file -> if (file != null) name.set(PakJobs.archiveName(file.name)) }
        FolderChoice(source, t("Folder with the files"), t("The paths in the manifest start here."), !isLocked, manifest.file)
    }

    private companion object {
        val manifests = setOf(".txt", ".lst", ".csv")
    }
}
