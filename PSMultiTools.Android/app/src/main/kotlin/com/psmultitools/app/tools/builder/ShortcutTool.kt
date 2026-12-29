package com.psmultitools.app.tools.builder

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.shell.DialogChoice
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.tools.packages.PACKAGES
import com.psmultitools.app.tools.packages.PackageTool
import com.psmultitools.app.tools.packages.PasteAction
import com.psmultitools.app.tools.packages.SENDER
import com.psmultitools.app.tools.packages.nextStep
import com.psmultitools.app.tools.packages.packagesFolder
import com.psmultitools.app.ui.*
import com.psmultitools.core.builder.Ps5Shortcut
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.readAll
import com.psmultitools.core.packages.Ps5ParamInfo
import com.psmultitools.core.sound.SoundInfo
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext

/** Creates small PS5 apps that open a web page, a homebrew app or a page of the system, with a preview of the home screen. */
internal class ShortcutTool(info: ToolInfo) : PackageTool(info) {
    /** A picture or sound of the shortcut. */
    private inner class Part(val read: (StorageFile) -> ByteArray, val find: ShortcutForm.() -> KeptFile?, val change: ShortcutForm.(KeptFile?) -> ShortcutForm) {
        val state = FileState()

        fun show() = state.set(form.find()?.let(store::find))
    }

    private val store = ShortcutStore()
    private val saved = store.read()
    private var projects by mutableStateOf(saved.projects)
    private var form by mutableStateOf(saved.form ?: newForm())
    private val icon = Part(::readPicture, { icon }, { copy(icon = it) })
    private val background = Part(::readPicture, { background }, { copy(background = it) })
    private val music = Part(::readMusic, { music }, { copy(music = it) })

    /** Fields show what is wrong after a build that could not start. */
    private var isChecked by mutableStateOf(false)

    /** The first wrong field, for the moment in which the page scrolls to it. */
    private var wrong by mutableStateOf<ShortcutField?>(null)

    /** Changes when the card with the details has to open, because something in it is wrong. */
    private var openings by mutableIntStateOf(0)

    /** Changes with every project, so the page starts at its top again. */
    private var starts by mutableIntStateOf(0)
    private var isListShown by mutableStateOf(false)

    init {
        showParts()
    }

    private fun showParts() = listOf(icon, background, music).forEach { it.show() }

    private fun edit(change: ShortcutForm.() -> ShortcutForm) {
        form = form.change()
    }

    /** The console tells apps apart by their title ID, so every shortcut gets one that no other one has. */
    private fun newContentId(): String {
        val used = projects.mapTo(HashSet()) { Ps5ParamInfo.titleIdOf(it.contentId) }
        return generateSequence { Ps5Shortcut.newContentId() }.first { Ps5ParamInfo.titleIdOf(it) !in used }
    }

    private fun newForm() = ShortcutForm(newContentId())

    override fun onHidden() = remember()

    private fun remember() = store.write(ShortcutList(form, projects))

    // Pictures and music

    private fun readPicture(file: StorageFile): ByteArray {
        val picture = file.open().use { it.readAll(MOST_BYTES) }
        // A damaged picture gives its error now and not at the end of the form.
        ShortcutPictures.decode(picture, 16, 16)
        return picture
    }

    private fun readMusic(file: StorageFile): ByteArray {
        if (!isAtrac9(file)) throw UserException(t("{0} is not an AT9 file.", file.name))
        return file.open().use { it.readAll(MOST_BYTES) }
    }

    private fun isAtrac9(file: StorageFile): Boolean = try {
        SoundInfo.read(file).isAtrac9
    } catch (_: UserException) {
        false
    }

    /** Takes over a file that the user has chosen, or removes the one before. */
    private fun choose(part: Part, file: StorageFile?) = launch {
        val kept = if (file == null) null else load(t("Reading {0}", file.name)) { store.keep(file.name, part.read(file)) }
        if (file != null && kept == null) {
            part.show()
            part.state.error = takeError()
            return@launch
        }
        edit { part.change(this, kept) }
        part.show()
    }

