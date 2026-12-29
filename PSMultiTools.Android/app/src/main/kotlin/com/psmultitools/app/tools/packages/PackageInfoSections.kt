package com.psmultitools.app.tools.packages

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.psmultitools.app.theme.*
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.CodeText
import com.psmultitools.app.ui.CopyAction
import com.psmultitools.app.ui.GameIcon
import com.psmultitools.app.ui.Gap
import com.psmultitools.app.ui.Heading
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.IconAction
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.Section
import com.psmultitools.app.ui.Text
import com.psmultitools.app.ui.TextInput
import com.psmultitools.app.ui.rememberPicture
import com.psmultitools.app.ui.tileRows
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.DetailRow
import com.psmultitools.core.formats.FileKind
import com.psmultitools.core.formats.SfoFile
import com.psmultitools.core.formats.SfoKeys
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.Counts
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.packages.PackageFile
import com.psmultitools.core.packages.PackageInfo
import com.psmultitools.core.packages.Trophy
import com.psmultitools.core.packages.TrophyGrade
import com.psmultitools.core.packages.TrophySet
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** The parts of the page about a package. */
internal enum class InfoSection { Details, Files, Pictures, Sfo, Json, Trophies, Changes, Checksums }

/** One line of the PARAM.SFO. */
internal class ParameterRow(val key: String, val value: String, val meaning: String, val size: String)

/**
 * An open package with everything that the page has read of it so far. The constructor reads small files, so it belongs on a worker thread.
 * @property entry The chosen file or folder.
 * @property chosen The package with all of its parts, null for a folder.
 */
internal class OpenedPackage(val info: PackageInfo, val kind: FileKind, private val entry: StorageEntry, val chosen: ChosenPackage?) {
    /** What another tool gets to open the same package. */
    val entries: List<StorageEntry> get() = chosen?.entries ?: listOf(entry)

    val changes = info.readChanges()
    val pictures = info.pictures().map { file -> PackagePicture(file.name, file.size) { info.readPicture(file.name) } }
    private val byPath = info.files.associateBy { it.name }
    val files = if (info.files.isEmpty() || !info.canSaveFiles) null else FileList(info.files.filter { !it.isFolder }.map { ListedFile(it.name, it.size, it.isEncrypted) })
    val parameters = info.sfo?.let(::rowsOf).orEmpty()
    val lines = info.json?.lines().orEmpty()

    /** Music in ATRAC9. Android and this app have no decoder for the ATRAC3 files of older consoles. */
    val music = info.sound()?.takeIf { it.name.endsWith(".at9", ignoreCase = true) && !it.isEncrypted }

    val sections: List<InfoSection> = InfoSection.entries.filter {
        when (it) {
            InfoSection.Details -> true
            InfoSection.Files -> files != null
            InfoSection.Pictures -> pictures.isNotEmpty()
            InfoSection.Sfo -> parameters.isNotEmpty()
            InfoSection.Json -> lines.isNotEmpty()
            InfoSection.Trophies -> info.files.any { file -> FileNames.extension(file.name) in setOf(".trp", ".ucp") && file.name.contains("trop", ignoreCase = true) }
            InfoSection.Changes -> changes.isNotEmpty()
            InfoSection.Checksums -> chosen != null
        }
    }

    var section by mutableStateOf(InfoSection.Details)
    var icon by mutableStateOf<ByteArray?>(null)
    var background by mutableStateOf<ByteArray?>(null)

    /** Null until the user opens the section. */
    var trophies by mutableStateOf<List<TrophySet>?>(null)
    var checksums by mutableStateOf(emptyList<DetailRow>())

    /** The checksum that the user compares with. */
    var expected by mutableStateOf("")

    /** A warning, or the reason why the page shows no files. */
    val notice: String? get() = info.warning ?: if (info.files.isEmpty()) info.filesProblem else null

    /** Name of the folder for files from this package. */
    val folderName: String get() = folderNameOf(entry.name)

    /** The place of the background in the list of pictures. */
    val backgroundIndex: Int?
        get() {
            val names = if (info.console == ConsoleId.PS5) listOf("pic0", "pic1", "pic2") else listOf("pic1", "pic0", "pic2")
            return names.firstNotNullOfOrNull { name -> pictures.indexOfFirst { FileNames.stem(it.shortName).equals(name, ignoreCase = true) }.takeIf { it >= 0 } }
        }

