package com.psmultitools.app.shell

import android.net.Uri
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.psmultitools.app.AppHost
import com.psmultitools.app.storage.Documents
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.describe
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/** What the user chooses in the file page of Android. */
internal enum class PickerKind { File, Folder, NewFile }

/** An open file page. */
internal class PickerRequest(val kind: PickerKind, val name: String) {
    val answer = CompletableDeferred<Uri?>()

    /** The page is shown once, also when the device is folded while it is open. */
    var isShown = false
}

/** Opens the file pages of Android from code that waits for the choice. All functions return null when the user goes back. */
class Pickers {
    private val queue = Mutex()

    internal var current by mutableStateOf<PickerRequest?>(null)
        private set

    suspend fun file(): StorageFile? = ask(PickerRequest(PickerKind.File, ""))?.let { read(it) { uri -> Documents.file(AppHost.context, uri) } }

    suspend fun folder(): StorageFolder? = ask(PickerRequest(PickerKind.Folder, ""))?.let { read(it) { uri -> Documents.folder(AppHost.context, uri) } }

    /** Lets the user choose a place and a name. The file is empty then. */
    suspend fun newFile(name: String): StorageFile? = ask(PickerRequest(PickerKind.NewFile, name))?.let { read(it) { uri -> Documents.file(AppHost.context, uri) } }

    private suspend fun <T : Any> read(uri: Uri, open: (Uri) -> T): T? = try {
        withContext(Dispatchers.IO) {
            Documents.keepAccess(AppHost.context, uri)
            open(uri)
        }
    } catch (error: CancellationException) {
        throw error
    } catch (error: Exception) {
        AppHost.toast(describe(error))
        null
    }

    private suspend fun ask(request: PickerRequest): Uri? = queue.withLock {
        current = request
        try {
            request.answer.await()
        } finally {
            current = null
        }
    }
}
