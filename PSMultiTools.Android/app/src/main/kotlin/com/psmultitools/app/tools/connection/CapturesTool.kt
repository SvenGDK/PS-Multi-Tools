package com.psmultitools.app.tools.connection

import android.util.LruCache
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyGridScope
import androidx.compose.foundation.lazy.grid.LazyGridState
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.JobKind
import com.psmultitools.app.jobs.ResultState
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.storage.FileActions
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ConsoleInfo
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.Bitmaps
import com.psmultitools.app.ui.ChipChoice
import com.psmultitools.app.ui.ChoiceInput
import com.psmultitools.app.ui.ConsoleField
import com.psmultitools.app.ui.ConsolePort
import com.psmultitools.app.ui.ConsoleState
import com.psmultitools.app.ui.Edge
import com.psmultitools.app.ui.EmptyState
import com.psmultitools.app.ui.ExpandCard
import com.psmultitools.app.ui.Gap
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.IconAction
import com.psmultitools.app.ui.JobPanel
import com.psmultitools.app.ui.PageFrame
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.SwitchRow
import com.psmultitools.app.ui.Text
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.captures.Capture
import com.psmultitools.core.captures.CaptureCopy
import com.psmultitools.core.captures.ConsoleCaptures
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.quietly
import com.psmultitools.core.net.ConsoleFtp
import com.psmultitools.core.net.FtpAddress
import com.psmultitools.core.net.RemotePath
import com.psmultitools.core.text.Dates
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.io.IOException

/** Copies the screenshots and videos of a PS4 or PS5 to the device. */
class CapturesTool(info: ToolInfo) : Tool(info) {
    private enum class Kind { All, Screenshots, Videos }

    private val console = ConsoleState(listOf(ConsoleId.PS5, ConsoleId.PS4), ConsolePort.Ftp)
    private var captures by mutableStateOf<List<Capture>?>(null)
    private var names by mutableStateOf(emptyMap<String, String>())
    private var kind by mutableStateOf(Kind.All)

    /** Title ID of the shown game, null for all. */
    private var game by mutableStateOf<String?>(null)
    private var selected by mutableStateOf(emptySet<Capture>())
    private var converts by mutableStateOf(AppHost.settings.value(CONVERTS) != "false")
    private var previews: Previews? = null
    private val grid = LazyGridState()

    override fun onHidden() {
        previews?.close()
    }

    private val shown: List<Capture>
        get() = captures.orEmpty().filter { (kind == Kind.All || it.isVideo == (kind == Kind.Videos)) && (game == null || it.titleId == game) }

    private fun read() = launch {
        val address = console.require()?.ftp ?: return@launch
        val found = load(t("Reading the file list"), JobKind.Console) { operation ->
            operation.guard(ConsoleFtp.connectToAny(address, operation)) { ftp ->
                val list = ConsoleCaptures.list(ftp, operation)
                operation.begin(t("Reading the names of the games"))
                list to ConsoleCaptures.names(ftp, list.map { it.titleId }, operation)
            }
        } ?: return@launch
        previews?.close()
        previews = Previews(address)
        captures = found.first
        names = found.second
        kind = Kind.All
        game = null
        selected = emptySet()
    }

    private fun forget() {
        previews?.close()
        captures = null
        selected = emptySet()
        result = null
    }

    /** Copies the selected captures, or all that the filters show. */
    private fun copy(shares: Boolean) = launch {
        val address = console.require()?.ftp ?: return@launch
        val chosen = shown.filter { it in selected }.ifEmpty { shown }
        if (shares && chosen.size > FileActions.MOST_SHARED) return@launch AppHost.toast(t("You can share up to {0} files at once.", FileActions.MOST_SHARED))
        val toJpg = if (converts) Bitmaps::toJpg else null
        var files = emptyList<StorageFile>()
        // Progress and result stand above the pictures.
        grid.scrollToItem(0)
        val end = perform(t("Copying screenshots and videos"), JobKind.Console) { operation ->
            val target = AppHost.output.open().folder("Captures")
            val copy = operation.guard(ConsoleFtp.connectToAny(address, operation)) { ConsoleCaptures.copy(it, chosen, target, operation, ::gameOf, toJpg) }
            files = copy.files
            describe(copy)
        }
        if (AppHost.isShown(this@CapturesTool) && grid.firstVisibleItemIndex > PANEL) result?.let { AppHost.toast(it.message, t("Show")) { launch { grid.scrollToItem(PANEL) } } }
        if (end != null && shares && files.isNotEmpty()) FileActions.share(files)
    }