    fun chosenFiles(): List<PackageFile> = files?.chosen.orEmpty().mapNotNull { byPath[it.path] }

    /** The word for a section, with the number of its rows. */
    fun nameOf(section: InfoSection): String = when (section) {
        InfoSection.Details -> t("Details")
        InfoSection.Files -> countedName(t("Files"), files?.files.orEmpty().size)
        InfoSection.Pictures -> countedName(t("Pictures"), pictures.size)
        InfoSection.Sfo -> "PARAM.SFO"
        InfoSection.Json -> "param.json"
        InfoSection.Trophies -> t("Trophies")
        InfoSection.Changes -> t("Changes")
        InfoSection.Checksums -> t("Checksums")
    }

    private companion object {
        /** The page shows so many bytes of a value that is no text. */
        const val MOST_DATA = 32

        fun rowsOf(sfo: SfoFile): List<ParameterRow> {
            val console = SfoKeys.consoleOf(sfo)
            return sfo.entries.map { entry ->
                val value = when {
                    entry.isNumber -> "${entry.number} (0x${entry.number.toString(16).uppercase()})"
                    entry.isData -> entry.data.take(MOST_DATA).joinToString("") { "%02X".format(it) }
                    else -> entry.text.replace(Regex("\\s*[\\r\\n]+\\s*"), " ")
                }
                val known = SfoKeys.find(entry.key, console)?.label.orEmpty()
                val meaning = SfoKeys.describe(entry, sfo).takeIf { it != entry.text }.orEmpty()
                ParameterRow(entry.key, value, if (known.isEmpty() || meaning.isEmpty()) known + meaning else Texts.titled(known, meaning), Texts.titled(t("Bytes"), "${entry.length} / ${entry.maxLength}"))
            }
        }
    }
}

/** What the buttons of the sections do. */
internal class SectionActions(
    val isEnabled: Boolean,
    val saveAll: () -> Unit,
    val savePictures: () -> Unit,
    val showPicture: (Int) -> Unit,
    val saveSfo: () -> Unit,
    val saveJson: () -> Unit,
    val calculate: () -> Unit,
)

/**
 * Large picture, title and the most important facts.
 * @param isPlaying Null when the package has no music for the app.
 */
@Composable
internal fun PackageHead(opened: OpenedPackage, isPlaying: Boolean?, onMusic: () -> Unit, onPicture: () -> Unit) = AppCard(padding = PaddingValues(0.dp), spacing = 0.dp) {
    val info = opened.info
    val background = rememberPicture(opened.background, 1280)
    val card = palette.bgCard.compositeOver(palette.solid)
    BoxWithConstraints {
        val height = minOf(maxWidth * 0.42f, LocalWindowInfo.current.containerDpSize.height * 0.26f, 260.dp).coerceAtLeast(96.dp)
        val iconWidth = if (info.console == ConsoleId.PS3 || info.console == ConsoleId.PSP) 118.dp else 84.dp
        // Over a picture, only the lowest two lines of a title are easy to read.
        val isLong = isLongerThan(if (background == null) 3 else 2, info.title, MaterialTheme.typography.titleLarge, maxWidth - 32.dp - iconWidth - 14.dp - if (isPlaying == null) 0.dp else 62.dp)
        val title: @Composable (Modifier) -> Unit = { modifier -> SelectionContainer(modifier) { Text(info.title, style = MaterialTheme.typography.titleLarge, color = palette.fg) } }
        if (background != null) {
            Image(background, t("Background"), Modifier.fillMaxWidth().height(height).clickable(onClickLabel = t("Pictures"), onClick = onPicture), contentScale = ContentScale.Crop)
            // The title stands on the lower end of the picture.
            Box(Modifier.fillMaxWidth().height(height + 1.dp).background(Brush.verticalGradient(0.35f to Color.Transparent, 1f to card)))
        }
        Column(Modifier.padding(16.dp).padding(top = if (background == null) 0.dp else height - 72.dp), Arrangement.spacedBy(12.dp)) {
            Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(14.dp), if (background == null) Alignment.CenterVertically else Alignment.Bottom) {
                PackageIcon(opened.icon, AppIcons.Package, 84.dp)
                if (isLong) Spacer(Modifier.weight(1f)) else title(Modifier.weight(1f))
                if (isPlaying != null) IconAction(if (isPlaying) AppIcons.Square else AppIcons.Volume2, t("Play or stop the music"), tint = palette.accentText, onClick = onMusic)
            }
            if (isLong) title(Modifier)
            Tags(listOf(info.consoleName, t(info.kind), t(info.format), t(info.region), opened.chosen?.let { describeParts(it) }.orEmpty()))
            val ids = listOf(info.titleId, info.contentId).filter { it.isNotEmpty() }
            if (ids.isNotEmpty()) SelectionContainer { Hint(ids.joinToString("\n")) }
        }
    }
}

