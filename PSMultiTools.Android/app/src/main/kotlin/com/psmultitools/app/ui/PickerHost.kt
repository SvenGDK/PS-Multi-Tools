package com.psmultitools.app.ui

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.ActivityResultLauncher
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import com.psmultitools.app.AppHost
import com.psmultitools.app.shell.PickerKind
import com.psmultitools.app.shell.Pickers
import com.psmultitools.core.text.t

/** Android 8 and 9 hide the internal storage in their file pages unless the app asks for it. */
private fun Intent.withStorage(): Intent = putExtra("android.content.extra.SHOW_ADVANCED", true).putExtra("android.provider.extra.SHOW_ADVANCED", true)

/** The file page of Android for one file. */
object ChooseFile : ActivityResultContracts.OpenDocument() {
    override fun createIntent(context: Context, input: Array<String>): Intent = super.createIntent(context, input).withStorage()
}

/** The file page of Android for several files. */
object ChooseFiles : ActivityResultContracts.OpenMultipleDocuments() {
    override fun createIntent(context: Context, input: Array<String>): Intent = super.createIntent(context, input).withStorage()
}

/** The file page of Android for a folder. */
object ChooseFolder : ActivityResultContracts.OpenDocumentTree() {
    override fun createIntent(context: Context, input: Uri?): Intent = super.createIntent(context, input).withStorage()
}

/** The file page of Android for a new file. */
object NewFile : ActivityResultContracts.CreateDocument("application/octet-stream") {
    override fun createIntent(context: Context, input: String): Intent = super.createIntent(context, input).withStorage()
}

/** Shows the file pages for [Pickers] and hands over the choice. */
@Composable
fun PickerHost(pickers: Pickers) {
    fun answer(uri: Uri?) {
        pickers.current?.answer?.complete(uri)
    }
    val file = rememberLauncherForActivityResult(ChooseFile, ::answer)
    val folder = rememberLauncherForActivityResult(ChooseFolder, ::answer)
    val newFile = rememberLauncherForActivityResult(NewFile, ::answer)
    val request = pickers.current
    LaunchedEffect(request) {
        if (request == null || request.isShown) return@LaunchedEffect
        request.isShown = true
        val isOpen = when (request.kind) {
            PickerKind.File -> file.open(arrayOf("*/*"))
            PickerKind.Folder -> folder.open(null)
            PickerKind.NewFile -> newFile.open(request.name)
        }
        if (!isOpen) answer(null)
    }
}

/** Opens a page of the system. False with a message on the few devices that have no such page, for example some TVs. */
fun <T> ActivityResultLauncher<T>.open(input: T): Boolean = try {
    launch(input)
    true
} catch (_: ActivityNotFoundException) {
    AppHost.toast(t("No app on this device can open this."))
    false
}
