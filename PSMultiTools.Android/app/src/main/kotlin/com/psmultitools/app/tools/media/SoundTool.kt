package com.psmultitools.app.tools.media

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.ResultState
import com.psmultitools.app.storage.Documents
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.tools.packages.cardPart
import com.psmultitools.app.ui.ActionBar
import com.psmultitools.app.ui.BottomSheet
import com.psmultitools.app.ui.ChipChoice
import com.psmultitools.app.ui.ChooseFiles
import com.psmultitools.app.ui.Edge
import com.psmultitools.app.ui.EmptyState
import com.psmultitools.app.ui.Gap
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.IconAction
import com.psmultitools.app.ui.IconMenu
import com.psmultitools.app.ui.IconPlate
import com.psmultitools.app.ui.JobPanel
import com.psmultitools.app.ui.JobPanelEffect
import com.psmultitools.app.ui.ListRow
import com.psmultitools.app.ui.LocalPageWidth
import com.psmultitools.app.ui.MenuItem
import com.psmultitools.app.ui.OutputRow
import com.psmultitools.app.ui.PageFrame
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.ScrollContent
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.Text
import com.psmultitools.app.ui.WidePage
import com.psmultitools.app.ui.hasPanel
import com.psmultitools.app.ui.jobPanel
import com.psmultitools.app.ui.onlyFiles
import com.psmultitools.app.ui.open
import com.psmultitools.app.ui.readFiles
import com.psmultitools.app.ui.showJobPanel
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.indexOf
import com.psmultitools.core.io.walk
import com.psmultitools.core.sound.PcmReader
import com.psmultitools.core.sound.SoundConverter
import com.psmultitools.core.sound.SoundInfo
import com.psmultitools.core.sound.WaveFormat
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Plays AT9 and WAV sounds and saves AT9 sounds as WAV. */
internal class SoundTool(info: ToolInfo) : Tool(info) {
    /** A sound of the list. The row reads its format when it becomes visible. */
    private class Entry(val file: StorageFile) {
        val key = Documents.keyOf(file)
        var info by mutableStateOf<SoundInfo?>(null)
        var error by mutableStateOf<String?>(null)

        val isAtrac9: Boolean get() = info?.isAtrac9 ?: (FileNames.extension(file.name) == ".at9")

        fun toPlayable() = Playable(key, file.name, false, { PcmReader.open(file) }) { Documents.addressOf(file) }
    }

    private val sounds = mutableStateListOf<Entry>()
    private val player = Player(::playNext) { if (isAutomatic) playNext() }.apply { repeat(AppHost.settings.value(REPEATS) == "true") }
    private val readers = Dispatchers.IO.limitedParallelism(2)
    private val list = LazyListState()
    private var format by mutableStateOf(WaveFormat.Pcm16)

    /** True when a sound started by itself after the one before. The player skips damaged files then. */
    private var isAutomatic = false

    /** The sounds that the open sheet converts. */
    private var chosen by mutableStateOf<List<Entry>?>(null)

    private val index: Int get() = sounds.indexOfFirst { it.key == player.item?.key }

    override fun open(files: List<StorageEntry>) = add(files.onlyFiles())

    override fun onHidden() = player.release()

    private fun add(files: List<StorageFile>) {
        // An error from before says nothing about these files.
        if (!isBusy && result?.state == ResultState.Bad) {
            result = null
            log.clear()
        }
        val known = sounds.mapTo(HashSet()) { it.key }
        val new = files.map(::Entry).filter { known.add(it.key) }
        sounds += new
        val first = new.firstOrNull() ?: files.firstOrNull()?.let { file -> sounds.find { it.key == Documents.keyOf(file) } } ?: return
        if (!player.isPlaying) player.open(first.toPlayable())
    }

    private fun addFolder() = launch {
        val folder = AppHost.pickers.folder() ?: return@launch
        val found = load(t("Searching {0}", folder.name)) { operation ->
            val files = folder.walk(operation).mapNotNull { (_, entry) -> (entry as? StorageFile)?.takeIf { FileNames.extension(it.name) in EXTENSIONS } }.toList()
            files.ifEmpty { throw UserException(t("There are no AT9 or WAV files in {0}.", folder.name)) }
        } ?: return@launch
        add(found)
    }

