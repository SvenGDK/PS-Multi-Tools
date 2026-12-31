package com.psmultitools.app.tools.ps3

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.net.toUri
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.JobKind
import com.psmultitools.app.jobs.JobState
import com.psmultitools.app.jobs.ResultState
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.net.HomeNetwork
import com.psmultitools.app.shell.DialogChoice
import com.psmultitools.app.storage.Documents
import com.psmultitools.app.storage.FileActions
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.ConsoleState
import com.psmultitools.app.ui.FolderState
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.describe
import com.psmultitools.core.net.HostNames
import com.psmultitools.core.ps3.NetIsoClient
import com.psmultitools.core.ps3.NetServer
import com.psmultitools.core.ps3.NetServerFolders
import com.psmultitools.core.ps3.NetServerLists
import com.psmultitools.core.ps3.NetServerOptions
import com.psmultitools.core.ps3.NetServerShare
import com.psmultitools.core.ps3.WebManClient
import com.psmultitools.core.ps3.WebManCommands
import com.psmultitools.core.ps3.WebManPage
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Shares folders of this device with a PS3. The server runs as a job until the user stops it. */
internal class NetServerTool(info: ToolInfo) : Tool(info) {
    /** What webMAN MOD on the PS3 knows about this server. */
    sealed interface Setup {
        /** The PS3 does not answer, or its address is missing. */
        data object Unknown : Setup

        data object Missing : Setup

        /** @property name Name of the server on the PS3, for example "net0". */
        data class Entered(val name: String) : Setup
    }

    /**
     * A folder on one of the lists.
     * @property place The place for the user.
     * @property problem Why it cannot be opened, or null.
     */
    class Listed(val list: String, val address: String, val place: String, val problem: String?)

    val folder = FolderState("ps3.netsrv.folder")
    val console = ConsoleState(ConsoleId.PS3)
    var port by mutableStateOf(AppHost.settings.value(PORT)?.toIntOrNull() ?: NetIsoClient.DEFAULT_PORT as Int?)
        private set
    var isOnlyForPs3 by mutableStateOf(AppHost.settings.value(ONLY) == "true")
        private set
    var allowsChanges by mutableStateOf(AppHost.settings.value(CHANGES) == "true")
        private set
    var keepsScreenOn by mutableStateOf(AppHost.settings.value(SCREEN) == "true")
        private set
    var lists by mutableStateOf(NetServerLists.parse(AppHost.settings.value(LISTS)))
        private set

    /** The folders on the lists, null until they were read. */
    var listed by mutableStateOf<List<Listed>?>(null)
        private set

    /** Names of the known subfolders in the chosen folder with the number of their entries, null until they were read. */
    var found by mutableStateOf<List<Pair<String, Int>>?>(null)
        private set

    /** What is wrong with folders of the lists that the running server leaves out. */
    var missing by mutableStateOf(emptyList<String>())
        private set

    /** The running server. */
    var server by mutableStateOf<NetServer?>(null)
        private set

    /** Addresses of this device for the PS3, null until they are known. */
    var addresses by mutableStateOf<List<String>?>(null)
        private set
    var clients by mutableStateOf(emptyList<String>())
        private set
    var bytesSent by mutableLongStateOf(0L)
        private set

    /** Bytes per second. */
    var speed by mutableLongStateOf(0L)
        private set
    var setup by mutableStateOf<Setup>(Setup.Unknown)
        private set

    /** Answer to the scan for games, null before the first one. */
    var scan by mutableStateOf<String?>(null)
        private set
    var isScanning by mutableStateOf(false)
        private set

    private var isOnScreen = false
    private var checks = 0

    override fun onShown() {
        isOnScreen = true
        val running = server
        if (running != null) {
            checkSetup(running)
        } else {
            look()
            readLists()
        }
    }

    override fun onHidden() {
        isOnScreen = false
    }

    // Folders

