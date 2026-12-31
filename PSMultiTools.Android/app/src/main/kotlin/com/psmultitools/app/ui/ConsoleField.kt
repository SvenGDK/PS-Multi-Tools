package com.psmultitools.app.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.psmultitools.app.AppHost
import com.psmultitools.app.settings.ConsoleAddress
import com.psmultitools.app.shell.ConsoleSearch
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.ConsoleInfo
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.io.UserException
import com.psmultitools.core.net.Connections
import com.psmultitools.core.net.FoundConsole
import com.psmultitools.core.net.HostNames
import com.psmultitools.core.text.t
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** The part of the address that a tool needs. */
enum class ConsolePort {
    None,
    Ftp,
    Payload,
}

/** The console that a tool talks to. The address is the one of the settings, so all tools share it. */
class ConsoleState(val choices: List<ConsoleId>, val port: ConsolePort = ConsolePort.None) {
    constructor(console: ConsoleId, port: ConsolePort = ConsolePort.None) : this(listOf(console), port)

    var console by mutableStateOf(AppHost.settings.current.lastConsole?.takeIf { it in choices } ?: choices.first())
        private set
    var hostError by mutableStateOf<String?>(null)
        private set
    var portError by mutableStateOf<String?>(null)
        private set

    val address: ConsoleAddress get() = AppHost.settings.current.console(console)

    val host: String get() = address.host

    val portNumber: Int
        get() = when (port) {
            ConsolePort.Ftp -> address.ftpPort
            ConsolePort.Payload -> address.payloadPort
            ConsolePort.None -> 0
        }

    fun choose(value: ConsoleId) {
        if (value !in choices || value == console) return
        console = value
        clearErrors()
        AppHost.settings.update { it.copy(lastConsole = value) }
    }

    fun setHost(value: String) {
        clearErrors()
        AppHost.settings.setConsole(console, address.copy(host = value.trim()))
    }

    fun setPort(value: Int?) {
        clearErrors()
        val number = value ?: 0
        AppHost.settings.setConsole(console, if (port == ConsolePort.Ftp) address.copy(ftpPort = number) else address.copy(payloadPort = number))
    }

    /** Takes over a console that the search has found: its address, and also which console it is, when the device says that. */
    fun use(found: FoundConsole) {
        found.console?.let(::choose)
        setHost(found.address)
    }

    /** The address, or null with an error at the field when something is missing. */
    fun require(): ConsoleAddress? {
        val address = address
        hostError = when {
            address.host.isEmpty() -> t("Enter the IP address of the console.")
            !HostNames.isValid(address.host) -> t("Enter an IP address such as 192.168.0.20.")
            else -> null
        }
        portError = if (port != ConsolePort.None && portNumber !in 1..65535) t("Enter a port from 1 to 65535.") else null
        return if (hostError == null && portError == null) address else null
    }

    private fun clearErrors() {
        hostError = null
        portError = null
    }
}

/** Lets the user choose the console and enter its address, search for it in the network and test the connection. */
@Composable
fun ConsoleField(state: ConsoleState, enabled: Boolean = true, help: String = "", onChange: () -> Unit = {}) {
    val scope = rememberCoroutineScope()
    var test by remember(state.console, state.host, state.portNumber) { mutableStateOf<Pair<Boolean, String>?>(null) }
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        if (state.choices.size > 1) {
            ChipChoice(state.console, state.choices, { state.choose(it); onChange() }, enabled = enabled) { ConsoleInfo.of(it).name }
        }
        val host = @Composable { modifier: Modifier ->
            HostInput(state.console, state.host, { state.setHost(it); onChange() }, state.hostError, modifier, enabled, state.choices) { state.use(it); onChange() }
        }
        val port = @Composable { modifier: Modifier ->
            if (state.port != ConsolePort.None) PortInput(state.portNumber, { state.setPort(it); onChange() }, if (state.port == ConsolePort.Ftp) t("FTP port") else t("Payload port"), state.portError, modifier, enabled)
        }
        val canTest = state.port != ConsolePort.None && state.host.isNotEmpty()
        val testButton = @Composable { modifier: Modifier ->
            LinkButton(t("Test"), AppIcons.PlugZap, modifier, enabled) {
                state.require() ?: return@LinkButton
                scope.launch { testConnection(state) { test = it } }
            }
        }
        BoxWithConstraints {
            val width = with(LocalDensity.current) { constraints.maxWidth.toDp() }
            // On narrow pages, the address gets the whole line. "192.168.178.123" would not fit next to the port.
            val isNarrow = state.port != ConsolePort.None && !hasLargeText && width < 330.dp
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                when {
                    hasLargeText -> {
                        host(Modifier)
                        port(Modifier)
                    }
                    isNarrow -> {
                        host(Modifier)
                        Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween) {
                            port(Modifier.width(140.dp))
                            // The label of the field needs some room above its frame.
                            if (canTest) testButton(Modifier.padding(top = 12.dp))
                        }
                    }
                    else -> Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(10.dp)) {
                        host(Modifier.weight(1f))
                        port(Modifier.width(if (width < 460.dp) 140.dp else 170.dp))
                    }
                }
                if (help.isNotEmpty()) Hint(help)
                if (isNarrow) test?.let { Hint(it.second) }
                else if (canTest) Row(verticalAlignment = Alignment.CenterVertically) {
                    Hint(test?.second.orEmpty(), Modifier.weight(1f))
                    testButton(Modifier)
                }
            }
        }
    }
}

private suspend fun testConnection(state: ConsoleState, show: (Pair<Boolean, String>) -> Unit) {
    if (state.port == ConsolePort.Payload && state.console == ConsoleId.PS4) {
        // Even a connection without data ends the BinLoader, so the test would break what it tests.
        show(false to t("Not tested, because GoldHEN turns its BinLoader off after every connection"))
        return
    }
    if (!AppHost.permissions.localNetwork()) return
    show(false to t("Testing"))
    val isOpen = withContext(Dispatchers.IO) { isOpen(state.host, state.portNumber) }
    show(isOpen to if (isOpen) t("Reachable") else t("No answer on port {0}", state.portNumber))
}

/**
 * The IP address of a console, with a button that searches the network.
 * @param choices The consoles that the search offers.
 * @param onFound Gets the result of the search.
 */
@Composable
fun HostInput(
    console: ConsoleId,
    host: String,
    onChange: (String) -> Unit,
    error: String?,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    choices: List<ConsoleId> = listOf(console),
    onFound: (FoundConsole) -> Unit = { onChange(it.address) },
) {
    val scope = rememberCoroutineScope()
    TextInput(
        host,
        { onChange(it.trim()) },
        t("{0} address", ConsoleInfo.of(console).name),
        modifier,
        placeholder = "192.168.0.20",
        error = error,
        enabled = enabled,
        keyboard = KeyboardOptions(autoCorrectEnabled = false, keyboardType = KeyboardType.Uri),
        trailing = {
            IconAction(AppIcons.SatelliteDish, t("Find consoles"), enabled = enabled, tint = palette.accentText) {
                scope.launch { ConsoleSearch.choose(choices)?.let(onFound) }
            }
        },
    )
}

@Composable
fun PortInput(port: Int, onChange: (Int?) -> Unit, label: String, error: String?, modifier: Modifier = Modifier, enabled: Boolean = true) =
    NumberInput(port.takeIf { it > 0 }, onChange, label, modifier, error = error, enabled = enabled)

private fun isOpen(host: String, port: Int): Boolean = try {
    Connections.isOpen(Connections.resolve(host), port, 3000)
} catch (_: UserException) {
    false
}