    private fun remove(entry: Entry) {
        val at = sounds.indexOf(entry)
        val isShown = entry.key == player.item?.key
        sounds.remove(entry)
        if (!isShown) return
        val next = sounds.getOrNull(minOf(at, sounds.lastIndex))
        if (next == null) player.close() else player.open(next.toPlayable())
    }

    private fun clear() {
        player.close()
        sounds.clear()
        result = null
        log.clear()
    }

    private fun play(entry: Entry) {
        isAutomatic = false
        if (entry.key == player.item?.key) player.toggle() else player.open(entry.toPlayable(), plays = true)
    }

    /** Previous and next go on playing only when something plays already. */
    private fun move(step: Int) {
        isAutomatic = false
        sounds.getOrNull(index + step)?.let { player.open(it.toPlayable(), player.isPlaying) }
    }

    private fun playNext() {
        val at = index
        if (at !in 0 until sounds.lastIndex) return
        isAutomatic = true
        player.open(sounds[at + 1].toPlayable(), plays = true)
    }

    private suspend fun read(entry: Entry) {
        if (entry.info != null || entry.error != null) return
        val found = withContext(readers) { runCatching { SoundInfo.read(entry.file) } }
        entry.info = found.getOrNull()
        entry.error = found.exceptionOrNull()?.let { describe(it) }
    }

    private fun convert(entries: List<Entry>) = launch {
        val format = format
        perform(t(entries.size, "Saving {0} file", "Saving {0} files", entries.size)) { operation ->
            val folder = AppHost.output.open().folder(CONVERTED)
            val names = FreeNames(folder)
            val saved = ArrayList<StorageFile>()
            operation.begin(t("Creating the WAV file"))
            val failed = forEachFile(entries, operation, { it.file.name }) { entry, part -> saved += SoundConverter.toWave(entry.file, folder, part, format, names.next(SoundConverter.waveName(entry.file.name))) }
            resultOf(if (entries.size == 1) t("{0} was saved.", saved[0].name) else t(saved.size, "{0} file was converted.", "{0} files were converted.", saved.size), saved, failed)
        }
    }

    @Composable
    override fun Page() {
        val picker = rememberLauncherForActivityResult(ChooseFiles) { uris -> readFiles(uris, ::showProblem) { add(it) } }
        val choose = { picker.open(arrayOf("*/*")); Unit }
        PageFrame(
            info.name,
            actions = {
                if (sounds.isNotEmpty()) {
                    IconAction(AppIcons.Plus, t("Add files"), onClick = choose)
                    IconMenu { close ->
                        MenuItem(t("Add folder"), AppIcons.FolderPlus, !isBusy) { close(); addFolder() }
                        MenuItem(t("Clear the list"), AppIcons.X, !isBusy) { close(); clear() }
                    }
                }
            },
        ) {
            when {
                sounds.isEmpty() -> Start(choose)
                LocalPageWidth.current >= WidePage -> WideContent()
                else -> LazyColumn(Modifier.weight(1f), list, contentPadding = PaddingValues(horizontal = Edge, vertical = 4.dp)) {
                    item(PLAYER) { PlayerPart(Modifier.padding(bottom = Gap)) }
                    jobPanel(this@SoundTool)
                    rows()
                }
            }
            if (sounds.isNotEmpty()) JobPanelEffect(this@SoundTool) { list.showJobPanel(1) }
            val convertible = sounds.count { it.isAtrac9 }
            if (convertible > 0) {
                ActionBar {
                    PrimaryButton(t("Convert sounds to WAV"), AppIcons.FileMusic, if (LocalPageWidth.current < WidePage) Modifier.weight(1f) else Modifier, !isBusy) { chosen = sounds.filter { it.isAtrac9 } }
                    if (convertible > 1) Hint(t(convertible, "{0} file", "{0} files", convertible))
                }
            }
        }
        chosen?.let { ConvertSheet(it) }
    }

