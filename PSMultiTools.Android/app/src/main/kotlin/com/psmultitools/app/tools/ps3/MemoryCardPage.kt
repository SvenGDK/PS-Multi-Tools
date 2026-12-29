package com.psmultitools.app.tools.ps3

import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CheckboxDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.psmultitools.app.AppHost
import com.psmultitools.app.storage.FileActions
import com.psmultitools.app.theme.*
import com.psmultitools.app.ui.ActionBar
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.BottomSheet
import com.psmultitools.app.ui.BottomSpace
import com.psmultitools.app.ui.ChoiceInput
import com.psmultitools.app.ui.ChooseFiles
import com.psmultitools.app.ui.Edge
import com.psmultitools.app.ui.EmptyState
import com.psmultitools.app.ui.Gap
import com.psmultitools.app.ui.GroupTitle
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.IconAction
import com.psmultitools.app.ui.IconMenu
import com.psmultitools.app.ui.IconPlate
import com.psmultitools.app.ui.JobBar
import com.psmultitools.app.ui.JobPanel
import com.psmultitools.app.ui.ListCard
import com.psmultitools.app.ui.ListRow
import com.psmultitools.app.ui.LocalPageWidth
import com.psmultitools.app.ui.MenuItem
import com.psmultitools.app.ui.OutputRow
import com.psmultitools.app.ui.PageFrame
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.RowDivider
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.Text
import com.psmultitools.app.ui.TextInput
import com.psmultitools.app.ui.ToolPage
import com.psmultitools.app.ui.WidePage
import com.psmultitools.app.ui.cardPart
import com.psmultitools.app.ui.hasLargeText
import com.psmultitools.app.ui.open
import com.psmultitools.app.ui.readFiles
import com.psmultitools.core.cards.CardEntry
import com.psmultitools.core.cards.CardFolder
import com.psmultitools.core.cards.CardKind
import com.psmultitools.core.cards.ImageCard
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.text.Dates
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import kotlinx.coroutines.delay
import java.time.ZoneOffset

@Composable
internal fun MemoryCardPage(tool: MemoryCardTool) {
    val card = tool.card
    val folder = tool.folder
    if (card == null || folder == null) StartPage(tool) else CardPage(tool, card, folder)
    tool.draft?.let { NewImageSheet(tool, it) }
}

@Composable
private fun StartPage(tool: MemoryCardTool) = ToolPage(tool, side = if (tool.recent.isEmpty()) null else ({ RecentImages(tool) })) {
    AppCard {
        EmptyState(AppIcons.MemoryStick, t("Open a PS2 memory card"), t("Image files of PCSX2, the PS3 and Open PS2 Loader, for example Mcd001.ps2.")) {
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                PrimaryButton(t("Open image"), AppIcons.FolderOpen, enabled = !tool.isBusy, onClick = tool::chooseImage)
                SecondaryButton(t("New image"), AppIcons.FilePlus, enabled = !tool.isBusy, onClick = tool::startDraft)
            }
        }
    }
}

@Composable
private fun RecentImages(tool: MemoryCardTool) = Column {
    GroupTitle(t("Recently used"))
    ListCard {
        tool.recent.forEachIndexed { i, image ->
            if (i > 0) RowDivider()
            ListRow(
                image.name,
                text = if (image.place == image.name) "" else image.place,
                leading = { Icon(AppIcons.MemoryStick, null, Modifier.size(22.dp), palette.accentText) },
                trailing = { IconAction(AppIcons.X, t("Remove {0}", image.name)) { tool.forget(image) } },
                enabled = !tool.isBusy,
            ) { tool.openRecent(image) }
        }
    }
}

@Composable
private fun NewImageSheet(tool: MemoryCardTool, image: MemoryCardTool.NewImage) = BottomSheet(tool::endDraft, t("New memory card image")) {
    ChoiceInput(image.kind, CardKind.entries, image::choose, t("For use with"), Modifier.fillMaxWidth()) { it.label }
    if (image.kind.sizes.size > 1) {
        val help = if (image.megabytes > 8) t("Games are made for cards with 8 MB. Some report an error with larger ones.") else ""
        ChoiceInput(image.megabytes, image.kind.sizes, { image.megabytes = it }, t("Size"), Modifier.fillMaxWidth(), help) { CardKind.sizeLabel(it) }
    }
    TextInput(image.name, { image.name = it }, t("Name"), Modifier.fillMaxWidth())
    OutputRow()
    PrimaryButton(t("Create"), AppIcons.FilePlus, Modifier.fillMaxWidth(), !tool.isBusy) { tool.create(image) }
}

// An open card

