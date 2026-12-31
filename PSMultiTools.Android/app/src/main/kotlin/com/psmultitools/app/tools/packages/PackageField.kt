package com.psmultitools.app.tools.packages

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.psmultitools.app.AppHost
import com.psmultitools.app.shell.DialogChoice
import com.psmultitools.app.storage.Documents
import com.psmultitools.app.theme.*
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.ChooseFiles
import com.psmultitools.app.ui.ChooseFolder
import com.psmultitools.app.ui.EmptyState
import com.psmultitools.app.ui.ErrorText
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.IconAction
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.Text
import com.psmultitools.app.ui.open
import com.psmultitools.app.ui.readFiles
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.PendingFile
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.RandomTarget
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.describe
import com.psmultitools.core.packages.PackageMerger
import com.psmultitools.core.packages.PackageSet
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Files that the user has chosen together. The system picker does not tell their folder, so they are all that the app knows of it. */
internal class ChosenFiles(private val files: List<StorageFile>) : StorageFolder {
    override val name: String get() = ""
    override val modified: Long get() = 0
    override val location: String get() = ""
    override val free: Long? get() = null

    override fun list(): List<StorageEntry> = files

    override fun folder(name: String): StorageFolder = throw UnsupportedOperationException()

    override fun create(name: String): PendingFile = throw UnsupportedOperationException()

    override fun rename(name: String): StorageEntry = throw UnsupportedOperationException()

    override fun delete() = throw UnsupportedOperationException()
}

/**
 * All parts of a split package as one file for reading, without a copy.
 * @param first The part whose place stands for all.
 * @param join Opens the parts as one.
 */
internal class JoinedFile(override val name: String, override val size: Long, private val first: StorageFile, private val join: () -> RandomSource) : StorageFile {
    override val modified: Long get() = first.modified
    override val location: String get() = first.location

    override fun open(): RandomSource = join()

    override fun edit(): RandomTarget = throw UnsupportedOperationException()

    override fun replace(data: ByteArray) = throw UnsupportedOperationException()

    override fun rename(name: String): StorageEntry = throw UnsupportedOperationException()

    override fun delete() = throw UnsupportedOperationException()
}

/**
 * A package that the user has chosen.
 * @property file The chosen file. For a split package this is the first part, or the last one when the first is missing.
 * @property parts All chosen parts of a split package in their order, else only [file].
 */
internal class ChosenPackage private constructor(val file: StorageFile, val parts: List<StorageFile>, private val set: PackageSet?) {
    val size: Long get() = parts.sumOf { it.size }

    /** True for a part without its neighbours. */
    val isLonelyPart: Boolean get() = parts.size == 1 && PackageMerger.isPart(file.name)

    /** Names the missing part. Null for a complete package. */
    val problem: String? get() = if (parts.size > 1) set?.problem else null

    /** What another tool gets to open the same package. */
    val entries: List<StorageEntry> get() = listOf(file) + parts.filter { it !== file }

    /** The complete package, also when it has several parts. Fails with the name of a missing part. */
    fun whole(): StorageFile {
        if (parts.size == 1 || set == null) return file
        set.problem?.let { throw UserException(it) }
        return JoinedFile("${set.name}.pkg", set.size, set.parts[0], set::open)
    }

    /** Reads the complete package, or what there is when parts are missing: the part with the details and the files next to it. Runs on a worker thread. */
    fun <T> read(block: (StorageFile, StorageFolder?) -> T): T {
        val missing = problem ?: return block(whole(), null)
        return try {
            block(file, ChosenFiles(parts))
        } catch (error: UserException) {
            throw UserException(missing, error)
        }
    }

