package com.psmultitools.app.tools.ps3

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyGridScope
import androidx.compose.foundation.lazy.grid.LazyGridState
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.Hyphens
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDirection
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.psmultitools.app.storage.FileActions
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ConsoleInfo
import com.psmultitools.app.tools.ps3.WebManTool.Link
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.BottomSheet
import com.psmultitools.app.ui.BottomSpace
import com.psmultitools.app.ui.CardRow
import com.psmultitools.app.ui.Chip
import com.psmultitools.app.ui.ChipChoice
import com.psmultitools.app.ui.ConsoleField
import com.psmultitools.app.ui.ConsolePlate
import com.psmultitools.app.ui.DetailList
import com.psmultitools.app.ui.Edge
import com.psmultitools.app.ui.EmptyState
import com.psmultitools.app.ui.Gap
import com.psmultitools.app.ui.GroupTitle
import com.psmultitools.app.ui.Heading
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.IconAction
import com.psmultitools.app.ui.JobBar
import com.psmultitools.app.ui.LinkButton
import com.psmultitools.app.ui.ListCard
import com.psmultitools.app.ui.ListRow
import com.psmultitools.app.ui.LocalPageWidth
import com.psmultitools.app.ui.Notice
import com.psmultitools.app.ui.PageFrame
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.RowDivider
import com.psmultitools.app.ui.SearchInput
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.Text
import com.psmultitools.app.ui.TextInput
import com.psmultitools.app.ui.TileRow
import com.psmultitools.app.ui.WidePage
import com.psmultitools.app.ui.flush
import com.psmultitools.app.ui.hasLargeText
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.DetailRow
import com.psmultitools.core.ps3.WebManCommand
import com.psmultitools.core.ps3.WebManCommands
import com.psmultitools.core.ps3.WebManInputKind
import com.psmultitools.core.ps3.WebManPage
import com.psmultitools.core.ps3.WebManStatus
import com.psmultitools.core.ps3.WebManTopic
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import kotlinx.coroutines.launch

/** The page of webMAN MOD. Phones show games or commands below the console, wide screens show both next to each other. */
@Composable
internal fun RemotePage(tool: WebManTool) {
    val hasConsole = tool.console.host.isNotEmpty()
    PageFrame(tool.info.name) {
        if (LocalPageWidth.current >= WidePage) {
            Row(Modifier.weight(1f)) {
                Column(Modifier.width((LocalPageWidth.current * 0.46f).coerceAtMost(440.dp))) {
                    Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = Edge, end = Gap / 2, top = 4.dp), Arrangement.spacedBy(Gap)) {
                        ConsoleCard(tool)
                        if (hasConsole) Commands(tool)
                        BottomSpace()
                    }
                    JobDock(tool, isLowest = true)
                }
                PageGrid(tool.gameGrid, Modifier.weight(1f), PaddingValues(start = Gap / 2, end = Edge, top = 4.dp)) { if (hasConsole) games(tool) else wide("start") { Start() } }
            }
        } else {
            if (hasConsole) ViewChoice(tool)
            val isList = hasConsole && tool.view == WebManTool.View.Games
            // Two columns have no console card in the grid. After turning the device it would hide above the search.
            LaunchedEffect(Unit) { if (tool.gameGrid.firstVisibleItemIndex <= 1 && tool.gameGrid.firstVisibleItemScrollOffset == 0) tool.gameGrid.scrollToItem(0) }
            PageGrid(if (isList) tool.gameGrid else tool.commandGrid, Modifier.weight(1f), PaddingValues(horizontal = Edge, vertical = 4.dp)) {
                wide("console") { ConsoleCard(tool) }
                if (isList) games(tool) else wide("rest") { if (hasConsole) Commands(tool) else Start() }
            }
            JobDock(tool, isLowest = true)
        }
    }
    tool.selected?.let { game -> BottomSheet({ tool.selected = null }) { GameDetails(tool, game) } }
    tool.form?.let { form -> BottomSheet({ tool.form = null }, form.command.label) { CommandForm(tool, form) } }
}

@Composable
private fun PageGrid(state: LazyGridState, modifier: Modifier, padding: PaddingValues, content: LazyGridScope.() -> Unit) = LazyVerticalGrid(
    GridCells.Adaptive(150.dp),
    modifier.fillMaxWidth(),
    state,
    padding,
    verticalArrangement = Arrangement.spacedBy(Gap),
    horizontalArrangement = Arrangement.spacedBy(Gap),
) {
    content()
    wide("end") { BottomSpace() }
}

