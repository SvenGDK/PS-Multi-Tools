package com.psmultitools.app.tools.discs

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalClipboard
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.JobKind
import com.psmultitools.app.storage.FileActions
import com.psmultitools.app.storage.TemporaryFiles
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.tools.editors.Draft
import com.psmultitools.app.tools.editors.DraftStore
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.ChipChoice
import com.psmultitools.app.ui.CodeText
import com.psmultitools.app.ui.CopyAction
import com.psmultitools.app.ui.ErrorText
import com.psmultitools.app.ui.ExpandCard
import com.psmultitools.app.ui.Heading
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.IconAction
import com.psmultitools.app.ui.JobPanel
import com.psmultitools.app.ui.LongTextField
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.SwitchRow
import com.psmultitools.app.ui.Text
import com.psmultitools.app.ui.TextDocument
import com.psmultitools.app.ui.TextInput
import com.psmultitools.app.ui.ToolPage
import com.psmultitools.app.ui.atMost
import com.psmultitools.app.ui.isLowWindow
import com.psmultitools.app.ui.onlyFiles
import com.psmultitools.app.ui.windowHeight
import com.psmultitools.core.discs.CueSheet
import com.psmultitools.core.discs.JobOutcome
import com.psmultitools.core.discs.MissingFilesException
import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.write
import com.psmultitools.core.ps2.CheatCodes
import com.psmultitools.core.ps2.CodeLetters
import com.psmultitools.core.ps2.Ps2Elf
import com.psmultitools.core.ps2.Ps2Program
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.io.IOException

/** Converts cheats between PNACH files of PCSX2 and RAW codes, while the user types. */
internal class PnachTool(info: ToolInfo) : DiscTool(info) {
    override val folderName = "Cheats"

    private var text by mutableStateOf("")
    private var error by mutableStateOf<String?>(null)
    private var calls by mutableIntStateOf(0)

    /** The user has typed or changed the text and has not saved the result yet. */
    private var isEdited by mutableStateOf(false)

    private var isToRaw by mutableStateOf(true)
    private var letters by mutableStateOf(CodeLetters.Unchanged)
    private var skipsBlankLines by mutableStateOf(false)
    private var skipsTitle by mutableStateOf(false)
    private var namesAsGroups by mutableStateOf(true)
    private var title by mutableStateOf("")

    private var converted by mutableStateOf(Converted("", emptyList(), emptyList(), ""))
    private var isConverting by mutableStateOf(false)
    private var conversion = 0

    /** The next conversion that ends also finds the direction. When the user types on, one that a pasted text has started is dropped. */
    private var findsDirection = false

    private val name = NameState()

    private val extensions: Array<String> get() = if (isToRaw) arrayOf(".cht", ".raw", ".txt") else arrayOf(".pnach")

    /** Name of the opened file, which the name of the new file comes from. */
    private var sourceName = ""
    private var suggestion = ""

    /** Disc image of the game, only for the name of the new file. */
    private val game = SourceState()
    private var program by mutableStateOf<Ps2Program?>(null)
    private var readsGame by mutableStateOf(false)

    /**
     * Result of a conversion. The page shows the lines one by one, because a text with thousands of lines is slow in a single field.
     * @property sourceLines Lines of the source, only for a text that is too long to edit.
     */
    private class Converted(val text: String, val lines: List<String>, val sourceLines: List<String>, val count: String)

    /** The text in the editor that fills the page, or null. */
    private var editor by mutableStateOf<TextDocument?>(null)

    /** The text before another one has replaced it. */
    private class Before(val text: String, val sourceName: String, val isToRaw: Boolean)

    private val drafts = DraftStore(info.id)

    init {
        restore()
    }

    override fun open(files: List<StorageEntry>) {
        files.onlyFiles().firstOrNull()?.let(::openFile)
    }

    override fun onHidden() = keepDraft()

    private fun keepDraft() {
        val changed = editor?.takeIf { it.hasChanges }?.text ?: text.takeIf { isEdited }
        drafts.write(changed?.let { Draft(Draft.encode(it.toByteArray()), name = sourceName) })
    }

