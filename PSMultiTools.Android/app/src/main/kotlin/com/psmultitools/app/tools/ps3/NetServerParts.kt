package com.psmultitools.app.tools.ps3

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.keepScreenOn
import androidx.compose.ui.unit.dp
import com.psmultitools.app.AppHost
import com.psmultitools.app.storage.FileActions
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ps3.NetServerTool.Setup
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.ConsoleField
import com.psmultitools.app.ui.CopyAction
import com.psmultitools.app.ui.DetailList
import com.psmultitools.app.ui.ExpandCard
import com.psmultitools.app.ui.FolderInput
import com.psmultitools.app.ui.Heading
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.IconAction
import com.psmultitools.app.ui.IconPlate
import com.psmultitools.app.ui.LinkButton
import com.psmultitools.app.ui.LogCard
import com.psmultitools.app.ui.Notice
import com.psmultitools.app.ui.NumberInput
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.ProgressCard
import com.psmultitools.app.ui.ResultCard
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.Section
import com.psmultitools.app.ui.SwitchRow
import com.psmultitools.app.ui.Text
import com.psmultitools.app.ui.ToolPage
import com.psmultitools.app.ui.flush
import com.psmultitools.core.DetailRow
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.ps3.NetServer
import com.psmultitools.core.ps3.NetServerFolders
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t

/** The page of the network server: first the folder, and while the server runs the address for the PS3. */
@Composable
internal fun NetServerPage(tool: NetServerTool) {
    val server = tool.server
    if (server == null) {
        ToolPage(tool, hasPanel = false, side = { Extras(tool) }) { StartCard(tool) }
    } else {
        ToolPage(tool, hasPanel = false, side = {
            OnThePs3(tool)
            LogCard(tool.log, isOpen = false)
        }) { RunningCard(tool, server) }
    }
}

// Before the start

@Composable
private fun StartCard(tool: NetServerTool) {
    AppCard {
        val hint = t("The PS3 looks for backups in the subfolders GAMES, PS3ISO, PS2ISO, PSXISO, PSPISO and others.")
        FolderInput(tool.folder, t("Folder for the backups"), hint, !tool.isBusy, canClear = !tool.lists.isEmpty) { tool.look() }
        val found = tool.found
        if (tool.folder.folder != null && found != null) {
            if (found.isEmpty()) {
                Notice(t("This folder has none of these subfolders yet. Create them and copy your backups into them."), AppIcons.Info, palette.warn, palette.warnSoft) {
                    LinkButton(t("Create the subfolders"), AppIcons.FolderPlus, Modifier.flush(), !tool.isBusy) { tool.createStructure() }
                }
            } else {
                val filled = found.filter { it.second > 0 }
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Icon(if (filled.isEmpty()) AppIcons.Info else AppIcons.CircleCheck, null, Modifier.padding(top = 1.dp).size(18.dp), if (filled.isEmpty()) palette.warn else palette.ok)
                    val text = if (filled.isEmpty()) t("The subfolders are still empty. Copy your backups into them.") else Texts.listOf(filled.map { (name, count) -> "$name ($count)" })
                    Text(text, style = MaterialTheme.typography.bodyMedium, color = palette.fg)
                }
            }
        }
    }
    val job = tool.job
    if (job != null && job.isActive) ProgressCard(job, tool::cancel) else PrimaryButton(t("Start sharing"), AppIcons.Play, Modifier.fillMaxWidth()) { tool.start() }
    tool.result?.takeIf { it.message.isNotEmpty() }?.let { ResultCard(it) { tool.result = null } }
}

@Composable
private fun Extras(tool: NetServerTool) {
    val isFree = !tool.isBusy
    val chosen = listOf(
        "${t("Port")} ${tool.port ?: "?"}",
        if (tool.isOnlyForPs3) t("Only the PS3 from the settings may connect") else null,
        if (tool.allowsChanges) t("The PS3 may change files") else null,
    )
    ExpandCard(t("Options"), summary = Texts.listOf(chosen)) {
        val portError = if (tool.port in 1024..65535) null else t("Enter a port from 1024 to 65535.")
        NumberInput(tool.port, tool::changePort, t("Port"), Modifier.fillMaxWidth(), t("webMAN MOD uses 38008 if nothing else is set."), portError, isFree)
        SwitchRow(tool.isOnlyForPs3, tool::restrict, t("Only the PS3 from the settings may connect"), enabled = isFree)
        if (tool.isOnlyForPs3) ConsoleField(tool.console, isFree)
        SwitchRow(tool.allowsChanges, tool::allowChanges, t("The PS3 may change files"), help = t("Programs on the PS3 can copy files into the shared folders and delete them."), enabled = isFree)
        if (tool.folder.folder != null) SecondaryButton(t("Create the subfolders"), AppIcons.FolderPlus, enabled = isFree) { tool.createStructure() }
    }
    FolderLists(tool)
    ExpandCard(t("What belongs in which folder"), summary = Texts.firstOf(NetServerFolders.contents.map { it.name })) {
        DetailList(NetServerFolders.contents.map { DetailRow(it.name, it.description) })
    }
}