    /** Reads which subfolders the chosen folder has. */
    fun look() = launch {
        found = null
        val chosen = folder.folder ?: return@launch
        val names = try {
            inBackground { operation ->
                val inside = chosen.list().filterIsInstance<StorageFolder>().associateBy { it.name.uppercase() }
                NetServerFolders.contents.mapNotNull { content ->
                    operation.throwIfCancelled()
                    inside[content.name]?.let { content.name to it.list().count { entry -> !entry.name.startsWith('.') } }
                }
            }
        } catch (error: Exception) {
            if (error is CancellationException) throw error
            if (folder.folder === chosen) folder.error = describe(error)
            return@launch
        }
        if (folder.folder === chosen) found = names
    }

    fun createStructure() = launch {
        val chosen = folder.folder ?: return@launch
        val created = load(t("Creating {0}", Texts.firstOf(NetServerFolders.contents.map { it.name }))) { NetServerFolders.createStructure(chosen) } ?: return@launch
        AppHost.toast(NetServerFolders.structureText(created))
        look()
    }

    fun changePort(value: Int?) {
        port = value
        result = null
        AppHost.settings.setValue(PORT, value?.toString())
    }

    fun restrict(value: Boolean) {
        isOnlyForPs3 = value
        AppHost.settings.setValue(ONLY, value.toString())
    }

    fun allowChanges(value: Boolean) {
        allowsChanges = value
        AppHost.settings.setValue(CHANGES, value.toString())
    }

    fun keepScreenOn(value: Boolean) {
        keepsScreenOn = value
        AppHost.settings.setValue(SCREEN, value.toString())
    }

    // Folder lists

    private fun readLists() = launch {
        val current = lists
        val entries = inBackground {
            NetServerFolders.contents.flatMap { content ->
                current.of(content.name).map { address ->
                    val uri = address.toUri()
                    try {
                        Listed(content.name, address, Documents.folder(AppHost.context, uri).location, null)
                    } catch (error: UserException) {
                        Listed(content.name, address, Documents.locationOf(uri, uri.lastPathSegment.orEmpty()), error.message)
                    }
                }
            }
        }
        if (lists === current) listed = entries
    }

    private fun change(value: NetServerLists) {
        lists = value
        AppHost.settings.setValue(LISTS, if (value.isEmpty) null else value.toJson())
        readLists()
    }

    fun addToList() = launch {
        val content = AppHost.dialogs.choose(t("What is in the folder?"), NetServerFolders.contents.map { DialogChoice(it, it.name, it.description) }) ?: return@launch
        val chosen = AppHost.pickers.folder() ?: return@launch
        try {
            change(lists.plus(content.name, Documents.addressOf(chosen).toString(), chosen.location))
        } catch (error: UserException) {
            showError(error)
        }
    }

    fun removeFromList(entry: Listed) = change(lists.minus(entry.list, entry.address))

    // The server

    fun start() = launch {
        val chosen = folder.folder
        val lists = lists
        if (chosen == null && lists.isEmpty) {
            folder.require()
            return@launch
        }
        val only = if (isOnlyForPs3) console.require()?.host else null
        if (isOnlyForPs3 && only == null) {
            // The field with the address is in a card that can be closed.
            result = ToolResult(console.hostError.orEmpty(), ResultState.Bad)
            return@launch
        }
        val port = port ?: 0
        val writes = allowsChanges
        scan = null
        val left = ArrayList<String>()
        perform(t("Sharing backups with the PS3"), JobKind.Console) { operation ->
            // A folder that is gone is reported now and not when the console opens it.
            chosen?.list()
            val share = NetServerShare(chosen, if (lists.isEmpty) emptyMap() else open(lists, chosen != null, left::add))
            left.forEach(operation::log)
            if (port == 0) throw UserException(t("Enter a port from 1024 to 65535."))
            NetServer.run(NetServerOptions(share, port, only, writes), operation) { started -> AppHost.scope.launch { show(started, left) } }
            null
        }
        server = null
        // The user has stopped it. There is nothing to report.
        if (job?.state == JobState.Cancelled) result = null
        look()
        readLists()
    }

    /** Opens the folders of the lists. Folders on a drive that is not connected are left out. */
    private fun open(lists: NetServerLists, hasFolder: Boolean, onMissing: (String) -> Unit): Map<String, List<StorageFolder>> = try {
        lists.open({ Documents.folder(AppHost.context, it.toUri()) }) { address, error -> onMissing(Texts.titled(Documents.locationOf(address.toUri(), address), describe(error))) }.lists
    } catch (error: UserException) {
        if (!hasFolder) throw error
        emptyMap()
    }

