package com.psmultitools.app.tools.packages

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.psmultitools.app.jobs.JobKind
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.GroupTitle
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.ListPage
import com.psmultitools.app.ui.OutputRow
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.onlyFiles
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.Counts
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t

/** The page that extracts a package: the file, its card, the options of the tool, and a list for those who only need some of the files. */
internal abstract class ExtractorTool(info: ToolInfo) : PackageTool(info) {
    protected val source = PackageState()
    protected val passcode = PasscodeState(::update)

    protected var card by mutableStateOf<PackageCard?>(null)
        private set

    /** All files of the package, null until the page has read them. */
    private var content by mutableStateOf<FileList?>(null)
    private var isListShown by mutableStateOf(false)

    /** An option has changed while the page was reading the files. */
    private var isOutdated = false

    /** Parts of the package are missing, and the files are in them. */
    private val isIncomplete: Boolean get() = source.value?.problem != null && card?.isLocked != true

    /** False when the app cannot extract the files. The page says why. */
    private val isReadable: Boolean get() = card != null && passcode.problem == null && passcode.error == null && !isIncomplete

    /** Fields stay usable while the page only reads. */
    protected val isWorking: Boolean get() = isBusy && job?.kind != JobKind.Short

    @get:Composable
    protected abstract val label: String

    /** A sentence below the field for the package. */
    @get:Composable
    protected open val help: String get() = t("A split package has several files. Choose all of them, or their folder.")

    /** Reads what the page shows of the package. Runs on a worker thread and fails with the reason why the package does not belong here. */
    protected abstract fun read(chosen: ChosenPackage): PackageCard

    /** Lists the files for the selection. Runs on a worker thread. */
    protected abstract fun list(chosen: ChosenPackage, operation: Operation): List<ListedFile>

    /**
     * Writes the files. Runs on a worker thread.
     * @param paths The chosen files, null for all.
     * @param target Creates the folder. The tool calls it after opening the package, so a wrong passcode leaves no empty folder.
     */
    protected abstract fun extract(chosen: ChosenPackage, paths: Set<String>?, operation: Operation, target: () -> StorageFolder): ToolResult

    /** The place of a file in the new folder. */
    protected open fun targetOf(path: String): String = path

    /** Inputs between the card and the button. */
    @Composable
    protected open fun Options() {
    }

    override fun open(files: List<StorageEntry>) = launch {
        if (!isFree() || !source.choose(files.onlyFiles())) return@launch
        val chosen = source.value ?: return@launch
        card = null
        content = null
        isListShown = false
        passcode.clear()
        card = load(t("Reading {0}", chosen.file.name)) { read(chosen) }
        // An error about the chosen file belongs to its field.
        if (card == null) source.error = takeError() else if (!isIncomplete) readFiles()
        passcode.judge()
    }

    private suspend fun readFiles() {
        do {
            val chosen = source.value ?: return
            isOutdated = false
            content = null
            val read = load(t("Reading the files")) { operation -> readQuietly(operation) { FileList(list(chosen, it)) } }
            passcode.problem = if (read == null) takeError() else null
            content = read
        } while (isOutdated)
    }

    /** Reads the files again after a change of an option. */
    protected fun update() {
        isOutdated = true
        if (!isBusy && !isIncomplete) launch { readFiles() }
    }

    private fun showFiles() = launch {
        if (content == null) readFiles()
        isListShown = content != null
    }

    /** Extracts the selected files, or all of them without a selection. */
    private fun start() = launch {
        val chosen = source.require() ?: return@launch
        val paths = content?.chosen?.takeIf { it.isNotEmpty() }?.mapTo(HashSet()) { it.path }
        val files = paths?.toList() ?: content?.files.orEmpty().map { it.path }
        val name = folderFor(folderNameOf(chosen.file.name), files.map(::targetOf), isAll = true) ?: return@launch
        val done = perform(t("Extracting the package")) { operation -> extract(chosen, paths, operation) { packagesFolder().folder(name) } }
        if (done != null) content?.clear()
    }

    @Composable
    override fun Page() {
        val list = content.takeIf { isListShown }
        ListPage(
            this,
            if (list == null) null else ({ state ->
                item("files.title") {
                    Column(Modifier.padding(bottom = 8.dp)) {
                        GroupTitle(t("Files"))
                        Hint(t("Select the files that you need. Without a selection the app extracts everything."))
                    }
                }
                fileRows(list, state, !isBusy)
            }),
            bar = { if (list != null) SelectionBar(list, t("Extract"), AppIcons.PackageOpen, !isBusy && isReadable, ::start) },
        ) {
            AppCard { PackageField(source, label, !isBusy, help, ::open) }
            card?.let { shown ->
                GameCard(shown.head) { content?.let { Hint(Texts.titled(t("Unpacked"), Texts.listOf(listOf(Counts.files(it.files.size), ByteSize.format(it.size))))) } }
                shown.warning?.let { WarningNotice(it) }
                // An incomplete package gives an error for its files, too. One message is enough then.
                passcode.notice?.let { if (shown.warning == null || passcode.isNeeded) WarningNotice(it) }
                Options()
            }
            AppCard {
                OutputRow(!isBusy)
                source.value?.let {
                    val target = "$PACKAGES/${folderNameOf(it.file.name)}"
                    if (card != null) Hint(t("The files go into the folder {0}.", target))
                }
                PrimaryButton(t("Extract"), AppIcons.PackageOpen, Modifier.fillMaxWidth(), !isBusy && (source.value == null || isReadable), ::start)
                if (isReadable && !isListShown) SecondaryButton(t("Choose files"), AppIcons.ListChecks, enabled = !isBusy, onClick = ::showFiles)
            }
        }
        if (list != null) FileListEffects(list)
    }
}