    // Projects

    private fun show(project: ShortcutForm) {
        form = project
        starts++
        isChecked = false
        result = null
        log.clear()
        showParts()
    }

    private fun save(project: ShortcutForm) {
        projects = listOf(project) + projects.filter { it.contentId != project.contentId }
        remember()
    }

    private fun startNew() = launch { if (mayLeave()) show(newForm()) }

    private fun openProject(project: ShortcutForm) = launch {
        isListShown = false
        if (mayLeave()) show(project)
    }

    /** Asks about inputs that are in none of the projects. */
    private suspend fun mayLeave(): Boolean {
        val current = form.cleaned()
        if (current in projects || current == ShortcutForm(current.contentId)) return true
        val choices = listOf(DialogChoice(true, t("Save")) { AppIcons.Save }, DialogChoice(false, t("Discard")) { AppIcons.Trash })
        if (AppHost.dialogs.choose(t("Save the changes?"), choices, t("The project has changes that are not saved.")) ?: return false) save(current)
        return true
    }

    private fun remove(project: ShortcutForm) = launch {
        if (!AppHost.dialogs.confirm(t("Remove {0}?", titleOf(project)), project.target, t("Remove"), isDangerous = true)) return@launch
        projects = projects - project
        if (projects.isEmpty()) isListShown = false
        remember()
    }

    private fun titleOf(project: ShortcutForm): String = project.title.trim().ifEmpty { t("No title") }

    // Package

    private fun build() = launch {
        val project = form.cleaned()
        form = project
        val first = project.findErrors().keys.firstOrNull()
        isChecked = first != null
        if (first != null) {
            if (first >= ShortcutField.ContentId) openings++
            wrong = first
            delay(500)
            wrong = null
            return@launch
        }
        val name = packageName(FileNames.clean(project.title) + ".pkg") ?: return@launch
        perform(t("Building the package")) { operation ->
            val shortcut = Ps5Shortcut().apply {
                title = project.title
                link = project.link
                isMedia = project.isMedia
                contentId = project.contentId
                version = project.version
                requiredFirmware = Ps5Shortcut.parseFirmware(project.firmware).orEmpty()
                usesHttpCache = project.usesHttpCache
                isTwinTurbo = project.isTwinTurbo
                icon = project.icon?.let { ShortcutPictures.forBuilder(read(it)) }
                background = project.background?.let { ShortcutPictures.forBuilder(read(it)) }
                music = project.music?.let(store::find)
            }
            val built = shortcut.build(packagesFolder(), name, ShortcutPictures, operation)
            built.notes.forEach(operation::log)
            val file = listOf(built.file)
            ToolResult(
                t("The package was built ({0}). The console needs kstuff to install it.", ByteSize.format(built.file.size)),
                files = file,
                actions = listOfNotNull(nextStep(SENDER, t("Send to console"), file), nextStep("ps5.pkg.viewer", t("Show package"), file)),
            )
        } ?: return@launch
        save(project)
    }

    private fun read(file: KeptFile): ByteArray = store.find(file).open().use { it.readAll() }

    // Page