private fun LazyGridScope.wide(key: String, content: @Composable () -> Unit) = item(key, { GridItemSpan(maxLineSpan) }) { content() }

/** What the page is for, as long as there is no address. */
@Composable
private fun Start() = EmptyState(AppIcons.Gamepad2, t("Control the PS3 from here"), t("Start games, eject discs, read temperatures and turn the console off. webMAN MOD has to be running on the PS3."))

@Composable
private fun ViewChoice(tool: WebManTool) = ChipChoice(
    tool.view,
    WebManTool.View.entries,
    tool::show,
    Modifier.padding(horizontal = Edge),
    icon = { if (it == WebManTool.View.Games) AppIcons.Gamepad2 else AppIcons.SlidersHorizontal },
) { view ->
    val count = tool.games?.size ?: 0
    if (view == WebManTool.View.Commands) t("Commands") else if (count > 0) "${t("Games")} ($count)" else t("Games")
}

// The console

@Composable
private fun ConsoleCard(tool: WebManTool) {
    val link = tool.link
    var isEditing by rememberSaveable { mutableStateOf(false) }
    val isKnown = tool.console.host.isNotEmpty() && link != Link.Unknown && link !is Link.Problem
    AppCard {
        if (isKnown || isEditing) {
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                ConsolePlate(ConsoleInfo.of(ConsoleId.PS3), 44.dp)
                Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                    Heading(ConsoleInfo.of(ConsoleId.PS3).name)
                    Hint(tool.console.host, maxLines = 1)
                }
                if (isKnown) {
                    IconAction(if (isEditing) AppIcons.X else AppIcons.Pencil, if (isEditing) t("Close") else t("Change"), enabled = !tool.isBusy) { isEditing = !isEditing }
                    if (tool.isRefreshing || link == Link.Asking) Box(Modifier.size(48.dp), Alignment.Center) { CircularProgressIndicator(Modifier.size(20.dp), palette.accent, 2.dp) }
                    else IconAction(AppIcons.RefreshCw, t("Read temperatures"), enabled = !tool.isBusy, onClick = tool::connect)
                }
            }
        }
        if (!isKnown || isEditing) ConsoleField(tool.console, !tool.isBusy, onChange = tool::forget)
        when (link) {
            Link.Unknown -> if (tool.console.host.isNotEmpty()) {
                PrimaryButton(t("Connect"), AppIcons.PlugZap, Modifier.fillMaxWidth()) {
                    isEditing = false
                    tool.connect()
                }
            }
            Link.Asking -> Hint(t("Asking the PS3"))
            Link.Away -> Hint(t("The PS3 turns off or restarts. The page connects again when it is back."))
            is Link.Online -> Temperatures(link.status)
            is Link.Problem -> Notice(link.text, AppIcons.Unplug, palette.warn, palette.warnSoft) {
                LinkButton(if (tool.isRefreshing) t("Asking the PS3") else t("Try again"), AppIcons.RotateCw, Modifier.flush(), !tool.isRefreshing, tool::connect)
            }
        }
    }
}

@Composable
private fun Temperatures(status: WebManStatus?) {
    if (status == null) return Hint(WebManCommands.statusText(null))
    if (hasLargeText) {
        Temperature("CPU", status.cpu, Modifier.fillMaxWidth())
        Temperature("RSX", status.rsx, Modifier.fillMaxWidth())
        return
    }
    Row(horizontalArrangement = Arrangement.spacedBy(Gap)) {
        Temperature("CPU", status.cpu, Modifier.weight(1f))
        Temperature("RSX", status.rsx, Modifier.weight(1f))
    }
}