    companion object {
        fun of(set: PackageSet): ChosenPackage {
            // The parts in the middle have no header. The last one has the details. The first of only two parts has no number in its name.
            val first = set.parts.first()
            return ChosenPackage(if (first.name.endsWith("_0.pkg", ignoreCase = true) || !PackageMerger.isPart(first.name)) first else set.parts.last(), set.parts, set)
        }

        /** Finds the packages in a list of files. The parts of a split package belong together. Runs on a worker thread. */
        fun find(files: List<StorageFile>): List<ChosenPackage> {
            val sets = PackageMerger.find(files).sets
            val others = files.filter { file -> sets.none { file in it } }
            return (sets.map(::of) + others.map { ChosenPackage(it, listOf(it), null) }).sortedBy { it.file.name.lowercase() }
        }

        /** Adds the parts of the last choice when the new files belong to the same packages. So the user can choose missing parts later. Runs on a worker thread. */
        fun complete(files: List<StorageFile>, before: List<StorageFile>): List<StorageFile> {
            val old = before.filter { part -> files.none { it.name.equals(part.name, ignoreCase = true) } }
            val sets = PackageMerger.find(files + old).sets.filter { set -> files.any { it in set } }
            return files + old.filter { part -> sets.any { part in it } }
        }

        private operator fun PackageSet.contains(file: StorageFile): Boolean = parts.any { it === file }
    }
}

/** The package that a tool works with. */
internal class PackageState {
    var value by mutableStateOf<ChosenPackage?>(null)
        private set
    var error by mutableStateOf<String?>(null)

    fun set(value: ChosenPackage?) {
        this.value = value
        error = null
    }

    /** The package, or null with an error at the field when there is none. */
    fun require(): ChosenPackage? {
        if (value == null) error = t("Choose a file.")
        return value
    }

    /** Takes over chosen files. False when there is nothing new. */
    suspend fun choose(files: List<StorageFile>): Boolean {
        set(choosePackage(files, value) ?: return false)
        return true
    }
}

/**
 * The package in a list of files. Asks the user when there are several.
 * @param before The open package. The user can choose its missing parts later.
 */
internal suspend fun choosePackage(files: List<StorageFile>, before: ChosenPackage?): ChosenPackage? {
    val packages = withContext(Dispatchers.IO) { ChosenPackage.find(ChosenPackage.complete(files, before?.parts.orEmpty())) }
    return if (packages.size < 2) packages.firstOrNull() else AppHost.dialogs.choose(t("Open a package"), packages.map { DialogChoice(it, it.file.name, describeParts(it)) })
}

/** The packages in a folder. An empty folder is an error for the user. */
internal suspend fun packagesIn(folder: StorageFolder): List<StorageFile> = withContext(Dispatchers.IO) {
    folder.list().filterIsInstance<StorageFile>().filter { it.name.endsWith(".pkg", ignoreCase = true) }.ifEmpty { throw UserException(t("No backups or packages were found in this folder.")) }
}

/** "3 parts, 1.2 GB" for a split package, else the size. */
internal fun describeParts(chosen: ChosenPackage): String = describeParts(chosen.parts.size, chosen.size)

internal fun describeParts(count: Int, size: Long): String = Texts.listOf(listOf(if (count > 1) t(count, "{0} part", "{0} parts", count) else null, ByteSize.format(size)))

/** Opens the system picker for several files or for a folder. */
internal class SourcePickers(val openFiles: () -> Unit, val openFolder: () -> Unit)

/** @param onError Gets the reason why the app has no access to the choice. */
@Composable
internal fun rememberPickers(onError: (String) -> Unit, onFiles: (List<StorageFile>) -> Unit, onFolder: (StorageFolder) -> Unit): SourcePickers {
    val files = rememberLauncherForActivityResult(ChooseFiles) { uris -> readFiles(uris, onError, onFiles) }
    val folder = rememberLauncherForActivityResult(ChooseFolder) { uri ->
        if (uri == null) return@rememberLauncherForActivityResult
        try {
            onFolder(Documents.folder(AppHost.context, uri))
        } catch (error: Exception) {
            onError(describe(error))
        }
    }
    return SourcePickers({ files.open(arrayOf("*/*")) }, { folder.open(null) })
}

/**
 * Shows chosen files or a folder. A tap on the field opens the usual way to choose them, the button at its end the other one.
 * @param name What the user has chosen, null while there is nothing.
 * @param needsAll True when one file is never enough.
 */