/** Reads what a section needs when the user opens it for the first time. */
@Composable
internal fun SectionEffects(opened: OpenedPackage) {
    opened.files?.let { if (opened.section == InfoSection.Files) FileListEffects(it) }
    LaunchedEffect(opened, opened.section) {
        if (opened.section == InfoSection.Trophies && opened.trophies == null) opened.trophies = withContext(Dispatchers.IO) { runCatching { opened.info.readTrophies() }.getOrDefault(emptyList()) }
    }
}

/** The rows of the open section. */
internal fun LazyListScope.section(opened: OpenedPackage, actions: SectionActions, state: LazyListState) = when (opened.section) {
    InfoSection.Details -> details(opened.info.details)
    InfoSection.Files -> files(opened, actions, state)
    InfoSection.Pictures -> pictures(opened, actions)
    InfoSection.Sfo -> parameters(opened, actions)
    InfoSection.Json -> jsonRows(opened.info.json.orEmpty(), opened.lines, actions.isEnabled, actions.saveJson)
    InfoSection.Trophies -> trophies(opened.trophies)
    InfoSection.Changes -> opened.changes.forEach { note ->
        item {
            Section(t("Version {0}", note.version), Modifier.padding(bottom = Gap)) { SelectionContainer { Text(note.text, style = MaterialTheme.typography.bodyMedium, color = palette.fgDim) } }
        }
    }
    InfoSection.Checksums -> checksums(opened, actions)
}

private fun LazyListScope.details(rows: List<DetailRow>) = item("details") {
    Section(t("All details"), actions = { CopyAction { rows.joinToString("\n") { Texts.titled(it.label, it.value) } } }) { Facts(rows) }
}

/** Names with their values below or beside them, as the width allows. A long press selects a value. */
@Composable
internal fun Facts(rows: List<DetailRow>, isCode: Boolean = false) = SelectionContainer {
    BoxWithConstraints {
        val isWide = maxWidth >= 380.dp
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            rows.forEach { row ->
                val value: @Composable (Modifier) -> Unit = { if (isCode) CodeText(row.value, palette.fg) else Text(row.value, it, style = MaterialTheme.typography.bodyMedium, color = palette.fg) }
                if (isWide) {
                    Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp)) {
                        Hint(row.label, Modifier.weight(0.36f).padding(top = 1.dp))
                        Box(Modifier.weight(0.64f)) { value(Modifier) }
                    }
                } else {
                    Column(Modifier.fillMaxWidth()) {
                        Text(row.label, style = MaterialTheme.typography.labelMedium, color = palette.fgMuted)
                        value(Modifier)
                    }
                }
            }
        }
    }
}

private fun LazyListScope.files(opened: OpenedPackage, actions: SectionActions, state: LazyListState) {
    val list = opened.files ?: return
    item("files.head") {
        Column(Modifier.padding(bottom = Gap), Arrangement.spacedBy(8.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Hint(Texts.listOf(listOf(Counts.files(list.files.size), ByteSize.format(list.size))), Modifier.weight(1f))
                SecondaryButton(t("Save all"), AppIcons.Save, enabled = actions.isEnabled, onClick = actions.saveAll)
            }
            opened.info.filesProblem?.let { Hint(it) }
        }
    }
    fileRows(list, state, actions.isEnabled, SECTION_TABS)
}

