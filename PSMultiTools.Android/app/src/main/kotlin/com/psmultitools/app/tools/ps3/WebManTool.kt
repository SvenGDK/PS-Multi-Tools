package com.psmultitools.app.tools.ps3

import androidx.compose.foundation.lazy.grid.LazyGridState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.toMutableStateList
import com.psmultitools.app.AppHost
import com.psmultitools.app.jobs.JobKind
import com.psmultitools.app.jobs.JobState
import com.psmultitools.app.jobs.ResultState
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.net.HomeNetwork
import com.psmultitools.app.net.LocalNetworkPermissionException
import com.psmultitools.app.storage.FileActions
import com.psmultitools.app.tools.Tool
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.app.ui.ConsoleState
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.library.BackupNames
import com.psmultitools.core.net.HostNames
import com.psmultitools.core.ps3.WebManClient
import com.psmultitools.core.ps3.WebManCommand
import com.psmultitools.core.ps3.WebManCommands
import com.psmultitools.core.ps3.WebManGame
import com.psmultitools.core.ps3.WebManPage
import com.psmultitools.core.ps3.WebManPath
import com.psmultitools.core.ps3.WebManReply
import com.psmultitools.core.ps3.WebManStatus
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlin.coroutines.coroutineContext

/** A backup from the list that webMAN MOD writes when it scans for games. */
internal class ConsoleGame(val path: String, game: WebManGame) {
    private val name = BackupNames.parse(game.title)
    val title: String get() = name.title
    val id: String get() = name.id

    /** Path or web address of the picture, "" when there is none. */
    val picture: String = game.icon

    /** Drive or network server, for example "dev_hdd0" or "net0". */
    val drive: String = path.trimStart('/').substringBefore('/')

    /** Null for movies and games of other consoles. */
    val console: ConsoleId? = when (path.trimStart('/').split('/').getOrNull(1)?.uppercase()) {
        "GAMES", "GAMEZ", "PS3ISO", "GAMEI" -> ConsoleId.PS3
        "PS2ISO" -> ConsoleId.PS2
        "PSXISO", "PSXGAMES" -> ConsoleId.PS1
        "PSPISO", "ISO" -> ConsoleId.PSP
        else -> null
    }

    val isOnServer: Boolean get() = drive.startsWith("net", ignoreCase = true)

    fun matches(search: String): Boolean = title.contains(search, ignoreCase = true) || id.contains(search, ignoreCase = true) || path.contains(search, ignoreCase = true)
}

/** Controls a PS3 with webMAN MOD: starts its games, shows its temperatures and sends commands. */
internal class WebManTool(info: ToolInfo) : Tool(info) {
    /** What the page knows about the console. */
    sealed interface Link {
        /** Nothing, for example because the address is new. */
        data object Unknown : Link

        data object Asking : Link

        /** @property status Null when webMAN MOD sends no temperatures. */
        class Online(val status: WebManStatus?) : Link

        /** The console does not answer or refuses the connection. */
        class Problem(val text: String) : Link

        /** The user has turned it off or restarts it. */
        data object Away : Link
    }

    enum class View { Games, Commands }

    /** The values of a command before it is sent. */
    class Form(val command: WebManCommand, values: List<String>) {
        val values = values.toMutableStateList()
        val errors = mutableStateListOf<String?>().apply { repeat(values.size) { add(null) } }

        fun check(): Boolean {
            command.inputs.forEachIndexed { i, input -> errors[i] = input.check(values[i]) }
            return errors.all { it == null }
        }
    }

    val console = ConsoleState(ConsoleId.PS3)
    var link by mutableStateOf<Link>(Link.Unknown)
        private set

    /** The user waits for the answer to a refresh. */
    var isRefreshing by mutableStateOf(false)
        private set

    /** Null before the first answer. */
    var games by mutableStateOf<List<ConsoleGame>?>(null)
        private set
    var isReadingGames by mutableStateOf(false)
        private set
    var pictures by mutableStateOf<GamePictures?>(null)
        private set
    var search by mutableStateOf("")