    private fun describe(copy: CaptureCopy): ToolResult {
        val texts = mutableListOf<String>()
        if (copy.copied > 0) texts += t(copy.copied, "The folder has {0} new file.", "The folder has {0} new files.", copy.copied)
        if (copy.existing > 0) texts += t(copy.existing, "{0} file was in the folder already.", "{0} files were in the folder already.", copy.existing)
        if (copy.failures.isNotEmpty()) {
            val failed = Texts.firstOf(copy.failures.map { RemotePath.nameOf(it.path) })
            texts += t(copy.failures.size, "{0} file could not be copied: {1}. The log shows the reason.", "{0} files could not be copied: {1}. The log shows the reasons.", copy.failures.size, failed)
        }
        return ToolResult(Texts.sentences(*texts.toTypedArray()), if (copy.failures.isEmpty()) ResultState.Good else ResultState.Warning, copy.files)
    }

    /** Name of the game, its ID when the console has no name, or "Other" for pictures of the menus. */
    private fun gameOf(capture: Capture): String = nameOf(capture.titleId)

    private fun nameOf(titleId: String): String = if (titleId.isEmpty()) t("Other") else names[titleId] ?: titleId

    @Composable
    override fun Page() {
        val all = captures
        val list = shown
        PageFrame(
            info.name,
            actions = {
                if (list.isNotEmpty()) {
                    val hasAll = selected.containsAll(list)
                    IconAction(if (hasAll) AppIcons.X else AppIcons.ListChecks, if (hasAll) t("Select none") else t("Select all")) { selected = if (hasAll) emptySet() else list.toSet() }
                }
            },
        ) {
            LazyVerticalGrid(
                GridCells.Adaptive(150.dp),
                Modifier.weight(1f).fillMaxWidth(),
                grid,
                contentPadding = PaddingValues(horizontal = Edge, vertical = 4.dp),
                verticalArrangement = Arrangement.spacedBy(Gap),
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                row { Hint(info.summary) }
                row { if (all == null) AppCard { Connection(false) } else ExpandCard(ConsoleInfo.of(console.console).name, summary = console.host) { Connection(true) } }
                if (isBusy || result != null || log.lines.isNotEmpty()) row { Column(verticalArrangement = Arrangement.spacedBy(Gap)) { JobPanel(this@CapturesTool) } }
                if (all != null && all.isEmpty()) row { EmptyState(AppIcons.Images, t("This console has no screenshots and no videos."), "") }
                if (!all.isNullOrEmpty()) {
                    row { Filters(all) }
                    items(list, { it.path }) { CaptureTile(it) }
                }
            }
            if (list.isNotEmpty()) CopyBar(list)
        }
    }

    private fun LazyGridScope.row(content: @Composable () -> Unit) = item(span = { GridItemSpan(maxLineSpan) }) { content() }

    @Composable
    private fun ColumnScope.Connection(wasRead: Boolean) {
        ConsoleField(console, !isBusy) { if (captures != null) forget() }
        if (!wasRead) Hint(t("Start an FTP server on the console, for example GoldHEN, etaHEN or the ftpsrv payload. The files on the console stay as they are."))
        PrimaryButton(if (wasRead) t("Read again") else t("Read the list"), if (wasRead) AppIcons.RefreshCw else AppIcons.Images, Modifier.fillMaxWidth(), !isBusy) { read() }
    }

