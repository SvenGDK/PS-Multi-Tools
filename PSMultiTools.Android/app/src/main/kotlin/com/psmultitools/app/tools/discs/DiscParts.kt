package com.psmultitools.app.tools.discs

import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.DocumentsContract
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.unit.dp
import com.psmultitools.app.AppHost
import com.psmultitools.app.storage.DocumentPlace
import com.psmultitools.app.storage.Documents
import com.psmultitools.app.theme.*
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.ChooseFiles
import com.psmultitools.app.ui.ChooseFolder
import com.psmultitools.app.ui.ErrorText
import com.psmultitools.app.ui.FolderState
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.Notice
import com.psmultitools.app.ui.OutputRow
import com.psmultitools.app.ui.PickedRow
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.Text
import com.psmultitools.app.ui.TextInput
import com.psmultitools.app.ui.open
import com.psmultitools.app.ui.readFiles
import com.psmultitools.core.discs.MissingFilesException
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.describe
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import kotlinx.coroutines.delay

/** Opens the system picker for files. A tap chooses one, a long press the first one of several. */
@Composable
internal fun rememberFilesPicker(onError: (String) -> Unit, onFiles: (List<StorageFile>) -> Unit): () -> Unit {
    val picker = rememberLauncherForActivityResult(ChooseFiles) { uris -> readFiles(uris, onError, onFiles) }
    return { picker.open(arrayOf("*/*")) }
}

/** Opens the system picker for a folder. It starts in the folder of a file when the app knows its place. */
@Composable
internal fun rememberFolderPicker(onError: (String) -> Unit, near: StorageEntry? = null, onFolder: (StorageFolder) -> Unit): () -> Unit {
    val picker = rememberLauncherForActivityResult(ChooseFolder) { uri ->
        if (uri != null) {
            try {
                Documents.keepAccess(AppHost.context, uri)
                onFolder(Documents.folder(AppHost.context, uri))
            } catch (error: Exception) {
                onError(describe(error))
            }
        }
    }
    return { picker.open((near as? DocumentPlace)?.folderUri) }
}

/**
 * The field for a folder that belongs to a file. The system picker starts in the folder of this file.
 * @param near The file, null before the user has chosen it.
 */
@Composable
internal fun FolderChoice(
    state: FolderState,
    label: String,
    help: String,
    enabled: Boolean,
    near: StorageEntry? = null,
    onChange: (StorageFolder?) -> Unit = {},
) = Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
    val folder = state.folder
    val pick = rememberFolderPicker({ state.error = it }, near) {
        state.set(it)
        onChange(it)
    }
    Text(label, style = MaterialTheme.typography.labelLarge, color = palette.fgDim)
    PickedRow(AppIcons.Folder, folder?.name, folder?.location.orEmpty(), t("Choose folder"), state.error != null, enabled, { state.clear(); onChange(null) }, pick)
    if (state.error == null) Hint(help) else ErrorText(state.error)
}

/** Size and folder of a file, and how many files the user has chosen with it. The size is that of all of them, because a CUE sheet itself is tiny. */
internal fun placeOf(file: StorageFile, others: List<StorageFile>): String {
    val count = others.size + 1
    val size = ByteSize.format(file.size + others.sumOf { it.size })
    return Texts.listOf(listOf(size, file.location.substringBeforeLast('/', ""), if (count == 1) null else t(count, "{0} selected", "{0} selected", count)))
}

/**
 * The field for a file that may need others next to it. The user can choose all of them at once. When some are missing, the field asks for them.
 * @param onFiles The user has chosen another file, maybe with others.
 * @param onChange Something about the present file has changed, or the user has removed it.
 */
@Composable
internal fun SourceInput(state: SourceState, label: String, help: String, enabled: Boolean, onFiles: (List<StorageFile>) -> Unit, onChange: () -> Unit) {
    val pick = rememberFilesPicker({ state.error = it }, onFiles)
    val file = state.file
    Called(state.calls, { state.calls = 0 }) {
        Text(label, style = MaterialTheme.typography.labelLarge, color = palette.fgDim)
        val detail = file?.let { placeOf(it, state.others.filter { other -> other !== it }) }.orEmpty()
        PickedRow(AppIcons.Disc3, file?.name, detail, t("Choose file"), state.error != null, enabled, { state.set(null); onChange() }, pick)
        if (state.error != null) ErrorText(state.error) else if (file == null) Hint(help)
        state.missing?.let { MissingFiles(it, file, state.folder == null, enabled, { folder -> state.use(folder); onChange() }) { files -> state.add(files); onChange() } }
    }
}