    @Composable
    private fun Start(choose: () -> Unit) = ScrollContent {
        Hint(info.summary)
        EmptyState(AppIcons.FileMusic, t("Open AT9 or WAV files"), t("AT9 is the sound format of the PS Vita, PS4 and PS5. The file snd0.at9 of a game is its music on the home screen.")) {
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                PrimaryButton(t("Open files"), AppIcons.FileMusic, enabled = !isBusy, onClick = choose)
                SecondaryButton(t("Open folder"), AppIcons.FolderOpen, enabled = !isBusy) { addFolder() }
            }
        }
        JobPanel(this@SoundTool)
    }

    @Composable
    private fun ColumnScope.WideContent() = Row(Modifier.weight(1f)) {
        val hasList = sounds.size > 1 || hasPanel
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = Edge, end = if (hasList) Gap / 2 else Edge, top = 4.dp), Arrangement.spacedBy(Gap), Alignment.CenterHorizontally) {
            PlayerPart(Modifier.widthIn(max = 720.dp))
            Spacer(Modifier.height(4.dp))
        }
        if (hasList) {
            LazyColumn(Modifier.weight(1f), list, contentPadding = PaddingValues(start = Gap / 2, end = Edge, top = 4.dp, bottom = 12.dp)) {
                // On narrow pages the player is here. The list keeps its place when the page changes, because both have this row.
                item(PLAYER) {}
                jobPanel(this@SoundTool)
                rows()
            }
        }
    }

    @Composable
    private fun PlayerPart(modifier: Modifier = Modifier) {
        val at = index
        PlayerCard(player, modifier, if (at > 0) ({ move(-1) }) else null, if (at in 0 until sounds.lastIndex) ({ move(1) }) else null, sounds.size > 1, onRepeat = { AppHost.settings.setValue(REPEATS, it.toString()) })
    }

    private fun LazyListScope.rows() {
        if (sounds.size < 2) return
        itemsIndexed(sounds, { _, entry -> entry.key }) { i, entry ->
            LaunchedEffect(entry) { read(entry) }
            SoundRow(entry, Modifier.cardPart(i, sounds.size, hasLines = true))
        }
    }

    @Composable
    private fun SoundRow(entry: Entry, modifier: Modifier) {
        val isOpen = entry.key == player.item?.key
        val error = entry.error
        ListRow(
            entry.file.name,
            if (isOpen) modifier.background(palette.accentSoft) else modifier,
            error ?: entry.info?.toString() ?: ByteSize.format(entry.file.size),
            maxTextLines = 3,
            leading = {
                val icon = if (isOpen && player.isPlaying) AppIcons.Pause else AppIcons.Play
                IconPlate(if (error == null) icon else AppIcons.TriangleExclamationPoint, if (error != null) palette.warn else if (isOpen) palette.accentText else palette.fgDim, if (isOpen) palette.accentSoft else palette.bgControl, 36.dp)
            },
            trailing = {
                IconMenu { close ->
                    if (entry.isAtrac9) MenuItem(t("Save as WAV"), AppIcons.Save, !isBusy) { close(); chosen = listOf(entry) }
                    MenuItem(t("Remove from list"), AppIcons.X) { close(); remove(entry) }
                }
            },
        ) { play(entry) }
    }

    @Composable
    private fun ConvertSheet(entries: List<Entry>) = BottomSheet({ chosen = null }, if (entries.size == 1) t("Save as WAV") else t("Convert sounds to WAV")) {
        Hint(Texts.firstOf(entries.map { it.file.name }, 3))
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(t("Sample format"), style = MaterialTheme.typography.labelLarge, color = palette.fgDim)
            ChipChoice(format, WaveFormat.entries, { format = it }) { it.label }
            Hint(t("16-bit plays everywhere. The other formats keep more detail for editing."))
        }
        OutputRow()
        PrimaryButton(t("Convert"), AppIcons.FileMusic, Modifier.fillMaxWidth(), !isBusy) {
            chosen = null
            convert(entries)
        }
    }

    private companion object {
        const val PLAYER = "player"
        const val REPEATS = "sound.repeats"
        val EXTENSIONS = setOf(".at9", ".wav")
    }
}
