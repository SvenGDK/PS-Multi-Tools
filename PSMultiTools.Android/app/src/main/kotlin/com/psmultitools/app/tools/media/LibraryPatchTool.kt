package com.psmultitools.app.tools.media

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import com.psmultitools.app.AppHost
import com.psmultitools.app.shell.nameFor
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.tools.packages.WarningNotice
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.ChipChoice
import com.psmultitools.app.ui.DetailList
import com.psmultitools.app.ui.FileInput
import com.psmultitools.app.ui.FileState
import com.psmultitools.app.ui.FolderInput
import com.psmultitools.app.ui.FolderState
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.Notice
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.Section
import com.psmultitools.app.ui.SwitchRow
import com.psmultitools.app.ui.TextInput
import com.psmultitools.app.ui.onlyFiles
import com.psmultitools.core.DetailRow
import com.psmultitools.core.formats.BpsPatch
import com.psmultitools.core.formats.LibcPatch
import com.psmultitools.core.io.FileChecksums
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.describe
import com.psmultitools.core.ps5.LibraryPatcher
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Patches decrypted libraries with BPS files, creates such files and has the libc patch for firmware 6.xx. */
internal class LibraryPatchTool(info: ToolInfo) : Tool(info) {
    private enum class Work { Apply, Libc, Create }

    /** Size and checksums of the chosen library. */
    private class Facts(val size: Long, val sums: FileChecksums)

    private var work by mutableStateOf(Work.Apply)
    private val library = FileState()
    private val patch = FileState()
    private val changed = FileState()

    /** Where the patched library goes. Without a choice this is a folder of the app. */
    private val folder = FolderState()
    private var keepsOriginal by mutableStateOf(true)
    private var name by mutableStateOf("")

    /** Null until the app has read the library. */
    private var facts by mutableStateOf<Facts?>(null)
    private var reading: Operation? = null

    /** The chosen patch, null until the app has read it. */
    private var opened by mutableStateOf<BpsPatch?>(null)

    /** Null while one of the files is missing. */
    private val fits: Boolean?
        get() {
            val patch = opened ?: return null
            val facts = facts ?: return null
            return facts.size == patch.sourceSize && facts.sums.crc32 == patch.sourceCrc
        }

    private val usualFolder: String get() = "${AppHost.output.label}/$OUTPUT"

    override fun open(files: List<StorageEntry>) {
        if (!isFree()) return
        forget()
        for (file in files.onlyFiles()) {
            if (FileNames.extension(file.name) == ".bps") {
                work = Work.Apply
                patch.set(file)
                readPatch(file)
            } else {
                library.set(file)
                readLibrary(file)
            }
        }
    }

    private fun choose(value: Work) {
        if (value == work) return
        work = value
        forget()
    }

    /** The last result says nothing about files that the user chooses now. */
    private fun forget() {
        result = null
        log.clear()
    }

    private fun readLibrary(file: StorageFile) = launch {
        reading?.cancel()
        val operation = Operation()
        reading = operation
        facts = null
        name = FileNames.stem(file.name) + ".bps"
        try {
            facts = withContext(Dispatchers.IO) {
                LibraryPatcher.check(file)
                Facts(file.size, file.open().use { FileChecksums.of(it, operation) })
            }
        } catch (_: CancellationException) {
            // The user has chosen another file.
        } catch (error: Exception) {
            if (library.file === file) library.error = describe(error)
        }
    }

    private fun readPatch(file: StorageFile) = launch {
        opened = null
        try {
            val read = withContext(Dispatchers.IO) { BpsPatch.open(file) }
            if (patch.file === file) opened = read
        } catch (error: Exception) {
            if (patch.file === file) patch.error = describe(error)
        }
    }

    private fun start() = launch {
        val library = library.require()
        val second = when (work) {
            Work.Apply -> patch.require()
            Work.Create -> changed.require()
            Work.Libc -> library
        }
        if (library == null || second == null) return@launch
        if (work == Work.Create) createPatch(library, second) else applyPatch(library, second.takeIf { work == Work.Apply })
    }