    /** Shows only the games of one console, null for all. */
    var filter by mutableStateOf<ConsoleId?>(null)
    var selected by mutableStateOf<ConsoleGame?>(null)
    var form by mutableStateOf<Form?>(null)

    // Both views keep their position when the user switches or leaves the page.
    val gameGrid = LazyGridState()
    val commandGrid = LazyGridState()

    /** The games that match the search and the filter. */
    val shownGames by derivedStateOf {
        val text = search.trim()
        games.orEmpty().filter { (filter == null || it.console == filter) && (text.isEmpty() || it.matches(text)) }
    }

    private var chosenView by mutableStateOf(View.entries.find { it.name == AppHost.settings.value(VIEW) })

    /** Without games the commands come first, until the user chooses. */
    val view: View get() = chosenView ?: if (games.isNullOrEmpty() && !(games == null && (link is Link.Online || link == Link.Asking))) View.Commands else View.Games

    fun show(view: View) {
        chosenView = view
        AppHost.settings.setValue(VIEW, view.name)
    }

    private var watcher: Job? = null

    /** Questions in a row without an answer. */
    private var misses = 0

    override fun onShown() {
        if (link == Link.Unknown && canAsk) link = Link.Asking
        watch()
    }

    override fun onHidden() {
        watcher?.cancel()
        isRefreshing = false
    }

    /** The app only asks by itself when the address is complete and Android allows it already. */
    private val canAsk: Boolean get() = console.host.isNotEmpty() && HostNames.isValid(console.host) && HomeNetwork.isAllowed(AppHost.context)

    /** Forgets everything about the console, because the address has changed. */
    fun forget() {
        watcher?.cancel()
        isRefreshing = false
        link = Link.Unknown
        games = null
        pictures = null
        selected = null
        filter = null
        search = ""
        misses = 0
    }

    /** Asks the console at once. The first time, Android asks the user whether the app may use the network. */
    fun connect() = launch {
        console.require() ?: return@launch
        if (!AppHost.permissions.localNetwork()) {
            showError(LocalNetworkPermissionException())
            return@launch
        }
        if (link !is Link.Online) link = Link.Asking
        isRefreshing = true
        // The user waits, so a missing answer is shown at once.
        misses = 1
        watch()
    }

    // Quiet questions

    /** Asks the console again and again while the page is visible. */
    private fun watch(wait: Long = 0) {
        watcher?.cancel()
        if (!canAsk) return
        launch {
            watcher = coroutineContext[Job]
            delay(wait)
            while (true) {
                // During a command the console is busy, and its answer tells enough.
                if (!isBusy) ask()
                delay(
                    when {
                        // A console that restarts is back after a minute or two. One that is off stays off.
                        link == Link.Away && misses < 20 -> 8_000
                        misses == 1 -> 5_000
                        misses > 1 -> 20_000
                        else -> 15_000
                    },
                )
            }
        }
    }

    private suspend fun ask() {
        val host = console.host
        try {
            val next = inBackground { statusOf(WebManClient(host), it) }
            misses = 0
            link = next
            pictures?.retry()
            if (next is Link.Online && games == null) readGames(host)
        } catch (error: UserException) {
            misses++
            // A console that mounts a game can miss one question. After a restart it needs its time.
            if (link != Link.Away && (link !is Link.Online || misses > 1)) link = Link.Problem(error.message.orEmpty())
        } finally {
            // When a new question has taken the place of this one, the user still waits.
            if (coroutineContext.isActive) isRefreshing = false
        }
    }

    private fun statusOf(client: WebManClient, operation: Operation): Link {
        client.readStatus(operation)?.let { return Link.Online(it) }
        // The page has no temperatures. A second look tells whether webMAN MOD refuses the connection.
        val reply = client.send(STATUS, operation)
        return if (reply.isAccepted) Link.Online(null) else Link.Problem(reply.text)
    }

