package com.psmultitools.app.tools.packages

import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.dp
import com.psmultitools.app.jobs.ResultState
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.ChipChoice
import com.psmultitools.app.ui.ChoiceInput
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.OutputRow
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.Section
import com.psmultitools.app.ui.TextInput
import com.psmultitools.app.ui.ToolPage
import com.psmultitools.app.ui.onlyFiles
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.Counts
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.packages.Ps5DiscBackup
import com.psmultitools.core.packages.Ps5DiscList
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import kotlin.math.ceil

/** Joins and checks the parts of a PS5 disc. */
internal class DiscBackupTool(info: ToolInfo) : PackageTool(info) {
    /** A backup whose parts are complete. */
    private class Opened(val list: Ps5DiscList, val card: PackageCard, val count: Int, val size: Long, val hasChecksums: Boolean, val contentId: String)

    /** The folder with the backup, null when the user has chosen the files themselves. */
    private var folder by mutableStateOf<StorageFolder?>(null)
    private var chosen by mutableStateOf(emptyList<StorageFile>())
    private var error by mutableStateOf<String?>(null)

    /** A disc can have more than one app. */
    private var lists by mutableStateOf(emptyList<Ps5DiscList>())
    private var opened by mutableStateOf<Opened?>(null)

    private var isJoining by mutableStateOf(true)
    private var name by mutableStateOf("")

    override fun open(files: List<StorageEntry>) = launch {
        val first = files.firstOrNull() ?: return@launch
        if (!isFree()) return@launch
        folder = first as? StorageFolder
        chosen = if (folder != null) emptyList() else complete(files.onlyFiles(), chosen)
        search()
    }

    /** Files that come later complete the ones that are there. A second list belongs to another backup. */
    private fun complete(added: List<StorageFile>, before: List<StorageFile>): List<StorageFile> {
        if (added.any(::hasListName) && before.any(::hasListName)) return added
        return (added + before.filter { old -> added.none { it.name.equals(old.name, ignoreCase = true) } }).sortedBy { it.name.lowercase() }
    }

    private fun hasListName(file: StorageFile) = file.name.equals("app.json", ignoreCase = true)

    private suspend fun search() {
        val place = folder ?: ChosenFiles(chosen)
        error = null
        opened = null
        lists = emptyList()
        val found = load(t("Reading the folder")) { Ps5DiscBackup.find(place, it) }
        when {
            found == null -> error = takeError()
            found.isEmpty() -> error = if (folder != null) t("There is no app.json with the parts of a package in this folder.") else t("There is no app.json with the parts of a package among these files.")
            else -> {
                lists = found
                show(found[0])
            }
        }
    }

    /** Opens one of the backups and suggests a name for its package. */
    private suspend fun show(list: Ps5DiscList) {
        error = null
        opened = null
        val read = load(t("Reading {0}", list.path)) {
            val backup = Ps5DiscBackup.open(list)
            val card = try {
                cardOf(JoinedFile("app.pkg", backup.size, backup.parts[0], backup::openPackage), null, describeParts(backup.parts.size, backup.size))
            } catch (_: UserException) {
                // A damaged part can hide the details. The check tells more about it.
                PackageCard(GameHead(list.path, "", emptyList(), null))
            }
            Opened(list, card, backup.parts.size, backup.size, backup.hasChecksums, backup.readContentId())
        }
        if (read == null) {
            error = takeError()
            return
        }
        opened = read
        name = read.contentId.ifEmpty { "disc" } + EXTENSION
    }

    private fun start() = launch {
        if (folder == null && chosen.isEmpty()) {
            error = t("Choose a folder.")
            return@launch
        }
        // The user can have copied parts since the choice of the folder.
        if (opened == null) search()
        val list = opened?.list ?: return@launch
        if (isJoining) join(list) else perform(t("Checking the parts")) { operation -> resultOf(Ps5DiscBackup.open(list).check(operation), emptyList()) }
    }

    private suspend fun join(list: Ps5DiscList) {
        val wanted = FileNames.clean(name.trim().ifEmpty { "disc" }).let { if (it.endsWith(EXTENSION, ignoreCase = true)) it else it + EXTENSION }
        val free = packageName(wanted) ?: return
        perform(t("Joining the parts")) { operation ->
            val backup = Ps5DiscBackup.open(list)
            val file = backup.join(packagesFolder(), free, operation)
            val count = backup.parts.size
            ToolResult(
                Texts.sentences(
                    t(count, "{0} part was joined ({1}).", "{0} parts were joined ({1}).", count, ByteSize.format(backup.size)),
                    if (backup.hasChecksums) t("All of them are undamaged.") else t("They were not checked, because app.crc is missing."),
                ),
                if (backup.hasChecksums) ResultState.Good else ResultState.Warning,
                listOf(file),
                actions = listOfNotNull(nextStep("ps5.pkg.viewer", t("Show package"), listOf(file)), nextStep(SENDER, t("Send to console"), listOf(file))),
            )
        }
    }

    @Composable
    override fun Page() = ToolPage(this) {
        val pickers = rememberPickers({ error = it }, ::open) { open(listOf(it)) }
        val place = folder
        AppCard {
            SourceField(
                t("Folder or drive"),
                AppIcons.Disc3,
                if (place != null) place.name else if (chosen.isEmpty()) null else Counts.files(chosen.size),
                if (place != null) place.location else Texts.listOf(chosen.map { it.name }),
                error,
                when {
                    opened != null -> ""
                    chosen.isNotEmpty() -> missingHelp()
                    else -> t("The drive with the disc, the copy of a complete disc, or the folder with app.json, app_0.pkg and app_sc.pkg. You can also choose all of these files together.")
                },
                pickers,
                !isBusy,
                needsAll = true,
                isFolderFirst = true,
            )
            val list = opened?.list ?: lists.firstOrNull()
            if (lists.size > 1 && list != null) ChoiceInput(list, lists, { launch { show(it) } }, t("App on the disc"), enabled = !isBusy) { it.path.substringBeforeLast('/', it.path) }
        }
        opened?.let { shown ->
            GameCard(shown.card.head) {
                if (!shown.hasChecksums) Hint(Texts.titled(t("Parts"), t("{0}, {1} in total, without checksums (app.crc)", shown.count, ByteSize.format(shown.size))))
            }
        }
        Section(t("What to do")) {
            ChipChoice(isJoining, listOf(true, false), { isJoining = it }, enabled = !isBusy, icon = { if (it) AppIcons.Merge else AppIcons.ShieldCheck }) { if (it) t("Join into one package") else t("Only check") }
            if (isJoining) {
                if (opened != null) NameInput()
                OutputRow(!isBusy)
                Hint(t("The files go into the folder {0}.", PACKAGES))
            } else {
                Hint(t("Reads all parts and compares them with the checksums of the disc. This writes no files."))
            }
            PrimaryButton(if (isJoining) t("Join") else t("Check"), if (isJoining) AppIcons.Merge else AppIcons.ShieldCheck, Modifier.fillMaxWidth(), !isBusy, ::start)
        }
    }

    /** The names have a content ID with 36 letters, so narrow screens and large letters need more lines. */
    @Composable
    private fun NameInput() = BoxWithConstraints {
        val lines = ceil(390.dp * LocalDensity.current.fontScale / maxWidth).toInt()
        TextInput(name, { name = it.replace("\n", "") }, t("Save the package as"), enabled = !isBusy, lines = lines.coerceIn(1, 3))
    }

    private companion object {
        const val EXTENSION = ".pkg"
    }
}
