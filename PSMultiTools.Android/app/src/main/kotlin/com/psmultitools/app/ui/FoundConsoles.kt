package com.psmultitools.app.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.psmultitools.app.shell.ConsoleSearch
import com.psmultitools.app.shell.FinderState
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ConsoleInfo
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.net.FoundConsole
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t

/** Name for the list: the one that the user gave the console, or its type. */
val FoundConsole.title: String get() = name.ifEmpty { console?.let { ConsoleInfo.of(it).name } ?: t("Unknown device") }

/** Address, type, version and what answers on the console. */
val FoundConsole.details: String
    get() = Texts.listOf(
        listOf(
            address,
            console?.let { ConsoleInfo.of(it).name }?.takeIf { it != title },
            version.ifEmpty { null }?.let { t("System software {0}", it) },
            if (isStandby) t("Rest mode") else null,
        ) + services,
    )

/** The window that searches the network and lets the user choose a console. */
@Composable
fun ConsoleSearchSheet() {
    val request = ConsoleSearch.request ?: return
    val finder = ConsoleSearch.finder
    BottomSheet({ request.close(null) }, t("Find consoles")) {
        FinderStatus(finder)
        // Consoles of another type are listed too, because not every console says what it is.
        if (finder.found.isNotEmpty()) {
            ListCard {
                finder.found.sortedBy { it.console != request.console }.forEachIndexed { i, item ->
                    if (i > 0) RowDivider()
                    ListRow(item.title, text = item.details, leading = { ConsolePicture(item.console) }) { request.close(item) }
                }
            }
        }
        if (!finder.isRunning) LinkButton(t("Search again"), AppIcons.RefreshCw, Modifier.flush()) { finder.start() }
    }
}

/** Says what the search is doing, and what to check when it finds nothing. */
@Composable
fun FinderStatus(finder: FinderState, modifier: Modifier = Modifier) {
    Column(modifier, Arrangement.spacedBy(10.dp)) {
        val error = finder.error
        when {
            finder.isRunning -> {
                Hint(t("Searching your network. This takes a few seconds."))
                JobBar(null)
            }
            error != null -> ErrorText(error)
            finder.found.isEmpty() -> Hint(t("No console has answered. Turn the console on, start its FTP server or etaHEN, GoldHEN or webMAN MOD, and check that this device and the console use the same network."))
            else -> Hint(t(finder.found.size, "{0} device found", "{0} devices found", finder.found.size))
        }
    }
}

@Composable
fun ConsolePicture(console: ConsoleId?) {
    if (console == null) IconPlate(AppIcons.Router, palette.fgDim, palette.bgControl, 44.dp) else ConsolePlate(ConsoleInfo.of(console), 44.dp)
}