    private suspend fun readGames(host: String = console.host) {
        isReadingGames = true
        try {
            val client = WebManClient(host)
            val found = inBackground { operation -> client.readGames(operation).map { (path, game) -> ConsoleGame(path, game) }.sortedWith(compareBy(Texts.collator()) { it.title }) }
            if (console.host != host) return
            games = found
            pictures = GamePictures(client)
            if (found.none { it.console == filter }) filter = null
        } catch (_: UserException) {
            // The next question tells whether the console is still there.
        } finally {
            isReadingGames = false
        }
    }

    // Commands

    /** Sends a command, or opens its form when it needs an address or a path. */
    fun choose(command: WebManCommand) {
        if (command.inputs.isEmpty()) return send(command, emptyList())
        form = Form(command, command.inputs.mapIndexed { i, input -> AppHost.settings.value(keyOf(command, i)) ?: input.preset })
    }

    fun submit(form: Form) {
        if (!form.check()) return
        val values = form.values.map { it.trim() }
        values.forEachIndexed { i, value -> AppHost.settings.setValue(keyOf(form.command, i), value) }
        this.form = null
        send(form.command, values)
    }

    private fun keyOf(command: WebManCommand, input: Int) = "webman.${command.id}.$input"

    private fun send(command: WebManCommand, values: List<String>) = launch {
        val address = console.require() ?: return@launch
        if (command.question != null && !AppHost.dialogs.confirm(command.label, command.confirmation.orEmpty(), command.label)) return@launch
        talk(command.jobName) { operation -> accepted(command.label, WebManClient(address.host).send(command, values, operation)) } ?: return@launch
        if (command.endsConnection) {
            link = Link.Away
            watch(AWAY)
        }
        if (command.id == SCAN) readGames()
    }

    fun mount(game: ConsoleGame, plays: Boolean) = launch {
        val address = console.require() ?: return@launch
        selected = null
        val path = WebManPath.escape(game.path)
        val title = if (plays) t("Start {0}", game.title) else t("Mount {0}", game.title)
        talk(if (plays) t("Starting {0}", game.title) else t("Mounting {0}", game.title)) { operation ->
            val client = WebManClient(address.host)
            // The PS3 cannot mount a backup of a network server and start it with the same command.
            val answer = accepted(title, client.send(if (plays && !game.isOnServer) WebManCommands.mountAndPlay(path) else WebManCommands.mount(path), operation, takesLong = true))
            if (plays && game.isOnServer) accepted(title, client.send(WebManCommands.PLAY, operation)) else answer
        }
    }

    /** Sends commands as a job. The answer of the console is the result, null when there was none. */
    private suspend fun talk(title: String, work: (Operation) -> String): ToolResult? {
        val answer = perform(title, JobKind.Console) { operation ->
            operation.begin(t("Waiting for the PS3"))
            ToolResult(work(operation))
        }
        // The usual text is about unfinished files.
        if (job?.state == JobState.Cancelled) result = ToolResult(t("Canceled."), ResultState.Unknown)
        return answer
    }

    /** The answer for the user. A refused command is an error. */
    private fun accepted(title: String, reply: WebManReply): String {
        val text = WebManCommands.resultText(title, reply)
        return if (reply.isAccepted) text else throw UserException(text)
    }

    /** Opens a page of the web interface in the browser. */
    fun open(page: WebManPage) {
        val address = console.require() ?: return
        FileActions.browse(WebManClient(address.host).addressOf(page.path))
    }

    @Composable
    override fun Page() = RemotePage(this)

    private companion object {
        const val VIEW = "webman.view"
        const val SCAN = "refresh"

        /** Page with the temperatures. */
        const val STATUS = "/cpursx_ps3"

        /** The console needs some seconds until it is off. */
        const val AWAY = 12_000L
    }
}
