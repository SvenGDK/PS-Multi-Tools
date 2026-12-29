package com.psmultitools.app.tools.connection

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.psmultitools.app.AppHost
import com.psmultitools.app.net.HomeNetwork
import com.psmultitools.app.shell.DialogChoice
import com.psmultitools.app.shell.FinderState
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ConsoleInfo
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.ConsolePicture
import com.psmultitools.app.ui.FinderStatus
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.Text
import com.psmultitools.app.ui.ToolPage
import com.psmultitools.app.ui.details
import com.psmultitools.app.ui.title
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.net.FoundConsole
import com.psmultitools.core.text.t

/** Finds the consoles in the network and saves their addresses for all tools. */
class FinderTool(info: ToolInfo) : Tool(info) {
    private val finder = FinderState()

    override fun onHidden() = finder.stop()

    private fun use(item: FoundConsole) = launch {
        val console = item.console ?: AppHost.dialogs.choose(t("Which console is {0}?", item.address), ConsoleInfo.connected.map { DialogChoice(it, ConsoleInfo.of(it).name, ConsoleInfo.of(it).fullName) }) ?: return@launch
        AppHost.settings.setConsole(console, AppHost.settings.current.console(console).copy(host = item.address))
        AppHost.settings.update { it.copy(lastConsole = console) }
        AppHost.toast(t("{0} is the address of your {1} now.", item.address, ConsoleInfo.of(console).name))
    }

    @OptIn(ExperimentalLayoutApi::class)
    @Composable
    override fun Page() = ToolPage(this) {
        // The first search starts by itself, except when Android would have to ask the user first.
        LaunchedEffect(Unit) { if (!finder.hasRun && HomeNetwork.isAllowed(AppHost.context)) finder.start() }
        AppCard {
            if (finder.isRunning || finder.hasRun) FinderStatus(finder) else Hint(t("This device and the consoles have to use the same network."))
            if (finder.isRunning) SecondaryButton(t("Stop"), AppIcons.CircleStop) { finder.stop() } else PrimaryButton(if (finder.hasRun) t("Search again") else t("Search"), AppIcons.SatelliteDish) { finder.start() }
        }
        finder.found.forEach { item -> FoundCard(item) }
    }

    @OptIn(ExperimentalLayoutApi::class)
    @Composable
    private fun FoundCard(item: FoundConsole) = AppCard {
        Row(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically) {
            ConsolePicture(item.console)
            Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                Text(item.title, style = MaterialTheme.typography.titleMedium, color = palette.fg)
                Hint(item.details)
            }
        }
        val isUsed = AppHost.settings.current.consoles.any { it.value.host == item.address && (item.console == null || it.key == item.console) }
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            if (isUsed) {
                SecondaryButton(t("Saved address"), AppIcons.Check, enabled = false) {}
            } else {
                SecondaryButton(t("Use this address"), AppIcons.Save) { use(item) }
            }
            if (isUsed && item.console == ConsoleId.PS5 && AppHost.tools.find("ps5.ports") != null) SecondaryButton(t("Port check"), AppIcons.Network) { AppHost.openTool("ps5.ports") }
        }
    }
}
