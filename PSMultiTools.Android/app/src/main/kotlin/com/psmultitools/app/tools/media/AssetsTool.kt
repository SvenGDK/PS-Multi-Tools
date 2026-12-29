package com.psmultitools.app.tools.media

import android.graphics.Typeface
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import com.psmultitools.app.AppHost
import com.psmultitools.app.storage.Documents
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.BottomSheet
import com.psmultitools.app.ui.EmptyState
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.IconAction
import com.psmultitools.app.ui.JobPanel
import com.psmultitools.app.ui.OutputRow
import com.psmultitools.app.ui.PageFrame
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.ScrollContent
import com.psmultitools.app.ui.SwitchRow
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.ps5.AssetKind
import com.psmultitools.core.ps5.FontSample
import com.psmultitools.core.ps5.GameAsset
import com.psmultitools.core.ps5.GameAssets
import com.psmultitools.core.sound.PcmReader
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t

/** Shows the videos, sounds, pictures and fonts of a game folder. */
internal class AssetsTool(info: ToolInfo) : MediaTool(info) {
    private var folder by mutableStateOf<StorageFolder?>(null)

    /** The files that the open sheet saves. */
    private var chosen by mutableStateOf<List<MediaItem>?>(null)
    private var toPng by mutableStateOf(true)
    private var toWave by mutableStateOf(true)

    override val target: List<String> get() = listOf("Game assets", folder?.name.orEmpty())

    override fun open(files: List<StorageEntry>) {
        val folder = files.firstNotNullOfOrNull { it as? StorageFolder } ?: return
        if (isFree()) read(folder)
    }

    private fun choose() = launch { AppHost.pickers.folder()?.let(::read) }

    private fun read(folder: StorageFolder) = launch {
        val found = load(t("Searching {0}", folder.name)) { operation ->
            val assets = GameAssets.find(folder, operation).ifEmpty { throw UserException(GameAssets.emptyText(folder)) }
            assets.map(::AssetItem)
        } ?: return@launch
        this@AssetsTool.folder = folder
        browser.show(found)
    }

    override fun save(items: List<MediaItem>) {
        chosen = items
    }

    @Composable
    override fun Page() = PageFrame(info.name, actions = { if (folder != null) IconAction(AppIcons.FolderOpen, t("Choose folder"), enabled = !isBusy) { choose() } }) {
        val folder = folder
        if (folder == null) {
            ScrollContent {
                Hint(info.summary)
                EmptyState(AppIcons.Images, t("Choose a game folder"), t("Choose the folder of a decrypted PS5 or PS4 game.")) { PrimaryButton(t("Choose folder"), AppIcons.FolderOpen, enabled = !isBusy) { choose() } }
                JobPanel(this@AssetsTool)
            }
        } else {
            MediaPage(browser, this@AssetsTool, this@AssetsTool, t("Save")) {
                Hint(folder.location, maxLines = 2)
                JobPanel(this@AssetsTool)
                MediaFilter(browser, t("Filter by name or folder"))
            }
        }
        chosen?.let { SaveSheet(it) }
    }

    @Composable
    private fun SaveSheet(items: List<MediaItem>) = BottomSheet({ chosen = null }, t("Save files")) {
        Hint(Texts.titled(t(items.size, "{0} file", "{0} files", items.size), Texts.firstOf(items.map { it.name }, 3)))
        val hasTextures = items.any { it.isTexture }
        val hasSounds = items.any { it.isAtrac9 }
        if (hasTextures) SwitchRow(toPng, { toPng = it }, t("Save textures as PNG"), help = t("Other apps cannot open DDS textures."))
        if (hasSounds) SwitchRow(toWave, { toWave = it }, t("Save AT9 sounds as WAV"), help = t("Other apps cannot play AT9 sounds."))
        OutputRow(!isBusy)
        PrimaryButton(t("Save"), AppIcons.Save, Modifier.fillMaxWidth(), !isBusy) {
            chosen = null
            saveCopies(items, toPng, toWave)
        }
    }
}

/** A file of a game folder. */
private class AssetItem(private val asset: GameAsset) : MediaItem(Documents.keyOf(asset.file), asset.path, asset.size, kindOf(asset.kind)) {
    override val file: StorageFile get() = asset.file

    override val playable: Playable? = when (asset.kind) {
        AssetKind.Video -> Playable(key, name, true, null) { Documents.addressOf(asset.file) }
        AssetKind.Sound -> Playable(key, name, false, if (extension == ".ogg") null else ({ PcmReader.open(asset.file) })) { Documents.addressOf(asset.file) }
        else -> null
    }

    override fun open(): RandomSource = asset.file.open()

    override fun font(): ShownFont {
        val fontName = FontSample.nameOf(asset.file)
        val address = Documents.addressOf(asset.file) ?: throw UserException(t("This file is not a readable font."))
        val typeface = AppHost.context.contentResolver.openFileDescriptor(address, "r")?.use { Typeface.Builder(it.fileDescriptor).build() }
        return ShownFont(fontName, typeface ?: throw UserException(t("This file is not a readable font.")))
    }
}

private fun kindOf(kind: AssetKind): MediaKind = when (kind) {
    AssetKind.Video -> MediaKind.Video
    AssetKind.Sound -> MediaKind.Sound
    AssetKind.Picture -> MediaKind.Picture
    AssetKind.Font -> MediaKind.Font
}