    /** @param patch Null for the libc patch. */
    private suspend fun applyPatch(library: StorageFile, patch: StorageFile?) {
        val chosen = folder.folder
        var replaced: StorageFile? = null
        perform(t("Patching the library")) { operation ->
            LibraryPatcher.check(library)
            val target = chosen ?: AppHost.output.open().folder(OUTPUT)
            val isOwnFolder = target.contains(library, operation)
            val keeps = keepsOriginal && chosen != null
            // The app can replace the library itself without a question when it keeps a copy. Without a match, it replaces nothing.
            val isUseless = if (patch == null) library.open().use { LibcPatch.isApplied(it, operation) } else fits == false
            val name = if (isUseless || isOwnFolder && keeps) library.name else freeName(target, library.name, operation)
            val source = if (name == library.name) library else NamedFile(library, name)
            val keepsCopy = keeps && name == library.name
            val outcome = if (patch == null) LibraryPatcher.applyLibcPatch(source, target, keepsCopy, operation) else LibraryPatcher.applyPatch(source, patch, target, keepsCopy, operation)
            if (isOwnFolder && name == library.name) replaced = outcome.files.filterIsInstance<StorageFile>().firstOrNull()
            outcome.toResult()
        }
        // The patched library has taken the place of the chosen one, and a patch only fits once.
        replaced?.let {
            this.library.set(it)
            readLibrary(it)
            this.patch.set(null)
            opened = null
        }
    }

    private suspend fun createPatch(original: StorageFile, changed: StorageFile) {
        val wanted = FileNames.clean(name.trim()).removeSuffix(".bps").ifEmpty { FileNames.stem(original.name) } + ".bps"
        perform(t("Creating the patch")) { operation ->
            val target = AppHost.output.open().folder(OUTPUT)
            LibraryPatcher.createPatch(original, changed, target, freeName(target, wanted, operation), operation).toResult()
        }
    }

    /** Asks when the folder has a file with this name. */
    private fun freeName(folder: StorageFolder, name: String, operation: Operation): String = AppHost.dialogs.ask(operation) { nameFor(folder, name) } ?: throw CancellationException()

    /** True when the folder has the library itself, and not only a file with the same name. */
    private fun StorageFolder.contains(library: StorageFile, operation: Operation): Boolean {
        fun sumOf(file: StorageFile) = file.open().use { FileChecksums.of(it, operation) }.sha1
        val known = find(library.name) as? StorageFile ?: return false
        return known.size == library.size && sumOf(known) == sumOf(library)
    }

    @Composable
    override fun Page() = FormPage(
        this,
        {
            Choice()
            Files()
        },
        { Target() },
    )

    @Composable
    private fun Choice() = AppCard {
        ChipChoice(work, Work.entries, ::choose, enabled = !isBusy) {
            when (it) {
                Work.Apply -> t("Apply a patch")
                Work.Libc -> t("libc patch for 6.xx")
                Work.Create -> t("Create a patch")
            }
        }
        if (work == Work.Libc) Hint(t("Replaces a function in the libc.prx of a game. Firmware 6.xx does not have this function."))
    }

    @Composable
    private fun Files() = Section(t("Files")) {
        FileInput(library, if (work == Work.Create) t("Original library") else t("Decrypted library"), t("Signed libraries have to be decrypted on the console first."), !isBusy) { file -> forget(); file?.let(::readLibrary) }
        facts?.sums?.let { DetailList(listOf(DetailRow("CRC-32", it.crc32Text), DetailRow("MD5", it.md5), DetailRow("SHA-1", it.sha1))) }
        if (work == Work.Create) FileInput(changed, t("Changed library"), enabled = !isBusy) { forget() }
        if (work != Work.Apply) return@Section
        FileInput(patch, t("BPS patch"), enabled = !isBusy) { file -> forget(); file?.let(::readPatch) }
        val made = opened ?: return@Section
        DetailList(listOf(DetailRow(t("Made for"), t("a file with {0} bytes and CRC-32 {1}", Texts.number(made.sourceSize), BpsPatch.crcText(made.sourceCrc)))))
        when (fits) {
            true -> Notice(t("The patch fits this library."), AppIcons.CircleCheck, palette.ok, palette.okSoft)
            false -> WarningNotice(t("The patch is made for another file."))
            null -> Unit
        }
    }

    @Composable
    private fun Target() = Section(t("Result")) {
        if (work == Work.Create) {
            TextInput(name, { name = it }, t("Save the patch as"), help = usualFolder, enabled = !isBusy, isCode = true)
            PrimaryButton(t("Create patch"), AppIcons.Puzzle, Modifier.fillMaxWidth(), !isBusy, ::start)
            return@Section
        }
        FolderInput(folder, t("Save the patched library to"), if (folder.folder == null) t("Empty: the folder {0} is used.", usualFolder) else "", !isBusy, canClear = folder.folder != null)
        // The result replaces a library in the folder of a game. The folder of the app has no original.
        if (folder.folder != null) SwitchRow(keepsOriginal, { keepsOriginal = it }, t("Keep the original as name_unpatched.bak"), enabled = !isBusy)
        PrimaryButton(t("Apply patch"), AppIcons.Puzzle, Modifier.fillMaxWidth(), !isBusy, ::start)
    }

    private companion object {
        const val OUTPUT = "Patched libraries"
    }
}

/** A file under another name, because the patcher names its result like the library. */
private class NamedFile(file: StorageFile, override val name: String) : StorageFile by file