    /** Shows the text that the user had not saved when Android ended the app. */
    private fun restore() {
        val draft = drafts.read() ?: return
        text = Draft.decode(draft.content)?.toString(Charsets.UTF_8) ?: return
        sourceName = draft.name
        isEdited = true
        convert(findsDirection = true)
    }

    private fun chooseFile() {
        launch { AppHost.pickers.file()?.let(::openFile) }
    }

    private fun openFile(file: StorageFile) {
        readsGame = false
        read({ CheatCodes.read(file) }) { result -> result.onSuccess { replaceText(it, file.name) }.onFailure { error = describe(it) } }
    }

    /** Takes over another text. When the user loses typed text this way, the message has a way back. */
    private fun replaceText(content: String, source: String) {
        val before = Before(text, sourceName, isToRaw)
        val wasEdited = isEdited && text.isNotBlank()
        text = content
        sourceName = source
        error = null
        isEdited = false
        clearJob()
        convert(findsDirection = true)
        if (wasEdited) {
            AppHost.toast(t("Removed: {0}", before.sourceName.ifEmpty { labelOf(before.isToRaw) }), t("Undo")) {
                editor = null
                text = before.text
                sourceName = before.sourceName
                isEdited = true
                choose(before.isToRaw)
            }
        }
    }

    private fun edit(new: String) {
        // More than one letter at once comes from the clipboard. Its content knows the direction.
        val isPasted = CheatCodes.isPasted(text, new)
        text = new
        error = null
        isEdited = new.isNotBlank()
        convert(findsDirection = isPasted)
    }

    private fun closeEditor() {
        val document = editor ?: return
        editor = null
        if (!document.hasChanges) return
        text = document.text
        isEdited = text.isNotBlank()
        convert()
    }

    private fun choose(isToRaw: Boolean) {
        this.isToRaw = isToRaw
        findsDirection = false
        convert()
    }

    /** Converts in the background. When the user types on, only the last conversion counts. */
    private fun convert(findsDirection: Boolean = false) {
        if (findsDirection) this.findsDirection = true
        val finds = this.findsDirection
        val turn = ++conversion
        val source = text
        val asRaw = isToRaw
        val letters = letters
        val skipsBlank = skipsBlankLines
        val skipsTitle = skipsTitle
        val groups = namesAsGroups
        val gameTitle = title
        isConverting = true
        launch {
            val (toRaw, result) = withContext(Dispatchers.Default) {
                val toRaw = if (finds && CheatCodes.count(source) > 0) CheatCodes.isPnach(source) else asRaw
                val output = if (source.isBlank()) "" else if (toRaw) CheatCodes.toRaw(source, skipsTitle, skipsBlank, letters) else CheatCodes.toPnach(source, gameTitle, groups, skipsBlank, letters)
                val lines = if (output.isEmpty()) emptyList() else output.removeSuffix("\n").lines()
                val sourceLines = if (source.length > MAX_EDITED) source.lines() else emptyList()
                toRaw to Converted(output, lines, sourceLines, if (output.isEmpty()) "" else CheatCodes.countText(output))
            }
            if (turn != conversion) return@launch
            this@PnachTool.findsDirection = false
            isToRaw = toRaw
            converted = result
            isConverting = false
            suggestName()
        }
    }

    /** A name that the user has entered stays, until the user takes the one of a game. */
    private fun suggestName(isWanted: Boolean = false) {
        val next = CheatCodes.fileName(!isToRaw, sourceName, program)
        if (isWanted || name.text.isBlank() || name.text == suggestion) name.set(next)
        suggestion = next
    }

    private fun chooseGame(files: List<StorageFile>) {
        game.set(files.firstOrNull { CueSheet.isSheet(it.name) } ?: files[0], files)
        readGame()
    }

    private fun readGame() {
        program = null
        val file = game.file ?: return
        val near = game.near
        readsGame = true
        read({ Ps2Elf.ofDisc(file, near, it) }) { result ->
            result.onSuccess {
                program = it
                suggestName(isWanted = true)
            }.onFailure {
                if (it is MissingFilesException) game.missing = it else game.error = describe(it)
                game.calls++
            }
        }
    }

