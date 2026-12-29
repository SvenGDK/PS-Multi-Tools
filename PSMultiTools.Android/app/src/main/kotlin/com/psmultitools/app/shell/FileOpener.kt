package com.psmultitools.app.shell

import android.net.Uri
import com.psmultitools.app.AppHost
import com.psmultitools.app.storage.Documents
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.core.formats.FileInspector
import com.psmultitools.core.formats.FileKind
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.describe
import com.psmultitools.core.text.t
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Recognizes files and opens the matching tool. */
object FileOpener {
    fun openUris(uris: List<Uri>) = open { uris.map { Documents.received(AppHost.context, it) } }

    /** Files that the user has dropped on a page. A tool page takes them when it can use them. */
    fun openDropped(uris: List<Uri>) = open((AppHost.navigator.current as? Page.Tool)?.id) { uris.map { Documents.received(AppHost.context, it) } }

    fun openFolder(uri: Uri) = open { listOf(Documents.folder(AppHost.context, uri)) }

    fun openEntries(entries: List<StorageEntry>) = open { entries }

    /** Opens the package sender when another app has shared a link to a package. */
    fun openText(text: String) {
        val link = Regex("https?://\\S+").find(text)?.value
        if (link == null) AppHost.toast(t("The shared text has no web address.")) else AppHost.openLink(link)
    }

    /** Opens entries with the tool [preferred] when it fits. Otherwise the user chooses. */
    private fun open(preferred: String? = null, read: () -> List<StorageEntry>) {
        AppHost.scope.launch {
            try {
                show(withContext(Dispatchers.IO) { read().map { it to FileInspector.identify(it) } }, preferred?.let(AppHost.tools::find))
            } catch (error: Exception) {
                AppHost.dialogs.message(t("The file could not be opened."), describe(error))
            }
        }
    }

    private suspend fun show(files: List<Pair<StorageEntry, FileKind>>, preferred: ToolInfo?) {
        // Several files can be of different kinds. The tool on the screen decides, otherwise the first file that the app knows.
        val (first, kind) = files.firstOrNull { preferred != null && it.second in preferred.accepts } ?: files.firstOrNull { it.second != FileKind.Unknown } ?: files.first()
        val name = first.name
        val tools = AppHost.tools.accepting(kind)
        if (tools.isEmpty()) {
            AppHost.dialogs.message(
                t("No matching tool"),
                if (kind == FileKind.Unknown) t("This program does not know the file type of {0}.", name) else t("{0} is recognized as: {1}. There is no tool for it.", name, kind.label),
            )
            return
        }
        val tool = tools.singleOrNull() ?: tools.firstOrNull { it === preferred } ?: AppHost.dialogs.choose(name, tools.map { DialogChoice(it, it.name, it.summary, it.icon) }, kind.label) ?: return
        // Parts of a split package have no kind of their own, so files of an unknown kind stay in the list.
        val (fitting, others) = files.partition { it.second in tool.accepts || it.second == FileKind.Unknown }
        AppHost.openTool(tool.id, fitting.map { it.first })
        if (others.isNotEmpty()) AppHost.toast(t(others.size, "{0} item was skipped", "{0} items were skipped", others.size))
    }
}