@Composable
private fun Temperature(name: String, degrees: Int, modifier: Modifier) {
    val color = if (degrees >= 80) palette.bad else if (degrees >= 72) palette.warn else palette.fg
    Row(modifier.clip(MaterialTheme.shapes.medium).background(palette.bgSunken).padding(horizontal = 14.dp, vertical = 10.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
        Icon(AppIcons.Thermometer, null, Modifier.size(20.dp), palette.fgDim)
        Column {
            Text(name, style = MaterialTheme.typography.labelMedium, color = palette.fgDim)
            Text("$degrees °C", style = MaterialTheme.typography.titleLarge.copy(textDirection = TextDirection.Ltr), color = color)
        }
    }
}

// The games

private fun LazyGridScope.games(tool: WebManTool) {
    val all = tool.games
    if (all == null) {
        wide("waiting") { Waiting(tool) }
        return
    }
    if (all.isEmpty()) {
        wide("empty") {
            EmptyState(AppIcons.Gamepad2, t("Nothing here yet"), t("webMAN MOD writes the list when it scans the drives and network folders for games.")) {
                SecondaryButton(t("Scan for games"), AppIcons.FolderSync, enabled = !tool.isBusy) { tool.choose(WebManCommands.find("refresh")) }
            }
        }
        return
    }
    wide("search") { Search(tool, all) }
    items(tool.shownGames, { it.path }) { GameTile(tool, it) }
    if (tool.shownGames.isEmpty()) {
        wide("nothing") {
            EmptyState(AppIcons.ListFilter, t("Nothing matches the filter."), "") {
                SecondaryButton(t("Show all")) {
                    tool.search = ""
                    tool.filter = null
                }
            }
        }
    }
}

@Composable
private fun Waiting(tool: WebManTool) {
    if (tool.link is Link.Online || tool.isReadingGames) {
        Column(Modifier.padding(vertical = 24.dp), Arrangement.spacedBy(10.dp)) {
            Hint(t("Reading the game list from webMAN MOD"))
            JobBar(null)
        }
    } else {
        EmptyState(AppIcons.Gamepad2, t("Nothing here yet"), "")
    }
}

@Composable
private fun Search(tool: WebManTool, all: List<ConsoleGame>) = Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
    val scope = rememberCoroutineScope()
    // With the keyboard on the screen there is only room for the results when the field stands at the top.
    val toTop = Modifier.onFocusChanged {
        if (it.isFocused) scope.launch {
            val field = tool.gameGrid.layoutInfo.visibleItemsInfo.firstOrNull { item -> item.key == "search" }
            tool.gameGrid.animateScrollToItem(field?.index ?: 0)
        }
    }
    SearchInput(tool.search, { tool.search = it }, t("Filter by title or ID"), toTop)
    val consoles = all.groupingBy { it.console }.eachCount()
    val known = consoles.keys.filterNotNull().sortedBy { ORDER.indexOf(it) }
    if (consoles.size > 1) {
        LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            item { Chip("${t("All")} (${all.size})", tool.filter == null) { tool.filter = null } }
            items(known) { console -> Chip("${console.label} (${consoles[console]})", tool.filter == console) { tool.filter = console } }
        }
    }
}

private val ORDER = listOf(ConsoleId.PS3, ConsoleId.PS2, ConsoleId.PS1, ConsoleId.PSP)

@Composable
private fun GameTile(tool: WebManTool, game: ConsoleGame) {
    val focus = LocalFocusManager.current
    val open = {
        // Without this, the keyboard of the search comes back when the sheet closes.
        focus.clearFocus()
        tool.selected = game
    }
    Column(Modifier.clip(MaterialTheme.shapes.medium).clickable(onClick = open), Arrangement.spacedBy(2.dp)) {
        GamePicture(tool, game, Modifier.fillMaxWidth())
        Text(game.title, Modifier.padding(start = 2.dp, end = 2.dp, top = 4.dp), style = MaterialTheme.typography.bodyMedium, color = palette.fg, maxLines = 2, overflow = TextOverflow.Ellipsis)
        Hint(placeOf(game), Modifier.padding(start = 2.dp, end = 2.dp, bottom = 4.dp), maxLines = 1)
    }
}

private fun placeOf(game: ConsoleGame): String = Texts.listOf(listOf(game.console?.label, game.drive))

/** The picture in the format of the XMB, or a symbol. */
@Composable
private fun GamePicture(tool: WebManTool, game: ConsoleGame, modifier: Modifier) {
    val picture = tool.pictures?.pictureOf(game)
    Box(modifier.aspectRatio(320f / 176).clip(MaterialTheme.shapes.medium).background(palette.plateBrush), Alignment.Center) {
        if (picture != null) Image(picture, null, Modifier.fillMaxSize(), contentScale = ContentScale.Fit)
        else Icon(if (game.console == null) AppIcons.Disc3 else AppIcons.Gamepad2, null, Modifier.size(30.dp), palette.fgMuted)
    }
}

@Composable
private fun GameDetails(tool: WebManTool, game: ConsoleGame) {
    Row(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically) {
        GamePicture(tool, game, Modifier.width(132.dp))
        Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp)) {
            Text(game.title, style = MaterialTheme.typography.titleLarge, color = palette.fg)
            Hint(Texts.listOf(listOf(game.console?.label, game.id.ifEmpty { null })))
        }
    }
    PrimaryButton(t("Mount and play"), AppIcons.Play, Modifier.fillMaxWidth(), !tool.isBusy) { tool.mount(game, plays = true) }
    SecondaryButton(t("Mount"), AppIcons.Disc3, Modifier.fillMaxWidth(), !tool.isBusy) { tool.mount(game, plays = false) }
    Row(verticalAlignment = Alignment.CenterVertically) {
        DetailList(listOf(DetailRow(t("Path"), game.path)), Modifier.weight(1f))
        IconAction(AppIcons.Copy, t("Copy path")) { FileActions.copy(game.path) }
    }
}