private fun LazyListScope.pictures(opened: OpenedPackage, actions: SectionActions) {
    item("pictures.head") {
        Row(Modifier.padding(bottom = Gap), verticalAlignment = Alignment.CenterVertically) {
            Hint(t("Tap a picture to see it in full size."), Modifier.weight(1f))
            SecondaryButton(t("Save pictures"), AppIcons.Save, enabled = actions.isEnabled, onClick = actions.savePictures)
        }
    }
    tileRows(opened.pictures, 2, { it.name }) { picture, modifier -> PictureTile(picture, modifier.padding(bottom = Gap)) { actions.showPicture(opened.pictures.indexOf(picture)) } }
}

@Composable
private fun PictureTile(picture: PackagePicture, modifier: Modifier, onClick: () -> Unit) = Column(modifier.fillMaxWidth().clip(MaterialTheme.shapes.medium).clickable(onClick = onClick), Arrangement.spacedBy(6.dp)) {
    val loaded = loadPicture(picture, 480)
    Box(Modifier.fillMaxWidth().aspectRatio(16f / 9).clip(MaterialTheme.shapes.medium).background(palette.bgSunken), Alignment.Center) {
        when (loaded) {
            LoadedPicture.Loading -> CircularProgressIndicator(Modifier.size(22.dp), palette.fgMuted, 2.dp)
            LoadedPicture.Unreadable -> Icon(AppIcons.Image, null, Modifier.size(28.dp), palette.fgMuted)
            is LoadedPicture.Ready -> Image(loaded.bitmap, null, Modifier.fillMaxSize(), contentScale = ContentScale.Fit)
        }
    }
    Column(Modifier.padding(start = 4.dp, end = 4.dp, bottom = 6.dp)) {
        Text(picture.name, style = MaterialTheme.typography.bodyMedium, color = palette.fg, maxLines = 2, overflow = TextOverflow.StartEllipsis)
        Hint(
            when (loaded) {
                LoadedPicture.Unreadable -> t("Not readable")
                // A size does not break between number and unit.
                is LoadedPicture.Ready -> Texts.listOf(listOf(t("{0} x {1} pixels", loaded.width, loaded.height), ByteSize.format(picture.size).replace(' ', '\u00A0')))
                else -> ByteSize.format(picture.size)
            },
        )
    }
}

@OptIn(ExperimentalLayoutApi::class)
private fun LazyListScope.parameters(opened: OpenedPackage, actions: SectionActions) {
    item("sfo.head") {
        Row(Modifier.padding(bottom = 8.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
            FlowRow(Modifier.weight(1f)) { SecondaryButton(t("Save PARAM.SFO"), AppIcons.Save, enabled = actions.isEnabled, onClick = actions.saveSfo) }
            CopyAction { opened.parameters.joinToString("\n") { "${it.key} = ${it.value}" } }
        }
    }
    cardRows("sfo", opened.parameters) { row, modifier ->
        SelectionContainer {
            Column(modifier.padding(horizontal = 16.dp, vertical = 9.dp), Arrangement.spacedBy(1.dp)) {
                Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp)) {
                    Text(row.key, Modifier.weight(1f), style = MaterialTheme.typography.labelMedium, color = palette.fgMuted)
                    Text(row.size, style = MaterialTheme.typography.labelSmall, color = palette.fgMuted)
                }
                Text(row.value, style = MaterialTheme.typography.bodyMedium, color = palette.fg)
                if (row.meaning.isNotEmpty()) Hint(row.meaning)
            }
        }
    }
}

/** The text of a param.json with buttons to save and copy it. */
internal fun LazyListScope.jsonRows(text: String, lines: List<String>, isEnabled: Boolean, onSave: () -> Unit) {
    item("json.head") {
        Row(Modifier.padding(bottom = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.weight(1f)) { SecondaryButton(t("Save param.json"), AppIcons.Save, enabled = isEnabled, onClick = onSave) }
            CopyAction { text }
        }
    }
    codeRows("json", lines)
}