    private fun save() = start {
        while (isConverting) delay(20)
        val source = text
        val content = converted.text
        if (content.isEmpty()) {
            error = t("Open a file or paste the cheats here")
            calls++
            return@start
        }
        val wanted = name.require(*extensions) ?: return@start
        val target = chooseName(wanted) ?: return@start
        write(t("Saving {0}", target), kind = JobKind.Short) { _, folder -> JobOutcome(t("{0} was saved.", target), listOf(folder.write(target, content.toByteArray()))) } ?: return@start
        // The user may have typed on while the app has saved the file.
        if (text != source) return@start
        isEdited = false
        keepDraft()
    }

    private fun share() {
        val content = converted.text
        val fileName = name.find(*extensions) ?: suggestion
        launch {
            val file = withContext(Dispatchers.IO) {
                runCatching { File(TemporaryFiles.folder(AppHost.context).resolve("cheats").apply { mkdirs() }, fileName).apply { writeText(content) } }
            }.getOrElse { return@launch showError(it as? IOException ?: throw it) }
            FileActions.share(listOf(DiskFile(file)))
        }
    }

    @Composable
    override fun Page() {
        LaunchedEffect(text, editor?.version) {
            delay(DraftStore.WAIT)
            keepDraft()
        }
        val document = editor
        if (document != null) return Editor(document)
        ToolPage(
            this,
            hasPanel = false,
            side = {
                if (converted.text.isNotEmpty()) ConvertedCard()
                SaveCard(t("Save"), AppIcons.Save, !isLocked, ::save) {
                    NameInput(name, !isLocked)
                    GameName()
                }
                JobPanel(this@PnachTool)
            },
        ) {
            Source()
            Options()
        }
    }

    private fun labelOf(isPnach: Boolean): String = if (isPnach) "PNACH" else t("RAW codes")

    private val sourceLabel: String get() = labelOf(isToRaw)

