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
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.CheckRow
import com.psmultitools.app.ui.ErrorText
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.OutputRow
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.Section
import com.psmultitools.app.ui.ToolPage
import com.psmultitools.app.ui.onlyFiles
import com.psmultitools.core.formats.FileInspector
import com.psmultitools.core.formats.FileKind
import com.psmultitools.core.io.Counts
import com.psmultitools.core.io.PendingFile
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.requireSpace
import com.psmultitools.core.packages.PackageMerger
import com.psmultitools.core.packages.PackageSet
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t

/** Gives a new file another name than the one that [PackageMerger] chooses. */
private class NamedOutput(private val folder: StorageFolder, private val fileName: String) : StorageFolder by folder {
    override fun create(name: String): PendingFile = folder.create(fileName)
}

/** Joins the parts of split PS4 and PS5 packages. */
internal class PackageMergerTool(info: ToolInfo) : PackageTool(info) {
    /** A split package and what the page knows about its content. */
    private class Found(val set: PackageSet, val head: GameHead?)

    /** The folder with the parts, null when the user has chosen the files themselves. */
    private var folder by mutableStateOf<StorageFolder?>(null)
    private var found by mutableStateOf(emptyList<Found>())
    private var chosen by mutableStateOf(emptySet<String>())
    private var error by mutableStateOf<String?>(null)

    private val chosenSets: List<PackageSet> get() = found.map { it.set }.filter { it.name in chosen }

    override fun open(files: List<StorageEntry>) = launch {
        val first = files.firstOrNull() ?: return@launch
        if (isFree()) search(first as? StorageFolder, files.onlyFiles())
    }

    /** Looks for split packages in a folder or in chosen files. */
    private suspend fun search(source: StorageFolder?, files: List<StorageFile>, keepsChoice: Boolean = false) {
        error = null
        // The user can choose missing parts later. The parts of another package replace the ones before.
        val before = if (source == null) found.flatMap { it.set.parts } else emptyList()
        val sets = load(t("Reading the files")) { operation ->
            (if (source != null) PackageMerger.find(source) else PackageMerger.find(ChosenPackage.complete(files, before))).sets.map { set ->
                operation.throwIfCancelled()
                Found(set, readHead(set))
            }
        }
        if (sets == null) {
            error = takeError()
            return
        }
        if (sets.isEmpty()) {
            error = if (source != null) t("There are no split packages in this folder.") else t("These files are not parts of a split package. The names of parts end with _0.pkg, _1.pkg and _sc.pkg.")
            if (source == null) return
        }
        folder = source
        found = sets
        val usable = sets.filter { it.set.problem == null }.mapTo(HashSet()) { it.set.name }
        chosen = if (keepsChoice) usable intersect chosen else usable
    }

    private fun readHead(set: PackageSet): GameHead? = try {
        cardOf(ChosenPackage.of(set)).head
    } catch (_: UserException) {
        // Without the last part a package has no readable details.
        null
    }

    private fun start() = launch {
        if (found.isEmpty()) {
            if (error == null) error = t("Choose the parts of a package.")
            return@launch
        }
        // Downloads can have finished since the choice of the folder.
        folder?.let { search(it, emptyList(), keepsChoice = true) }
        val sets = chosenSets
        if (sets.isEmpty()) {
            if (error == null) error = t("Select at least one package.")
            return@launch
        }
        val names = sets.map { packageName(it.outputName) ?: return@launch }
        perform(t("Merging packages")) { operation ->
            val target = packagesFolder()
            val total = sets.sumOf { it.size }
            target.requireSpace(total)
            var done = 0L
            val merged = sets.mapIndexed { index, set ->
                operation.log(set.name)
                val part = operation.part(done.toDouble() / total, (done + set.size).toDouble() / total)
                done += set.size
                PackageMerger.merge(set, NamedOutput(target, names[index]), part)
            }
            val count = sets[0].parts.size
            ToolResult(
                if (sets.size > 1) t(sets.size, "{0} package was merged.", "{0} packages were merged.", sets.size)
                else t(count, "{0} part was merged into {1}.", "{0} parts were merged into {1}.", count, merged[0].name),
                files = merged,
                actions = listOfNotNull(
                    nextStep("pkg.info", t("Show package"), merged),
                    if (merged.size == 1 && FileInspector.identify(merged[0]) == FileKind.Ps5Package) nextStep("ps5.pkg.check", t("Check package"), merged) else null,
                    nextStep(SENDER, t("Send to console"), merged),
                ),
            )
        }
    }

    @Composable
    override fun Page() = ToolPage(this) {
        val pickers = rememberPickers({ error = it }, ::open) { open(listOf(it)) }
        val parts = found.flatMap { it.set.parts }
        val place = folder
        AppCard {
            SourceField(
                t("Parts"),
                AppIcons.Combine,
                if (place != null) place.name else if (parts.isEmpty()) null else Counts.files(parts.size),
                if (place != null) place.location else Texts.listOf(parts.map { it.name }),
                error,
                if (found.isEmpty()) t("Games and updates from the store come as name_0.pkg, name_1.pkg and name_sc.pkg. Choose all parts of a package, or their folder. You do not have to rename any file.") else "",
                pickers,
                !isBusy,
                needsAll = true,
            )
        }
        when (found.size) {
            0 -> {}
            1 -> OnePackage(found[0])
            else -> Section(t("Packages")) { found.forEach { PackageRow(it) } }
        }
        AppCard {
            OutputRow(!isBusy)
            Hint(t("The files go into the folder {0}.", PACKAGES))
            // The page says above what is missing.
            PrimaryButton(t("Merge"), AppIcons.Merge, Modifier.fillMaxWidth(), !isBusy && (found.isEmpty() || chosen.isNotEmpty()), ::start)
        }
        val sender = AppHost.tools.find(SENDER)
        if (chosen.isNotEmpty() && !isBusy && result == null && sender != null) {
            InfoNotice(t("A console does not need the merged package. The PKG sender passes the parts on as one file.")) {
                SecondaryButton(t("Send to console"), sender.icon()) { AppHost.openTool(SENDER, chosenSets.flatMap { it.parts }) }
            }
        }
    }

    @Composable
    private fun OnePackage(shown: Found) {
        val set = shown.set
        GameCard(shown.head ?: GameHead(set.name, "", listOf(describe(set)), null)) {
            // The field names files already that the user has chosen one by one.
            if (folder != null) Hint(Texts.firstOf(set.parts.map { it.name }, 4))
            Problem(set)
        }
    }

    @Composable
    private fun PackageRow(shown: Found) = Column {
        val set = shown.set
        CheckRow(
            set.name in chosen,
            { chosen = if (it) chosen + set.name else chosen - set.name },
            shown.head?.title ?: set.name,
            text = if (shown.head == null) describe(set) else Texts.listOf(listOf(describe(set), set.name)),
            enabled = !isBusy && set.problem == null,
            leading = { PackageIcon(shown.head?.icon, AppIcons.Package, 44.dp) },
        )
        // In line with the title of the row.
        Column(Modifier.padding(start = 104.dp, end = 12.dp)) { Problem(set) }
    }

    @Composable
    private fun Problem(set: PackageSet) {
        ErrorText(set.problem ?: return)
        if (folder == null) Hint(missingHelp())
    }

    private fun describe(set: PackageSet): String = describeParts(set.parts.size, set.size)
}
