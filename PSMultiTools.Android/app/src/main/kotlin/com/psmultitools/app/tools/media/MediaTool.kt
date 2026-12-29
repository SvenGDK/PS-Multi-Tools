package com.psmultitools.app.tools.media

import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.JobKind
import com.psmultitools.app.storage.FileActions
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.text.t

/** A tool that shows files in a [MediaBrowser], saves copies of them and hands them over to other apps. */
internal abstract class MediaTool(info: ToolInfo) : Tool(info), MediaActions {
    protected val browser = MediaBrowser()

    /** Names of the folders below the output folder that get the copies, from outside to inside. */
    protected abstract val target: List<String>

    override fun onHidden() = browser.player.release()

    override fun savesOf(item: MediaItem): List<MediaSave> {
        val plain = MediaSave(t("Save file")) { saveCopies(listOf(item), toPng = false, toWave = false) }
        return when {
            item.isTexture -> listOf(MediaSave(t("Save as PNG")) { saveCopies(listOf(item), toPng = true, toWave = false) }, plain)
            item.isAtrac9 -> listOf(MediaSave(t("Save as WAV")) { saveCopies(listOf(item), toPng = false, toWave = true) }, plain)
            else -> listOf(plain)
        }
    }

    protected fun saveCopies(items: List<MediaItem>, toPng: Boolean, toWave: Boolean) {
        if (!isFree()) return
        val names = target
        launch {
            val done = perform(t(items.size, "Saving {0} file", "Saving {0} files", items.size)) { operation ->
                val root = names.fold(AppHost.output.open()) { folder, name -> folder.folder(FileNames.clean(name)) }
                val places = FreePlaces(root)
                val saved = ArrayList<StorageFile>()
                val failed = forEachFile(items, operation, { it.path }) { item, part -> saved += MediaSaver.save(item, item.path, places, toPng, toWave, part) }
                val text = if (items.size == 1) t("{0} was saved.", saved[0].name) else t(saved.size, "{0} file was saved.", "{0} files were saved.", saved.size)
                resultOf(text, if (saved.size > FileActions.MOST_SHARED) listOf(root) else saved, failed)
            }
            if (done != null && items == browser.chosen) browser.selectNone()
        }
    }

    override fun share(items: List<MediaItem>) {
        if (items.size > FileActions.MOST_SHARED) return AppHost.toast(t("You can share up to {0} files at once.", FileActions.MOST_SHARED))
        if (isFree()) launch { load(t("Reading the files"), JobKind.Work) { operation -> MediaSaver.copyForShare(items, operation) }?.let(FileActions::share) }
    }
}