    /** The editor for a text that is too long for the field in the card. It fills the page. */
    @Composable
    private fun Editor(document: TextDocument) {
        BackHandler(onBack = ::closeEditor)
        Column(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Top)).imePadding()) {
            Row(Modifier.fillMaxWidth().heightIn(min = 56.dp).padding(horizontal = 4.dp), Arrangement.spacedBy(4.dp), Alignment.CenterVertically) {
                IconAction(AppIcons.ArrowLeft, t("Back"), tint = palette.fg, onClick = ::closeEditor)
                Text(sourceLabel, Modifier.weight(1f).semantics { heading() }, style = MaterialTheme.typography.titleLarge.atMost(24.dp), color = palette.fg, maxLines = 1, overflow = TextOverflow.Ellipsis)
                IconAction(AppIcons.Undo2, t("Undo"), onClick = document::undo)
                IconAction(AppIcons.Redo2, t("Redo"), onClick = document::redo)
            }
            LongTextField(document, sourceLabel, Modifier.fillMaxWidth().weight(1f).background(palette.bgSunken).navigationBarsPadding())
        }
    }

    @OptIn(ExperimentalLayoutApi::class)
    @Composable
    private fun Source() = AppCard {
        val isLong = text.length > MAX_EDITED
        Called(calls, { calls = 0 }) {
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                SecondaryButton(t("Open file"), AppIcons.FolderOpen, onClick = ::chooseFile)
                if (isLong) SecondaryButton(t("Edit"), AppIcons.Pencil) { editor = TextDocument(text) }
                if (text.isEmpty()) PasteButton() else SecondaryButton(t("Clear"), AppIcons.X) { replaceText("", "") }
            }
            if (isReading && !readsGame) ReadingRow(t("Reading the file"))
            if (isLong) {
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text(sourceLabel, style = MaterialTheme.typography.labelLarge, color = palette.fgDim)
                    CodeLines(converted.sourceLines, 240.dp)
                }
                ErrorText(error)
            } else {
                LeftToRight {
                    TextInput(
                        text, ::edit, sourceLabel, placeholder = t("Open a file or paste the cheats here"), error = error, isCode = true,
                        lines = if (isLowWindow()) 6 else 12, keyboard = KeyboardOptions(autoCorrectEnabled = false),
                    )
                }
            }
        }
        ChipChoice(isToRaw, listOf(true, false), ::choose) { if (it) t("PNACH to RAW") else t("RAW to PNACH") }
    }

    @Composable
    private fun PasteButton() {
        val clipboard = LocalClipboard.current
        val context = LocalContext.current
        val scope = rememberCoroutineScope()
        SecondaryButton(t("Paste"), AppIcons.ClipboardPaste) {
            scope.launch {
                val content = clipboard.getClipEntry()?.clipData?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.coerceToText(context)?.toString().orEmpty()
                if (content.isNotBlank()) edit(Texts.withoutMarks(content))
            }
        }
    }

    @Composable
    private fun Options() {
        val names = if (isToRaw) t("Skip the title").takeIf { skipsTitle } else t("Names as switches for PCSX2").takeIf { namesAsGroups }
        ExpandCard(t("Options"), summary = Texts.listOf(listOf(letters.label, t("Skip blank lines").takeIf { skipsBlankLines }, names, title.trim().takeIf { it.isNotEmpty() && !isToRaw }))) {
            ChipChoice(letters, CodeLetters.entries, { letters = it; convert() }) { it.label }
            SwitchRow(skipsBlankLines, { skipsBlankLines = it; convert() }, t("Skip blank lines"))
            if (isToRaw) {
                SwitchRow(skipsTitle, { skipsTitle = it; convert() }, t("Skip the title"))
            } else {
                SwitchRow(
                    namesAsGroups, { namesAsGroups = it; convert() }, t("Names as switches for PCSX2"),
                    help = t("A name between the codes becomes a group, so each cheat can be turned on in PCSX2 2.0 and newer."),
                )
                TextInput(title, { title = it; convert() }, t("Title of the game"))
            }
        }
    }

    @Composable
    private fun ConvertedCard() = AppCard {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                Heading(labelOf(!isToRaw))
                Hint(converted.count)
            }
            CopyAction { converted.text }
            IconAction(AppIcons.Share2, t(mark("button", "Share")), onClick = ::share)
        }
        CodeLines(converted.lines, 360.dp)
    }

    /** Lines of a text in a box that scrolls. On low screens the page keeps some room around it, because a swipe over the box moves only its lines. */
    @Composable
    private fun CodeLines(lines: List<String>, height: Dp) = LeftToRight {
        val most = minOf(height, windowHeight() * 0.45f)
        SelectionContainer(Modifier.fillMaxWidth().clip(MaterialTheme.shapes.small).background(palette.bgSunken)) {
            LazyColumn(Modifier.heightIn(max = most), contentPadding = PaddingValues(horizontal = 12.dp, vertical = 8.dp)) { items(lines.size) { CodeText(lines[it], palette.fg) } }
        }
    }

    /** Lines of code start at the left side in every language, like in the editor. */
    @Composable
    private fun LeftToRight(content: @Composable () -> Unit) = CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr, content = content)

    /** Takes the name for the file from the disc image of the game. */
    @Composable
    private fun ColumnScope.GameName() {
        val pick = rememberFilesPicker({ game.error = it }, ::chooseGame)
        val file = game.file
        Called(game.calls, { game.calls = 0 }) {
            SecondaryButton(t("Get name from game"), AppIcons.Disc3, enabled = !isLocked, onClick = pick)
            val found = program
            when {
                isReading && readsGame -> ReadingRow(t("Reading the disc"))
                found != null && file != null -> FactRow(AppIcons.CircleCheck, Texts.listOf(listOf(found.id, "CRC ${found.crc.toString(16).uppercase().padStart(8, '0')}")), file.name, palette.ok)
                game.error != null -> ErrorText(game.error)
                game.missing == null -> Hint(t("Reads the ID and the CRC from a disc image. PCSX2 and Open PS2 Loader find the cheats by this name."))
            }
            game.missing?.let { MissingFiles(it, file, game.folder == null, !isLocked, { folder -> game.use(folder); readGame() }) { files -> game.add(files); readGame() } }
        }
    }

    private companion object {
        /** Characters that the field in the card can show and change without delay. */
        const val MAX_EDITED = 20_000
    }
}