    @Composable
    override fun Page() {
        val isWide = LocalPageWidth.current >= WidePage
        val pickIcon = rememberPicker(icon)
        val pickBackground = rememberPicker(background)
        val preview: @Composable () -> Unit = {
            HomeScreenPreview(form, rememberShown(form.icon, 256, 256), rememberShown(form.background, 1280, 720), !isBusy, pickIcon, pickBackground)
        }
        val errors = if (isChecked) form.findErrors() else emptyMap()
        key(starts) {
            ToolPage(
                this,
                actions = {
                    if (projects.isNotEmpty()) IconAction(AppIcons.FolderOpen, t("Open project"), enabled = !isBusy) { isListShown = true }
                    IconAction(AppIcons.FilePlus, t("New project"), enabled = !isBusy, onClick = ::startNew)
                },
                side = if (isWide) ({ preview() }) else null,
            ) {
                if (!isWide) preview()
                AppCard { Target(errors) }
                Section(t("Pictures and music")) {
                    PartInput(icon, t("Icon"), t("Saved as PNG with 512 x 512 pixels."), PICTURES)
                    PartInput(background, t("Background"), t("Best with 3840 x 2160 pixels."), PICTURES)
                    PartInput(music, t("Music"), t("An AT9 file such as snd0.at9 in the folder sce_sys of a game. It plays on the home screen."), arrayOf("*/*"))
                }
                key(openings) {
                    ExpandCard(t("Details"), summary = Texts.listOf(listOf(form.contentId, form.version)), isOpenAtFirst = errors.keys.any { it >= ShortcutField.ContentId }) { Details(errors) }
                }
                AppCard {
                    OutputRow(!isBusy)
                    Hint(t("The files go into the folder {0}.", PACKAGES))
                    PrimaryButton(t("Build package"), AppIcons.PackagePlus, Modifier.fillMaxWidth(), !isBusy, ::build)
                }
            }
        }
        if (isListShown) ProjectSheet()
        LaunchedEffect(form, projects) {
            delay(WAIT)
            remember()
        }
    }

    /** Opens the file page of Android for a tap on the preview. */
    @Composable
    private fun rememberPicker(part: Part): () -> Unit {
        val picker = rememberLauncherForActivityResult(ChooseFile) { uri ->
            readFiles(listOfNotNull(uri), { part.state.error = it }) { choose(part, it.single()) }
        }
        return { picker.open(PICTURES) }
    }

    /** A picture in the size of its place. Null until it is ready. */
    @Composable
    private fun rememberShown(file: KeptFile?, width: Int, height: Int): ImageBitmap? = produceState<ImageBitmap?>(null, file) {
        value = file?.let {
            withContext(Dispatchers.IO) {
                try {
                    ShortcutPictures.decode(read(it), width, height).asImageBitmap()
                } catch (_: Exception) {
                    null
                }
            }
        }
    }.value

    @Composable
    private fun PartInput(part: Part, label: String, help: String, types: Array<String>) = FileInput(part.state, label, help, !isBusy, canClear = true, types = types) { choose(part, it) }

    /** Title, area and what the shortcut opens. */
    @Composable
    private fun ColumnScope.Target(errors: Map<ShortcutField, String>) {
        val sentences = KeyboardOptions(KeyboardCapitalization.Sentences)
        Input(ShortcutField.Title, form.title, { copy(title = it.take(127)) }, t("Title"), errors, placeholder = t("My app"), isCode = false, keyboard = sentences)
        Column {
            Hint(t("Show in"))
            ChipChoice(form.isMedia, listOf(false, true), { edit { copy(isMedia = it) } }, enabled = !isBusy) {
                if (it) t(mark("area of the PS5 home screen", "Media")) else t(mark("area of the PS5 home screen", "Games"))
            }
        }
        val setKind: (LinkKind) -> Unit = {
            // Nobody has had the chance to fill the new field.
            isChecked = false
            edit { copy(kind = it) }
        }
        ChoiceInput(form.kind, LinkKind.entries, setKind, t("What it opens"), enabled = !isBusy) { it.label }
        when (form.kind) {
            LinkKind.Web -> Input(ShortcutField.Web, form.web, { copy(web = it) }, t("Address"), errors, placeholder = "https://example.org", keyboard = addressKeyboard)
            LinkKind.Homebrew -> {
                val help = t("The websrv payload has to be running on the console.")
                Input(ShortcutField.Program, form.program, { copy(program = it) }, t("Program on the console"), errors, help, "/data/homebrew/App/app.elf", keyboard = addressKeyboard)
                Input(null, form.arguments, { copy(arguments = it) }, t("Arguments"), errors, placeholder = t("Empty: none"))
            }
            LinkKind.System -> ChoiceInput(form.page, SystemPage.entries, { edit { copy(page = it) } }, t("Page"), enabled = !isBusy) { it.label }
            LinkKind.Other -> Input(ShortcutField.Other, form.other, { copy(other = it) }, t("Address or action"), errors, placeholder = SystemPage.DebugSettings.link, keyboard = addressKeyboard)
        }
    }