// The commands

@Composable
private fun Commands(tool: WebManTool) = Column(Modifier.alpha(if (tool.isBusy) 0.5f else 1f), Arrangement.spacedBy(Gap)) {
    GroupTitle(t("Quick commands"))
    val columns = if (hasLargeText) 2 else 3
    WebManCommands.mostUsed.chunked(columns).forEach { row -> TileRow(row, columns) { command, modifier -> CommandTile(tool, command, modifier) } }
    WebManTopic.entries.forEach { topic ->
        GroupTitle(topic.title)
        ListCard {
            WebManCommands.all.filter { it.topic == topic }.forEachIndexed { i, command ->
                if (i > 0) RowDivider()
                ListRow(
                    command.label,
                    text = command.description,
                    leading = { CommandIcon(command, 22.dp) },
                    trailing = { if (command.inputs.isNotEmpty()) Icon(AppIcons.ChevronRight, null, Modifier.size(18.dp), palette.fgMuted) },
                    maxTextLines = 4,
                ) { tool.choose(command) }
            }
        }
    }
    GroupTitle(t("Web interface"))
    ListCard {
        WebManPage.entries.forEachIndexed { i, page ->
            if (i > 0) RowDivider()
            val icon = when (page) {
                WebManPage.Setup -> AppIcons.Settings2
                WebManPage.Start -> AppIcons.Globe
                else -> AppIcons.Thermometer
            }
            CardRow(page.title, "", icon, trailing = AppIcons.ExternalLink) { tool.open(page) }
        }
    }
}

@Composable
private fun CommandTile(tool: WebManTool, command: WebManCommand, modifier: Modifier) =
    Surface({ tool.choose(command) }, modifier, shape = MaterialTheme.shapes.large, color = palette.bgCard, contentColor = palette.fg, border = BorderStroke(1.dp, palette.line)) {
        Column(Modifier.heightIn(min = 84.dp).padding(horizontal = 6.dp, vertical = 12.dp), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
            CommandIcon(command, 24.dp)
            Text(command.label, style = MaterialTheme.typography.labelLarge.copy(hyphens = Hyphens.Auto), textAlign = TextAlign.Center, maxLines = 3, overflow = TextOverflow.Ellipsis)
        }
    }

/** Commands that ask first have their own color, because they end games or turn the console off. */
@Composable
private fun CommandIcon(command: WebManCommand, size: Dp) = Icon(iconOf(command), null, Modifier.size(size), if (command.question == null) palette.accentText else palette.warn)

@Composable
private fun CommandForm(tool: WebManTool, form: WebManTool.Form) {
    val command = form.command
    Hint(command.description)
    command.inputs.forEachIndexed { i, input ->
        TextInput(
            form.values[i],
            {
                form.values[i] = it
                form.errors[i] = null
            },
            input.label,
            Modifier.fillMaxWidth(),
            placeholder = input.placeholder,
            error = form.errors[i],
            keyboard = KeyboardOptions(autoCorrectEnabled = false, keyboardType = if (input.kind == WebManInputKind.ConsolePath) KeyboardType.Ascii else KeyboardType.Uri),
        )
    }
    PrimaryButton(command.sendLabel, iconOf(command), Modifier.fillMaxWidth(), !tool.isBusy) { tool.submit(form) }
}

private fun iconOf(command: WebManCommand): ImageVector = when (command.id) {
    "play" -> AppIcons.Play
    "unmount" -> AppIcons.CircleX
    "eject" -> AppIcons.Eject
    "insert" -> AppIcons.Disc3
    "exit" -> AppIcons.LogOut
    "reload" -> AppIcons.RotateCcw
    "record" -> AppIcons.Film
    "music" -> AppIcons.Volume2
    "refresh", "restart-scan" -> AppIcons.FolderSync
    "info" -> AppIcons.Tv
    "browser" -> AppIcons.Globe
    "download-package", "download-file" -> AppIcons.Download
    "install-address" -> AppIcons.CloudDownload
    "install-package" -> AppIcons.PackagePlus
    "install-theme" -> AppIcons.Palette
    "shutdown" -> AppIcons.PowerOff
    "restart", "reboot-hard" -> AppIcons.Power
    "restart-version" -> AppIcons.Info
    else -> AppIcons.RefreshCw
}