@Composable
private fun CardPage(tool: MemoryCardTool, card: ImageCard, folder: CardFolder) {
    val isSelecting = tool.selection.isNotEmpty()
    // During a job the card cannot be read, so the gesture leaves the page like everywhere else.
    BackHandler(!tool.isBusy && (isSelecting || folder.path.isNotEmpty())) { if (isSelecting) tool.selectNone() else tool.openParent() }
    PageFrame(
        if (isSelecting) t(tool.selection.size, "{0} selected", "{0} selected", tool.selection.size) else card.name,
        actions = {
            if (isSelecting) {
                IconAction(AppIcons.ListChecks, t("Select all or none"), onClick = tool::selectAll)
                IconAction(AppIcons.X, t("Close"), onClick = tool::selectNone)
            } else {
                CardMenu(tool, card)
            }
        },
    ) {
        if (LocalPageWidth.current >= WidePage) {
            Row(Modifier.weight(1f)) {
                Column(Modifier.width((LocalPageWidth.current * 0.42f).coerceAtMost(400.dp)).verticalScroll(rememberScrollState()).padding(start = Edge, end = Gap / 2, top = 4.dp), Arrangement.spacedBy(Gap)) {
                    CardHead(card, folder)
                    Buttons(tool, isSelecting)
                    JobPanel(tool)
                    BottomSpace()
                }
                Entries(tool, folder, Modifier.weight(1f), PaddingValues(start = Gap / 2, end = Edge, top = 4.dp))
            }
        } else {
            Entries(tool, folder, Modifier.weight(1f), PaddingValues(horizontal = Edge, vertical = 4.dp)) { CardHead(card, folder) }
            JobDock(tool)
            ActionBar { Buttons(tool, isSelecting, Modifier.weight(1f)) }
        }
    }
}

@Composable
private fun CardMenu(tool: MemoryCardTool, card: ImageCard) {
    IconAction(AppIcons.FolderPlus, t("New folder"), enabled = !tool.isBusy, onClick = tool::createFolder)
    IconMenu { close ->
        @Composable
        fun entry(text: String, icon: ImageVector, enabled: Boolean = !tool.isBusy, action: () -> Unit) = MenuItem(text, icon, enabled) {
            close()
            action()
        }
        entry(t("Read the card again"), AppIcons.RefreshCw) { tool.readAgain() }
        entry(t("Save card as image"), AppIcons.Save) { tool.saveImage() }
        if (FileActions.canShare(card.file)) entry(t(mark("button", "Share")), AppIcons.Share2) { tool.share() }
        entry(t("Details"), AppIcons.Info, enabled = true) { tool.showDetails() }
        HorizontalDivider(color = palette.line)
        entry(t("Format card"), AppIcons.Trash) { tool.format() }
        entry(t("Close"), AppIcons.X) { tool.close() }
    }
}

/** Place and free space of the card. */
@Composable
private fun CardHead(card: ImageCard, folder: CardFolder) = AppCard(spacing = 10.dp) {
    val used = folder.info.size - folder.info.free
    Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
        IconPlate(AppIcons.MemoryStick, palette.accentText, palette.accentSoft)
        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
            Text(t("{0} used, {1} free of {2}", ByteSize.format(used), ByteSize.format(folder.info.free), ByteSize.format(folder.info.size)), style = MaterialTheme.typography.bodyMedium, color = palette.fg)
            if (card.file.location != card.name) Hint(card.file.location, maxLines = 2)
        }
    }
    SpaceBar(used.toFloat() / folder.info.size)
}

/** The used part of the card. */
@Composable
private fun SpaceBar(used: Float) = Box(Modifier.fillMaxWidth().height(8.dp).clip(CircleShape).background(palette.line)) {
    Box(Modifier.fillMaxWidth(used).fillMaxHeight().background(if (used > 0.95f) palette.warn else palette.accent))
}

/** The main actions: for the open folder, or for the selected entries. */
@Composable
private fun Buttons(tool: MemoryCardTool, isSelecting: Boolean, modifier: Modifier = Modifier) {
    val picker = rememberLauncherForActivityResult(ChooseFiles) { uris -> readFiles(uris, AppHost::toast, tool::add) }
    val main = @Composable { place: Modifier ->
        if (isSelecting) PrimaryButton(t("Extract"), AppIcons.Download, place, !tool.isBusy) { tool.extract() }
        else PrimaryButton(t("Add files"), AppIcons.FilePlus, place, !tool.isBusy) { picker.open(arrayOf("*/*")) }
    }
    val second = @Composable { place: Modifier ->
        if (isSelecting) SecondaryButton(t("Delete"), AppIcons.Trash, place, !tool.isBusy, isDangerous = true) { tool.delete() }
        else SecondaryButton(t("Add folder"), AppIcons.FolderInput, place, !tool.isBusy) { tool.addFolder() }
    }
    if (hasLargeText) {
        Column(modifier.fillMaxWidth(), Arrangement.spacedBy(6.dp)) {
            main(Modifier.fillMaxWidth())
            second(Modifier.fillMaxWidth())
        }
    } else {
        Row(modifier.fillMaxWidth(), Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
            main(Modifier.weight(1f))
            second(Modifier.weight(1f))
        }
    }
}

