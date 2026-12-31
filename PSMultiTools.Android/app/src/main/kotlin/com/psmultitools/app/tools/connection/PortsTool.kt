package com.psmultitools.app.tools.connection

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.JobKind
import com.psmultitools.app.jobs.JobState
import com.psmultitools.app.jobs.ResultState
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.net.HomeNetwork
import com.psmultitools.app.net.LocalNetworkPermissionException
import com.psmultitools.app.storage.FileActions
import com.psmultitools.app.theme.*
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.ConsoleField
import com.psmultitools.app.ui.ConsoleState
import com.psmultitools.app.ui.ListCard
import com.psmultitools.app.ui.ListRow
import com.psmultitools.app.ui.LocalPageWidth
import com.psmultitools.app.ui.NumberInput
import com.psmultitools.app.ui.PrimaryButton
import com.psmultitools.app.ui.ResultCard
import com.psmultitools.app.ui.RowDivider
import com.psmultitools.app.ui.SecondaryButton
import com.psmultitools.app.ui.Text
import com.psmultitools.app.ui.ToolPage
import com.psmultitools.app.ui.WidePage
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.io.Operation
import com.psmultitools.core.net.HostNames
import com.psmultitools.core.ps5.PortCheck
import com.psmultitools.core.ps5.PortResult
import com.psmultitools.core.ps5.PortState
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t

/** Shows which services of a PS5 answer, and opens the page that uses one of them. */
class PortsTool(info: ToolInfo) : Tool(info) {
    private val console = ConsoleState(ConsoleId.PS5)
    private val ports = PortCheck()
    private var own by mutableStateOf<Int?>(null)
    private var ownError by mutableStateOf<String?>(null)
    private var isShown = false

    /** The check starts by itself when the address is known, except when Android would have to ask the user first. */
    override fun onShown() {
        isShown = true
        if (HostNames.isValid(console.host) && HomeNetwork.isAllowed(AppHost.context)) checkAll()
    }

    override fun onHidden() {
        isShown = false
        cancel()
    }

    private fun checkAll() {
        val host = console.require()?.host ?: return
        check { ports.checkAll(host, it) }
    }

    private fun checkOwn() {
        val port = own?.takeIf(HostNames::isValidPort)
        ownError = if (port == null) t("Enter a port from 1 to 65535.") else null
        val host = console.require()?.host
        if (host != null && port != null) check { ports.checkOwn(host, port, it) }
    }

    private fun check(work: (Operation) -> String) = launch {
        if (!AppHost.permissions.localNetwork()) {
            showError(LocalNetworkPermissionException())
            return@launch
        }
        perform(t("Checking {0}", console.host), JobKind.Short) { operation ->
            val summary = work(operation)
            ToolResult(summary, if (ports.results.value.any { it.state == PortState.Open }) ResultState.Good else ResultState.Warning)
        }
        if (job?.state != JobState.Cancelled) return@launch
        result = null
        // The user is back on the page already. This check has kept the new one from starting.
        if (isShown && HostNames.isValid(console.host)) checkAll()
    }

    @Composable
    override fun Page() {
        val results by ports.results.collectAsStateWithLifecycle()
        val isWide = LocalPageWidth.current >= WidePage
        ToolPage(this, hasPanel = false, side = if (isWide) ({ Services(results) }) else null) {
            AppCard {
                ConsoleField(console, !isBusy) {
                    ports.reset()
                    result = null
                }
                PrimaryButton(t("Check ports"), AppIcons.RefreshCw, Modifier.fillMaxWidth(), !isBusy, ::checkAll)
            }
            result?.let { ResultCard(it) }
            if (!isWide) Services(results)
            AppCard {
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    NumberInput(
                        own,
                        {
                            own = it
                            ownError = null
                        },
                        t("Other port"),
                        Modifier.weight(1f),
                        error = ownError,
                        enabled = !isBusy,
                    )
                    SecondaryButton(t("Check"), AppIcons.Search, Modifier.padding(top = 10.dp), !isBusy, onClick = ::checkOwn)
                }
            }
        }
    }

    @Composable
    private fun Services(results: List<PortResult>) = ListCard {
        results.forEachIndexed { index, item ->
            if (index > 0) RowDivider()
            val service = item.service
            val open = if (item.state == PortState.Open) opener(service.port) else null
            ListRow(
                service.name,
                text = Texts.listOf(listOf(service.provider, item.state.text)),
                leading = { StateIcon(item.state) },
                trailing = {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(service.port.toString(), style = MaterialTheme.typography.titleSmall, color = if (item.state == PortState.Closed) palette.fgMuted else palette.fg)
                        if (open != null) Icon(AppIcons.ChevronRight, null, Modifier.size(18.dp), palette.fgMuted)
                    }
                },
                onClick = open,
            )
        }
    }

    @Composable
    private fun StateIcon(state: PortState) = when (state) {
        PortState.Open -> Icon(AppIcons.CircleCheck, null, Modifier.size(22.dp), palette.ok)
        PortState.Closed -> Icon(AppIcons.CircleX, null, Modifier.size(22.dp), palette.fgMuted)
        PortState.Checking -> CircularProgressIndicator(Modifier.size(22.dp), palette.accent, 2.5.dp, palette.bgControl)
        PortState.Unknown -> Icon(AppIcons.Circle, null, Modifier.size(22.dp), palette.fgMuted)
    }

    /** Opens the page for a service that answers, already with its port. */
    private fun opener(port: Int): (() -> Unit)? {
        val address = console.address
        return when (port) {
            9020, 9021 -> toolOpener("payload.sender") { AppHost.settings.setConsole(ConsoleId.PS5, address.copy(payloadPort = port)) }
            50000 -> toolOpener("payload.sender")
            1337, 2121 -> toolOpener("ftp.browser") { AppHost.settings.setConsole(ConsoleId.PS5, address.copy(ftpPort = port)) }
            3232, 9081 -> ({ KernelLogTool.show(port) })
            2323 -> toolOpener("ps5.status")
            9090, 12800 -> toolOpener("ps5.pkg-sender")
            8080, 8084 -> ({ FileActions.browse("http://${address.host}:$port/") })
            else -> null
        }
    }

    private fun toolOpener(id: String, prepare: () -> Unit = {}): (() -> Unit)? = AppHost.tools.find(id)?.let { info ->
        {
            prepare()
            // A page from before can still show another console.
            AppHost.tools.page(info).useConsole(ConsoleId.PS5)
            AppHost.openTool(id)
        }
    }
}