private fun LazyListScope.trophies(sets: List<TrophySet>?) {
    if (sets == null) {
        item("trophies.loading") { Box(Modifier.fillMaxWidth().padding(24.dp), Alignment.Center) { CircularProgressIndicator(Modifier.size(28.dp), palette.accent) } }
        return
    }
    if (sets.isEmpty()) item("trophies.none") { InfoNotice(t("The trophy files cannot be read. They are encrypted or damaged.")) }
    sets.forEachIndexed { index, set ->
        item("trophies.$index") { SetCard(set) }
        itemsIndexed(set.trophies, { row, _ -> "trophies.$index.$row" }, { _, _ -> "trophy" }) { row, trophy -> TrophyLine(trophy, Modifier.cardPart(row, set.trophies.size)) }
        item("trophies.$index.end") { Box(Modifier.height(Gap)) }
    }
}

@Composable
private fun SetCard(set: TrophySet) = AppCard(Modifier.padding(bottom = 8.dp)) {
    Row(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically) {
        PackageIcon(set.icon, AppIcons.Star, 72.dp)
        Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp)) {
            Heading(set.title.ifEmpty { t("Trophies") })
            Hint(Texts.listOf(listOf(set.id, if (set.version.isEmpty()) null else t("version {0}", set.version), t(set.trophies.size, "{0} trophy", "{0} trophies", set.trophies.size))))
        }
    }
    val problem = set.problem
    if (problem != null) {
        Hint(problem)
    } else {
        Tags(listOf(t("Platinum: {0}", set.count(TrophyGrade.Platinum)), t("Gold: {0}", set.count(TrophyGrade.Gold)), t("Silver: {0}", set.count(TrophyGrade.Silver)), t("Bronze: {0}", set.count(TrophyGrade.Bronze))))
    }
}

@Composable
private fun TrophyLine(trophy: Trophy, modifier: Modifier) = Row(modifier.heightIn(min = 60.dp).padding(horizontal = 14.dp, vertical = 8.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
    GameIcon(trophy.picture, AppIcons.Star, 44.dp)
    Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
        Text(trophy.name.ifEmpty { t("Trophy {0}", trophy.id) }, style = MaterialTheme.typography.titleSmall, color = palette.fg)
        if (trophy.detail.isNotEmpty()) Hint(trophy.detail)
        val tags = listOf(trophy.grade.label, if (trophy.isHidden) t("Hidden") else "")
        if (tags.any { it.isNotEmpty() }) Text(Texts.listOf(tags), style = MaterialTheme.typography.labelSmall, color = palette.accentText)
    }
}

private fun LazyListScope.checksums(opened: OpenedPackage, actions: SectionActions) {
    item("checksums") {
        Section(
            t("Checksums"),
            help = t("Reads the complete file. Packages of PS3, PSP and PS Vita are also compared with the checksum at their end."),
            actions = { if (opened.checksums.isNotEmpty()) CopyAction { opened.checksums.joinToString("\n") { Texts.titled(it.label, it.value) } } },
        ) {
            if ((opened.chosen?.parts?.size ?: 1) > 1) Hint(if (opened.chosen?.problem == null) t("The app reads the parts as one file.") else t("The app only reads the first part."))
            if (opened.checksums.isEmpty()) {
                PrimaryButton(t("Calculate"), AppIcons.Hash, enabled = actions.isEnabled, onClick = actions.calculate)
            } else {
                Facts(opened.checksums, isCode = true)
                TextInput(
                    opened.expected,
                    { opened.expected = it },
                    t("Compare with"),
                    placeholder = t("Paste a CRC-32, MD5, SHA-1 or SHA-256 value"),
                    isCode = true,
                    lines = 2,
                    trailing = { PasteAction(opened.expected, enabled = true) { opened.expected = it } },
                )
                val wanted = opened.expected.filterNot { it.isWhitespace() }
                if (wanted.isNotEmpty()) {
                    val isMatch = opened.checksums.any { it.value.equals(wanted, ignoreCase = true) }
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                        Icon(if (isMatch) AppIcons.CircleCheck else AppIcons.CircleX, null, Modifier.size(20.dp), if (isMatch) palette.ok else palette.bad)
                        Text(if (isMatch) t("The checksum matches.") else t("The checksum does not match."), style = MaterialTheme.typography.bodyMedium, color = palette.fg)
                    }
                }
            }
        }
    }
}