@Composable
internal fun SourceField(
    label: String,
    icon: ImageVector,
    name: String?,
    detail: String,
    error: String?,
    help: String,
    pickers: SourcePickers,
    enabled: Boolean = true,
    needsAll: Boolean = false,
    isFolderFirst: Boolean = false,
) = Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
    val chooseFile = if (needsAll) t("Choose files") else t("Choose file")
    val chooseFolder = t("Choose folder")
    Text(label, style = MaterialTheme.typography.labelLarge, color = palette.fgDim)
    Surface(shape = MaterialTheme.shapes.medium, color = palette.bgSunken, border = BorderStroke(1.dp, if (error == null) palette.lineStrong else palette.bad)) {
        Row(
            Modifier.clickable(enabled, onClickLabel = if (isFolderFirst) chooseFolder else chooseFile, onClick = if (isFolderFirst) pickers.openFolder else pickers.openFiles)
                .heightIn(min = 60.dp).padding(start = 14.dp, end = 6.dp, top = 8.dp, bottom = 8.dp),
            Arrangement.spacedBy(12.dp),
            Alignment.CenterVertically,
        ) {
            Icon(icon, null, Modifier.size(22.dp), if (name == null) palette.fgMuted else palette.accentText)
            Column(Modifier.weight(1f), Arrangement.spacedBy(1.dp)) {
                Text(
                    name ?: if (isFolderFirst) chooseFolder else chooseFile,
                    style = MaterialTheme.typography.bodyLarge, color = if (name == null) palette.fgMuted else palette.fg, maxLines = 2, overflow = TextOverflow.Ellipsis,
                )
                if (detail.isNotEmpty()) Hint(detail, maxLines = 1)
            }
            if (isFolderFirst) IconAction(AppIcons.Files, chooseFile, enabled = enabled, onClick = pickers.openFiles) else IconAction(AppIcons.FolderOpen, chooseFolder, enabled = enabled, onClick = pickers.openFolder)
        }
    }
    if (error != null) ErrorText(error)
    if (help.isNotEmpty()) Hint(help)
}

/**
 * Shows the chosen package. The user can choose the parts of a split package together, one after another or with their folder.
 * @param help A sentence for a field without a package, and for a single part.
 * @param onFiles Gets the chosen files, or the packages of a chosen folder.
 */
@Composable
internal fun PackageField(state: PackageState, label: String, enabled: Boolean = true, help: String = splitHelp(), onFiles: (List<StorageFile>) -> Unit) {
    val pickers = rememberPickers({ state.error = it }, onFiles) { folder ->
        AppHost.scope.launch {
            try {
                onFiles(packagesIn(folder))
            } catch (error: Exception) {
                state.error = describe(error)
            }
        }
    }
    val chosen = state.value
    SourceField(
        label,
        AppIcons.Package,
        chosen?.file?.name,
        if (chosen == null) "" else Texts.listOf(listOf(describeParts(chosen), chosen.file.location.substringBeforeLast('/', ""))),
        state.error ?: chosen?.problem,
        if (chosen == null || chosen.isLonelyPart) help else if (chosen.problem != null) missingHelp() else "",
        pickers,
        enabled,
    )
}

/** What a page about one package shows before it is open. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun OpenCard(title: String, text: String, pickers: SourcePickers, enabled: Boolean) = AppCard(padding = PaddingValues(0.dp)) {
    EmptyState(AppIcons.PackageSearch, title, text) {
        FlowRow(Modifier.padding(top = 6.dp), Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally), Arrangement.spacedBy(8.dp)) {
            PrimaryButton(t("Open file"), AppIcons.File, enabled = enabled, onClick = pickers.openFiles)
            SecondaryButton(t("Open folder"), AppIcons.FolderOpen, enabled = enabled, onClick = pickers.openFolder)
        }
        Text(splitHelp(), style = MaterialTheme.typography.bodySmall, color = palette.fgMuted, textAlign = TextAlign.Center)
    }
}

/** The buttons beside the title that open another package. */
@Composable
internal fun OpenActions(pickers: SourcePickers, enabled: Boolean) {
    IconAction(AppIcons.File, t("Open file"), enabled = enabled, onClick = pickers.openFiles)
    IconAction(AppIcons.FolderOpen, t("Open folder"), enabled = enabled, onClick = pickers.openFolder)
}

@Composable
private fun splitHelp(): String = t("A split package has several files. Choose all of them, or their folder.")

@Composable
internal fun missingHelp(): String = t("Choose the missing files as well. The app keeps the other parts.")

/** Names the missing part of an open package and lets the user add it. */
@Composable
internal fun MissingPart(problem: String, pickers: SourcePickers, enabled: Boolean) = WarningNotice(problem) {
    Hint(missingHelp())
    SecondaryButton(t("Choose files"), AppIcons.Files, enabled = enabled, onClick = pickers.openFiles)
}
