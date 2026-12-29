package com.psmultitools.app.ui

import androidx.compose.foundation.layout.Column
import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.dp
import com.psmultitools.app.AppHost
import com.psmultitools.app.storage.DataFile
import com.psmultitools.app.theme.*
import com.psmultitools.core.io.describe
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/** A list of titles that the user can add to the app or remove again. One of the release can only be replaced by a newer one. */
@Composable
fun DataFileRow(kind: DataFile) {
    val count = AppHost.dataFiles.countOf(kind)
    val isOwn = AppHost.dataFiles.isOwn(kind)
    CardRow(
        kind.fileName,
        Texts.listOf(listOf(kind.description, count?.let { t(it, "{0} game", "{0} games", it) })),
        if (count == null) AppIcons.FilePlus else AppIcons.FileText,
        trailing = if (isOwn) AppIcons.Trash else if (count == null) AppIcons.Plus else AppIcons.FolderOpen,
        inset = 0.dp,
    ) { if (isOwn) remove(kind) else add(kind) }
}

/** All lists, for the settings. */
@Composable
fun DataFilesCard() = Section(t("Lists of titles"), help = t("Some tools show more when they have these files. They belong to other developers.")) {
    Column { DataFile.entries.forEach { DataFileRow(it) } }
}

private fun add(kind: DataFile) {
    AppHost.scope.launch {
        val file = AppHost.pickers.file() ?: return@launch
        try {
            AppHost.dataFiles.add(kind, file)
        } catch (error: CancellationException) {
            throw error
        } catch (error: Exception) {
            AppHost.dialogs.message(kind.fileName, describe(error))
        }
    }
}

private fun remove(kind: DataFile) {
    AppHost.scope.launch {
        if (AppHost.dialogs.confirm(t("Remove {0}?", kind.fileName), t("The app deletes its copy. Your own file stays."), t("Remove"), isDangerous = true)) AppHost.dataFiles.remove(kind)
    }
}