    @Composable
    private fun Details(errors: Map<ShortcutField, String>) {
        Input(
            ShortcutField.ContentId,
            form.contentId,
            { copy(contentId = it) },
            t("Content ID"),
            errors,
            t("Every app on the console needs its own content ID. The nine characters after the hyphen are the title ID."),
            keyboard = codeKeyboard.copy(capitalization = KeyboardCapitalization.Characters),
        ) { IconAction(AppIcons.RefreshCw, t("New content ID"), enabled = !isBusy) { edit { copy(contentId = newContentId()) } } }
        Input(ShortcutField.Version, form.version, { copy(version = it) }, t("Version"), errors)
        Input(ShortcutField.Firmware, form.firmware, { copy(firmware = it) }, t("Required firmware"), errors, placeholder = t("Any"))
        SwitchRow(form.usesHttpCache, { edit { copy(usesHttpCache = it) } }, t("Keep data of the web page (HTTP cache)"), enabled = !isBusy)
        SwitchRow(form.isTwinTurbo, { edit { copy(isTwinTurbo = it) } }, t("More power for the page (Twin Turbo)"), enabled = !isBusy)
    }

    @Composable
    private fun Input(
        field: ShortcutField?,
        value: String,
        change: ShortcutForm.(String) -> ShortcutForm,
        label: String,
        errors: Map<ShortcutField, String>,
        help: String = "",
        placeholder: String = "",
        isCode: Boolean = true,
        keyboard: KeyboardOptions = codeKeyboard,
        trailing: (@Composable () -> Unit)? = null,
    ) {
        val set: (String) -> Unit = { edit { change(it) } }
        // Nobody types a long address on a phone when it is in the clipboard.
        val button = trailing ?: if (keyboard == addressKeyboard) ({ PasteAction(value, !isBusy, set) }) else null
        TextInput(value, set, label, if (field == null) Modifier else Modifier.scrolledTo(field == wrong), placeholder, help, errors[field], !isBusy, isCode, keyboard = keyboard, trailing = button)
    }

    @Composable
    private fun ProjectSheet() = BottomSheet({ isListShown = false }, t("Open project")) {
        ListCard {
            projects.forEachIndexed { i, project ->
                if (i > 0) RowDivider()
                ListRow(
                    titleOf(project),
                    text = project.target,
                    leading = { ProjectIcon(project) },
                    trailing = { IconAction(AppIcons.Trash, t("Remove")) { remove(project) } },
                ) { openProject(project) }
            }
        }
    }

    @Composable
    private fun ProjectIcon(project: ShortcutForm) {
        val picture = rememberShown(project.icon, 128, 128)
        if (picture == null) IconPlate(info.icon(), palette.accentText, palette.accentSoft, 44.dp) else Image(picture, null, Modifier.size(44.dp).clip(MaterialTheme.shapes.small))
    }

    private companion object {
        /** Time after the last change until the app remembers the inputs, in milliseconds. */
        const val WAIT = 1500L
        const val MOST_BYTES = 64 shl 20

        /** Android does not know the pictures of the consoles. */
        val PICTURES = arrayOf("image/*", "application/octet-stream")
        val codeKeyboard = KeyboardOptions(autoCorrectEnabled = false, keyboardType = KeyboardType.Ascii)
        val addressKeyboard = KeyboardOptions(autoCorrectEnabled = false, keyboardType = KeyboardType.Uri)
    }
}