@Composable
private fun Entries(tool: MemoryCardTool, folder: CardFolder, modifier: Modifier, padding: PaddingValues, head: (@Composable () -> Unit)? = null) {
    val hasParent = folder.path.isNotEmpty()
    LazyColumn(modifier.fillMaxWidth(), tool.list, padding) {
        item("head") {
            Column {
                head?.invoke()
                SlowBar(tool.isReading, head != null)
                if (head != null) Spacer(Modifier.height(Gap))
            }
        }
        if (hasParent) item("..") { ParentRow(tool, folder.path, isLast = folder.entries.isEmpty()) }
        itemsIndexed(folder.entries, { _, entry -> entry.path }) { i, entry -> EntryRow(tool, entry, isFirst = i == 0 && !hasParent, isLast = i == folder.entries.lastIndex) }
        if (folder.entries.isEmpty()) {
            item("empty") { EmptyState(AppIcons.FolderOpen, t("Nothing here yet"), if (hasParent) t("Add the files of a saved game.") else t("Add the folder of a saved game, for example BASLUS-20062.")) }
        }
        item("end") { BottomSpace() }
    }
}

@Composable
private fun ParentRow(tool: MemoryCardTool, path: String, isLast: Boolean) {
    Column(Modifier.clickable(!tool.isBusy, onClick = tool::openParent).cardPart(isFirst = true, isLast)) {
        Row(Modifier.fillMaxWidth().heightIn(min = 48.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
            Icon(AppIcons.ArrowUp, null, Modifier.size(22.dp), palette.accentText)
            Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                Text(t("Parent folder"), style = MaterialTheme.typography.bodyLarge, color = palette.fg)
                Hint("/$path", maxLines = 2)
            }
        }
    }
}

@Composable
private fun EntryRow(tool: MemoryCardTool, entry: CardEntry, isFirst: Boolean, isLast: Boolean) {
    val isSelecting = tool.selection.isNotEmpty()
    val isSelected = entry.path in tool.selection
    val click = { if (entry.isFolder && !isSelecting) tool.openFolder(entry.path) else tool.toggle(entry) }
    Column(
        Modifier
            .combinedClickable(!tool.isBusy, if (entry.isFolder && !isSelecting) t("Open") else t("Select"), if (isSelecting) Role.Checkbox else Role.Button, t("Select"), { tool.toggle(entry) }, onClick = click)
            .semantics { if (isSelecting) selected = isSelected }
            .cardPart(isFirst, isLast),
    ) {
        Row(Modifier.fillMaxWidth().heightIn(min = 48.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
            if (isSelecting) Checkbox(isSelected, null, Modifier.size(22.dp), colors = CheckboxDefaults.colors(palette.accent, palette.lineStrong, palette.fgOnAccent))
            else Icon(if (entry.isFolder) AppIcons.Folder else AppIcons.File, null, Modifier.size(22.dp), if (entry.isFolder) palette.accentText else palette.fgDim)
            Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                Text(entry.name, style = MaterialTheme.typography.bodyLarge, color = palette.fg, maxLines = 2, overflow = TextOverflow.Ellipsis)
                Hint(Texts.listOf(listOf(entry.size?.let { Texts.inOrder(ByteSize.format(it)) }, timeOf(entry))), maxLines = 2)
            }
            if (!isSelecting) {
                IconMenu { close ->
                    MenuItem(t("Extract"), AppIcons.Download, !tool.isBusy) {
                        close()
                        tool.extract(listOf(entry))
                    }
                    MenuItem(t("Select"), AppIcons.ListChecks, !tool.isBusy) {
                        close()
                        tool.toggle(entry)
                    }
                    MenuItem(t("Delete"), AppIcons.Trash, !tool.isBusy) {
                        close()
                        tool.delete(listOf(entry))
                    }
                }
            }
        }
    }
}

/** The card stores the time in UTC. The user sees it in the time of the device. */
private fun timeOf(entry: CardEntry): String? = entry.modified?.toInstant(ZoneOffset.UTC)?.let(Dates::dateTime)

/** Shows that the app is still reading, but only when it takes longer than usual. */
@Composable
private fun SlowBar(isReading: Boolean, isBelow: Boolean) {
    var isShown by remember { mutableStateOf(false) }
    LaunchedEffect(isReading) {
        if (isReading) delay(400)
        isShown = isReading
    }
    if (isShown) JobBar(null, if (isBelow) Modifier.padding(top = Gap) else Modifier.padding(bottom = Gap))
}