    private fun show(started: NetServer, left: List<String>) {
        if (!isBusy) return
        server = started
        missing = left
        addresses = null
        setup = Setup.Unknown
        clients = emptyList()
        bytesSent = 0
        speed = 0
        follow(started)
    }

    /** Keeps the page and the notification up to date as long as the server runs. */
    private fun follow(started: NetServer) = launch {
        val history = ArrayDeque<Long>()
        var second = 0
        while (server === started) {
            if (second++ % 5 == 0) {
                val now = inBackground { NetServer.addressesFor(console.host) }
                val isNew = now != addresses
                addresses = now
                if (isNew) checkSetup(started)
            }
            clients = started.clients.value
            bytesSent = started.bytesSent
            history.addLast(bytesSent)
            if (history.size > SPEED_TIME + 1) history.removeFirst()
            speed = if (history.size > 1) (history.last() - history.first()) / (history.size - 1) else 0
            tell()
            delay(1000)
        }
    }

    /** Shows the state in the notification, where it can be read with the app in the background. */
    private fun tell() {
        val text = if (clients.isEmpty()) t("No console is connected at the moment.") else Texts.listOf(listOf(t("Connected: {0}", Texts.listOf(clients)), t("Sent: {0}", ByteSize.format(bytesSent))))
        val current = job?.takeIf { it.isActive && !it.isStopping && it.progress.status != text } ?: return
        try {
            current.operation.begin(text)
        } catch (_: CancellationException) {
            // The user has stopped the server at this moment.
        }
    }

    /**
     * Looks from time to time whether the PS3 has this server in its setup, as long as the page is visible.
     * A new call ends the old one, so a change of the address is looked at soon.
     */
    private fun checkSetup(started: NetServer, wait: Long = 0) = launch {
        val round = ++checks
        delay(wait)
        while (server === started && round == checks && isOnScreen) {
            val host = console.host
            val own = addresses.orEmpty()
            if (own.isNotEmpty() && setup !is Setup.Entered && HostNames.isValid(host) && HomeNetwork.isAllowed(AppHost.context)) {
                val next = try {
                    inBackground { operation ->
                        val servers = WebManClient(host).listServers(operation)
                        val match = servers.firstOrNull { it.port == started.port && it.host in own }
                        if (match != null) Setup.Entered(match.name) else if (servers.isNotEmpty() || WebManClient(host).isReachable(operation)) Setup.Missing else Setup.Unknown
                    }
                } catch (_: UserException) {
                    Setup.Unknown
                }
                if (console.host == host && round == checks) setup = next
            }
            delay(10_000)
        }
    }

    /** The address of the PS3 has changed. */
    fun forgetSetup() {
        setup = Setup.Unknown
        scan = null
        server?.let { checkSetup(it, 1500) }
    }

    fun openSetup() {
        val address = console.require() ?: return
        FileActions.browse(WebManClient(address.host).addressOf(WebManPage.Setup.path))
    }

    /** Lets webMAN MOD look for the games of this device. The job of this tool is the server, so the scan runs next to it. */
    fun scanGames() = launch {
        val address = console.require() ?: return@launch
        if (isScanning) return@launch
        val command = WebManCommands.find("refresh")
        scan = null
        isScanning = true
        scan = try {
            inBackground { command.resultOf(WebManClient(address.host).send(command, emptyList(), it)) }
        } catch (error: UserException) {
            describe(error)
        } finally {
            isScanning = false
        }
    }

    @Composable
    override fun Page() = NetServerPage(this)

    private companion object {
        const val PORT = "ps3.netsrv.port"
        const val ONLY = "ps3.netsrv.only"
        const val CHANGES = "ps3.netsrv.changes"
        const val LISTS = "ps3.netsrv.lists"
        const val SCREEN = "ps3.netsrv.screen"

        /** The speed is the average of so many seconds. */
        const val SPEED_TIME = 4
    }
}