@Composable
private fun FolderLists(tool: NetServerTool) = ExpandCard(t("Folder lists"), summary = tool.lists.summary()) {
    Hint(t("With these lists, folders from different drives appear as one folder on the PS3. The files stay where they are."))
    tool.listed.orEmpty().groupBy { it.list }.forEach { (name, folders) ->
        Column {
            Heading(name)
            folders.forEach { entry ->
                Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                    Icon(AppIcons.Folder, null, Modifier.size(20.dp), if (entry.problem == null) palette.fgDim else palette.warn)
                    Column(Modifier.weight(1f)) {
                        Text(entry.place, style = MaterialTheme.typography.bodyMedium, color = palette.fg)
                        entry.problem?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = palette.warn) }
                    }
                    IconAction(AppIcons.X, t("Remove from list"), enabled = !tool.isBusy) { tool.removeFromList(entry) }
                }
            }
        }
    }
    SecondaryButton(t("Add folder"), AppIcons.FolderPlus, enabled = !tool.isBusy) { tool.addToList() }
}

// While the server runs

@Composable
private fun RunningCard(tool: NetServerTool, server: NetServer) {
    val addresses = tool.addresses
    AppCard(if (tool.keepsScreenOn) Modifier.keepScreenOn() else Modifier) {
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
            IconPlate(AppIcons.Server, palette.ok, palette.okSoft)
            Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                Heading(t("The PS3 can use the shared folders"))
                Hint(if (server.options.share.folder == null) t("Folder lists") else server.options.share.location, maxLines = 2)
            }
        }
        if (addresses?.isEmpty() == true) Notice(t("This device has no network connection. Connect it to the Wi-Fi network that the console uses."), AppIcons.Unplug, palette.warn, palette.warnSoft)
        if (tool.missing.isNotEmpty()) Notice(tool.missing.joinToString("\n"), AppIcons.TriangleExclamationPoint, palette.warn, palette.warnSoft)
        addresses?.forEach { BigValue(t("IP address"), it) }
        BigValue(t("Port"), server.port.toString())
        val status = if (tool.clients.isEmpty()) t("No console is connected at the moment.") else t("Connected: {0}", Texts.listOf(tool.clients))
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Icon(if (tool.clients.isEmpty()) AppIcons.Circle else AppIcons.CircleCheck, null, Modifier.padding(top = 1.dp).size(18.dp), if (tool.clients.isEmpty()) palette.fgMuted else palette.ok)
            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(status, style = MaterialTheme.typography.bodyMedium, color = palette.fg)
                val speed = if (tool.speed > 0 && tool.clients.isNotEmpty()) Texts.inOrder(ByteSize.formatSpeed(tool.speed.toDouble())) else null
                if (tool.bytesSent > 0) Hint(Texts.listOf(listOf(t("Sent: {0}", ByteSize.format(tool.bytesSent)), speed)))
            }
        }
        val isStopping = tool.job?.isStopping == true
        PrimaryButton(if (isStopping) t("Stopping") else t("Stop sharing"), AppIcons.CircleStop, Modifier.fillMaxWidth(), !isStopping, tool::cancel)
        Hint(t("You can turn off the screen or use other apps. Sharing goes on until you stop it."))
        SwitchRow(tool.keepsScreenOn, tool::keepScreenOn, t("Keep the screen on"), help = t("With the screen off, Android saves power on Wi-Fi. When games stutter, turn this on and leave this page open."))
    }
}

/** A value that the user types on the PS3. It is large, can be selected and has a button that copies it. */
@Composable
private fun BigValue(label: String, value: String) {
    Row(Modifier.fillMaxWidth().clip(MaterialTheme.shapes.medium).background(palette.bgSunken).padding(start = 14.dp, end = 4.dp, top = 6.dp, bottom = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(label, style = MaterialTheme.typography.labelMedium, color = palette.fgDim)
            SelectionContainer { Text(value, style = MaterialTheme.typography.headlineMedium, color = palette.fg) }
        }
        CopyAction { value }
    }
}

@Composable
private fun OnThePs3(tool: NetServerTool) = Section(t("On the PS3")) {
    val setup = tool.setup
    if (setup is Setup.Entered) {
        Notice(t("webMAN MOD on the PS3 knows this device as {0}. After a scan for games the backups are on the XMB.", setup.name), AppIcons.CircleCheck, palette.ok, palette.okSoft)
        if (tool.isScanning) {
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                CircularProgressIndicator(Modifier.size(20.dp), palette.accent, 2.dp)
                Hint(t("Waiting for the PS3"))
            }
        } else {
            SecondaryButton(t("Scan for games"), AppIcons.FolderSync, Modifier.fillMaxWidth()) { tool.scanGames() }
        }
        tool.scan?.let { Text(it, style = MaterialTheme.typography.bodyMedium, color = palette.fg) }
        SecondaryButton(t("Open webMAN MOD"), AppIcons.Gamepad2, Modifier.fillMaxWidth()) { AppHost.openTool("ps3.webman") }
    } else {
        Text(
            t("Open the setup of webMAN MOD, turn on one of the network servers (net0 to net4) and enter the address and the port shown above. After a scan for games the backups are on the XMB."),
            style = MaterialTheme.typography.bodyMedium,
            color = palette.fg,
        )
        ConsoleField(tool.console, onChange = tool::forgetSetup)
        if (tool.console.host.isEmpty()) {
            Hint(t("With the address of the PS3 you can open the setup on this device and paste the address of the server."))
        } else {
            if (setup == Setup.Missing) Hint(t("webMAN MOD answers, but this device is not in its setup yet."))
            SetupButton(tool)
        }
    }
}

/** Opens the setup in the browser. The address is copied, so the user only has to paste it there. */
@Composable
private fun SetupButton(tool: NetServerTool) {
    val address = tool.addresses?.firstOrNull()
    SecondaryButton(t("Copy the address and open the setup"), AppIcons.ExternalLink, Modifier.fillMaxWidth(), address != null) {
        address?.let(FileActions::copy)
        tool.openSetup()
    }
}
