package com.psmultitools.app.tools.editors

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.unit.dp
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.ResultState
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.storage.FileActions
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.*
import com.psmultitools.core.DetailRow
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.packages.Ps4Package
import com.psmultitools.core.store.Store
import com.psmultitools.core.store.StoreEntry
import com.psmultitools.core.store.StorePage
import com.psmultitools.core.text.t
import kotlinx.coroutines.launch

/** Shows the PlayStation Store entry of a package: picture, text, category and product code. */
class StoreTool(info: ToolInfo) : Tool(info) {
    private val page = StorePage()
    private var contentId by mutableStateOf("")
    private var store by mutableStateOf(StorePage.stores.first())
    private var entry by mutableStateOf<StoreEntry?>(null)
    private var picture by mutableStateOf<ByteArray?>(null)

    /** The look up was asked for without a usable content ID. */
    private var isMissing by mutableStateOf(false)

    override fun open(files: List<StorageEntry>) {
        val file = files.firstOrNull() as? StorageFile ?: return
        launch {
            val (id, title) = load(t("Reading the package")) { Ps4Package.open(file).use { it.contentId to it.readSfo()?.text("TITLE").orEmpty() } } ?: return@launch
            show(id, title.ifEmpty { file.name })
        }
    }

    /** Looks up a content ID in the store of its region. */
    private fun show(id: String, title: String) {
        contentId = id.trim()
        isMissing = false
        entry = null
        if (!StorePage.isContentId(contentId)) {
            result = ToolResult(StorePage.missingContentId(title), ResultState.Warning)
            return
        }
        store = StorePage.storeFor(contentId)
        look()
    }

    private fun look() {
        val id = contentId.trim()
        val place = store
        isMissing = !StorePage.isContentId(id)
        if (isMissing) return
        entry = null
        picture = null
        launch {
            val found = load(t("Asking the PlayStation Store")) { operation ->
                val entry = page.find(id, place, operation)
                // The entry is worth showing without its picture, too.
                entry to runCatching { page.findPicture(entry, operation) }.getOrNull()
            } ?: return@launch
            entry = found.first
            picture = found.second
        }
    }

    @Composable
    override fun Page() {
        val first = remember { entry }
        ToolPage(this, side = entry?.let { found -> { Entry(found, Modifier.scrolledTo(found !== first)) } }) { Question() }
    }

    @Composable
    private fun Question() {
        AppCard {
            TextInput(
                contentId,
                { typed ->
                    contentId = typed.uppercase()
                    if (StorePage.isContentId(contentId.trim())) {
                        store = StorePage.storeFor(contentId)
                        isMissing = false
                    }
                },
                t("Content ID"),
                placeholder = "UP0000-CUSA00000_00-…",
                help = t("Every PS4 package has one."),
                error = if (isMissing) t("Enter a content ID such as IV9999-NPXS12345_00-XXXXXXXXXXXXXXXX.") else null,
                isCode = true,
                keyboard = idKeyboard,
                enabled = !isBusy,
            )
            LinkButton(t("Read it from a PS4 package"), AppIcons.Package, Modifier.flush(), !isBusy) { launch { AppHost.pickers.file()?.let { open(listOf(it)) } } }
            ChoiceInput(store, StorePage.stores, { chosen: Store ->
                store = chosen
                if (entry != null || result != null) look()
            }, t("Store"), Modifier.fillMaxWidth(), t("A product is only sold in the stores of its region."), !isBusy) { it.name }
            val focus = LocalFocusManager.current
            PrimaryButton(t("Look up"), AppIcons.Search, Modifier.fillMaxWidth(), !isBusy) {
                focus.clearFocus()
                look()
            }
        }
    }

    @Composable
    private fun Entry(found: StoreEntry, modifier: Modifier) = AppCard(modifier) {
        Row(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically) {
            GameIcon(picture, AppIcons.Image, 84.dp)
            Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
                Text(found.name, style = MaterialTheme.typography.titleLarge, color = palette.fg)
                Hint(listOf(found.category, found.price).filter { it.isNotEmpty() }.joinToString("  "))
            }
        }
        DetailList(
            listOf(
                DetailRow(t("Product code"), found.sku),
                DetailRow(t("Platforms"), found.platforms),
                DetailRow(t("Release date"), found.released),
                DetailRow(t("Publisher"), found.publisher),
                DetailRow(t("Genres"), found.genres),
                DetailRow(t("Languages"), found.languages),
            ).filter { it.value.isNotEmpty() },
        )
        if (found.description.isNotEmpty()) SelectionContainer { Text(found.description, Modifier.padding(top = 4.dp), style = MaterialTheme.typography.bodyMedium, color = palette.fgDim, isExact = true) }
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            SecondaryButton(t("Open in browser"), AppIcons.ExternalLink) { FileActions.browse(found.address) }
            if (found.sku.isNotEmpty()) SecondaryButton(t("Copy product code"), AppIcons.Copy) { FileActions.copy(found.sku) }
        }
    }
}