    @Composable
    private fun Filters(all: List<Capture>) = Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        val videos = all.count { it.isVideo }
        if (videos in 1 until all.size) {
            ChipChoice(kind, Kind.entries, { kind = it; selected = emptySet() }) {
                when (it) {
                    Kind.All -> "${t("All")} (${all.size})"
                    Kind.Screenshots -> "${t("Screenshots")} (${all.size - videos})"
                    Kind.Videos -> "${t("Videos")} ($videos)"
                }
            }
        }
        val games = all.groupingBy { it.titleId }.eachCount()
        if (games.size > 1) {
            val ids = listOf(null) + games.keys.sortedBy { nameOf(it).lowercase() }
            ChoiceInput(game, ids, { game = it; selected = emptySet() }, t("Game"), Modifier.fillMaxWidth()) { id -> if (id == null) t("All games") else "${nameOf(id)} (${games[id]})" }
        }
        if (all.any { it.isHdr }) {
            SwitchRow(converts, { converts = it; AppHost.settings.setValue(CONVERTS, it.toString()) }, t("Save HDR screenshots as JPG"), help = t("The PS5 saves HDR screenshots as JPEG XR files, which most programs cannot open."), enabled = !isBusy)
        }
    }

    @Composable
    private fun CaptureTile(capture: Capture) {
        val isSelected = capture in selected
        val loader = previews
        val picture by produceState(loader?.cached(capture), capture, loader) { if (value == null) value = loader?.load(capture) }
        Column(
            Modifier.clip(MaterialTheme.shapes.medium).toggleable(isSelected, role = Role.Checkbox) { selected = if (it) selected + capture else selected - capture },
            Arrangement.spacedBy(4.dp),
        ) {
            val frame = Modifier.fillMaxWidth().aspectRatio(16f / 9).clip(MaterialTheme.shapes.small).background(palette.bgControl)
            Box(if (isSelected) frame.border(2.dp, palette.accent, MaterialTheme.shapes.small) else frame, Alignment.Center) {
                val bitmap = picture
                if (bitmap == null) Icon(if (capture.isVideo) AppIcons.Film else AppIcons.Image, null, Modifier.size(30.dp), palette.fgMuted) else Image(bitmap, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
                if (capture.isVideo) Badge(Modifier.align(Alignment.BottomStart)) { Icon(AppIcons.Play, null, Modifier.size(12.dp), Color.White) }
                if (capture.isHdr) Badge(Modifier.align(Alignment.BottomStart)) { Text("HDR", style = MaterialTheme.typography.labelSmall, color = Color.White) }
                if (isSelected) Box(Modifier.align(Alignment.TopEnd).padding(6.dp).size(24.dp).background(palette.accent, CircleShape), Alignment.Center) { Icon(AppIcons.Check, null, Modifier.size(16.dp), palette.fgOnAccent) }
            }
            Column(Modifier.padding(start = 2.dp, end = 2.dp, bottom = 4.dp)) {
                Text(gameOf(capture), style = MaterialTheme.typography.bodyMedium, color = palette.fg, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Hint(Dates.dateTime(capture.taken), maxLines = 1)
            }
        }
    }

    @Composable
    private fun Badge(modifier: Modifier, content: @Composable () -> Unit) =
        Box(modifier.padding(6.dp).background(Color(0xB3000000), MaterialTheme.shapes.extraSmall).padding(horizontal = 6.dp, vertical = 3.dp)) { content() }

    @Composable
    private fun CopyBar(list: List<Capture>) {
        val chosen = list.filter { it in selected }.ifEmpty { list }
        Surface(color = palette.bgCard) {
            Row(Modifier.fillMaxWidth().navigationBarsPadding().padding(horizontal = Edge, vertical = 10.dp), Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
                PrimaryButton(t(chosen.size, "Copy {0} file ({1})", "Copy {0} files ({1})", chosen.size, ByteSize.format(chosen.sumOf { it.size })), AppIcons.Download, Modifier.weight(1f), !isBusy) { copy(shares = false) }
                IconAction(AppIcons.Share2, t("Copy and share"), enabled = !isBusy && selected.isNotEmpty()) { copy(shares = true) }
            }
        }
    }

    /** Loads the small pictures over a connection of its own and remembers the last ones. */
    private class Previews(private val address: FtpAddress) {
        private val cache = object : LruCache<String, ImageBitmap>(MEMORY) {
            override fun sizeOf(key: String, value: ImageBitmap): Int = value.width * value.height * 4
        }
        private val missing = HashSet<String>()
        private val lock = Mutex()
        private var operation = Operation()
        private var ftp: ConsoleFtp? = null

        fun cached(capture: Capture): ImageBitmap? = cache.get(capture.path)

        /** Tiles that scroll out of sight before their turn are cancelled while they wait. */
        suspend fun load(capture: Capture): ImageBitmap? = lock.withLock {
            withContext(Dispatchers.IO) {
                cached(capture) ?: if (capture.path in missing) null else read(capture)
            }
        }

        /** Ends the connection. The next tile opens a new one. */
        fun close() {
            operation.cancel()
        }

        private fun read(capture: Capture): ImageBitmap? {
            if (operation.isCancelled) {
                quietly { ftp?.close() }
                ftp = null
                operation = Operation()
            }
            val current = operation
            try {
                val connection = ftp ?: ConsoleFtp.connectToAny(address, current).also { ftp = it }
                val data = current.watch(connection) { ConsoleCaptures.preview(it, capture, current) }
                val picture = data?.let { Bitmaps.decode(it, WIDTH) }?.asImageBitmap()
                if (picture == null) missing += capture.path else cache.put(capture.path, picture)
                return picture
            } catch (error: Exception) {
                // The tile keeps its symbol. Copying works without the small pictures.
                if (error is UserException || error is IOException) missing += capture.path
                return null
            }
        }
    }

    private companion object {
        /** Place of progress and result in the list. */
        const val PANEL = 2
        const val CONVERTS = "captures.converts"
        const val WIDTH = 480
        const val MEMORY = 64 shl 20
    }
}