/** Content that the page scrolls to when the user has to do something there. */
@Composable
internal fun Called(calls: Int, onDone: () -> Unit, content: @Composable ColumnScope.() -> Unit) {
    val place = remember { BringIntoViewRequester() }
    Column(Modifier.bringIntoViewRequester(place), Arrangement.spacedBy(6.dp), content = content)
    LaunchedEffect(calls) {
        if (calls == 0) return@LaunchedEffect
        delay(100)
        place.bringIntoView()
        onDone()
    }
}

/**
 * Says which files are missing and lets the user choose them or their folder.
 * @param near The file that needs them.
 * @param isUnseen True when the app only got this file and does not know its folder.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun MissingFiles(missing: MissingFilesException, near: StorageFile?, isUnseen: Boolean, enabled: Boolean, onFolder: (StorageFolder) -> Unit, onFiles: (List<StorageFile>) -> Unit) {
    var error by remember(missing) { mutableStateOf<String?>(null) }
    val pickFolder = rememberFolderPicker({ error = it }, near, onFolder)
    val pickFiles = rememberFilesPicker({ error = it }, onFiles)
    val refused = refusedFolder((near as? DocumentPlace)?.folderUri)
    Notice(t("Files are missing: {0}.", Texts.firstOf(missing.names)), AppIcons.FileSearch, palette.warn, palette.warnSoft) {
        Hint(
            when {
                refused != null -> t("Android does not let apps read the whole folder {0}. Add the files instead. A long press in the list of files lets you choose several.", refused)
                isUnseen && near != null -> t("The app cannot see the files next to {0}. Choose its folder, or choose all files that belong together.", near.name)
                else -> missing.message.orEmpty()
            },
        )
        ErrorText(error)
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            if (refused == null) SecondaryButton(t("Choose folder"), AppIcons.FolderOpen, enabled = enabled, onClick = pickFolder)
            SecondaryButton(t("Add files"), AppIcons.FilePlus, enabled = enabled, onClick = pickFiles)
        }
    }
}

/** Android 11 and newer refuse access to the internal storage and its folder Download as a whole. The user can choose the folders below. Null for all others. */
private fun refusedFolder(folder: Uri?): String? {
    if (folder == null || Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return null
    val id = DocumentsContract.getDocumentId(folder)
    return if (id == "primary:" || id.substringAfter(':').equals(Environment.DIRECTORY_DOWNLOADS, ignoreCase = true)) Documents.locationOf(folder, "") else null
}

/** Shows that the app reads details of a file. */
@Composable
internal fun ReadingRow(text: String) = Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
    CircularProgressIndicator(Modifier.size(18.dp), palette.accent, 2.dp)
    Hint(text)
}

/** What the app has found out about a file: a short text behind an icon. */
@Composable
internal fun FactRow(icon: ImageVector, text: String, detail: String = "", color: Color = palette.accentText) = Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
    Icon(icon, null, Modifier.padding(top = 1.dp).size(18.dp), color)
    Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
        Text(text, style = MaterialTheme.typography.bodyMedium, color = palette.fg)
        if (detail.isNotEmpty()) Hint(detail)
    }
}

@Composable
internal fun NameInput(state: NameState, enabled: Boolean, help: String = "") = TextInput(state.text, state::set, t("File name"), help = help, error = state.error, enabled = enabled)

/**
 * The last card of a page: where the results go, and the main button.
 * @param hasOutput False for a job that changes the chosen file itself.
 */
@Composable
internal fun SaveCard(action: String, icon: ImageVector, enabled: Boolean, onClick: () -> Unit, hasOutput: Boolean = true, content: @Composable ColumnScope.() -> Unit = {}) = AppCard {
    content()
    if (hasOutput) OutputRow(enabled)
    PrimaryButton(action, icon, Modifier.fillMaxWidth(), enabled, onClick)
}
