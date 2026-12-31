package com.psmultitools.core.install

import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.quietly
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import java.io.IOException
import java.util.concurrent.CancellationException

/**
 * A package that can be sent.
 * @property title Name for the lists, also the one of the console.
 * @property key Tells files with the same name apart, for example the path.
 * @property order Place within one game: the game itself is 0, its update 1, everything else comes later.
 * @property kindText What the package is, for example "Update 1.05".
 * @property isForPs5 A PS4 cannot install such a package.
 * @property address Set when the console loads the package from the internet by itself.
 * @property open Opens the file. Null for packages that the console loads by itself.
 */
class SendPackage(
    val title: String,
    val fileName: String,
    val key: String,
    val size: Long,
    val contentId: String = "",
    val contentType: String = "GD",
    val digest: String = "",
    val icon: ByteArray? = null,
    val order: Int = 0,
    val kindText: String = "",
    val isForPs5: Boolean = false,
    val address: String? = null,
    val open: (() -> RandomSource)? = null,
) {
    init {
        require((address == null) != (open == null)) { "A package has either an address or a file." }
    }

    /** ID of the game that the package belongs to, such as CUSA00001. */
    internal val group: String get() = if (contentId.length == 36) contentId.substring(7, 16) else key
}

enum class SendState {
    Waiting,
    Asking,
    Loading,
    Paused,
    Done,
    Failed,
    Cancelled,
    ;

    val isActive: Boolean get() = this == Asking || this == Loading || this == Paused
}

/** @property message Reason of a failure or a hint for the user. */
data class SendProgress(
    val state: SendState = SendState.Waiting,
    val loaded: Long = 0,
    val total: Long = 0,
    val speed: Double = 0.0,
    val secondsLeft: Long? = null,
    val message: String = "",
) {
    val fraction: Double? get() = if (total <= 0) null else (loaded.toDouble() / total).coerceIn(0.0, 1.0)

    /** Amount, speed and time for the user. */
    fun describe(): String = Texts.listOf(
        listOf(
            if (total > 0) t("{0} of {1}", ByteSize.format(loaded), ByteSize.format(total)) else ByteSize.format(loaded),
            if (speed > SLOWEST) ByteSize.formatSpeed(speed) else null,
            secondsLeft?.let { t("{0} left", ByteSize.formatTime(it)) },
        ),
    )

    internal companion object {
        /** A download that stands still has no useful speed. */
        const val SLOWEST = 10_000
    }
}

/** A package in the queue. */
class SendItem internal constructor(val content: SendPackage) {
    private val state = MutableStateFlow(SendProgress(total = content.size))

    val progress: StateFlow<SendProgress> = state.asStateFlow()

    @Volatile
    internal var task: InstallTask? = null

    @Volatile
    internal var isCancelled = false

    /** Ends the transfer of this package only. */
    @Volatile
    internal var transfer: Operation? = null

    /** True when the installer on the console can pause the download. */
    val canPause: Boolean get() = task != null

    internal fun change(block: (SendProgress) -> SendProgress) = state.update(block)
}

/** Sends packages to a console, one after the other. The console loads them from the web server of this class. */
class PackageQueue(private val log: (String) -> Unit = {}) {
    private val list = MutableStateFlow<List<SendItem>>(emptyList())

    val items: StateFlow<List<SendItem>> = list.asStateFlow()

    /** Adds packages at the end. The packages of one game stay together, the game comes before its update and its add-ons. */
    fun add(packages: List<SendPackage>): List<SendItem> {
        val known = list.value.filter { it.progress.value.state in setOf(SendState.Waiting, SendState.Asking, SendState.Loading, SendState.Paused) }.mapTo(HashSet()) { it.content.key }
        val added = packages.filter { known.add(it.key) }.groupBy { it.group }.values.flatMap { group -> group.sortedBy { it.order } }.map { SendItem(it) }
        list.update { it + added }
        return added
    }

    /** Takes a package out of the list. One that is being sent is cancelled first and stays in the list. This closes connections, so it belongs on a worker thread. */
    fun remove(item: SendItem) {
        item.isCancelled = true
        item.transfer?.cancel()
        if (!item.progress.value.state.isActive) list.update { it - item }
    }

    /** Removes everything that is finished, failed or cancelled. */
    fun clearFinished() = list.update { all -> all.filter { it.progress.value.state.isActive || it.progress.value.state == SendState.Waiting } }

    /** Moves a waiting package one place up or down. */
    fun move(item: SendItem, down: Boolean) = list.update { all ->
        val from = all.indexOf(item)
        val to = if (down) from + 1 else from - 1
        if (from < 0 || to !in all.indices || all[to].progress.value.state != SendState.Waiting) all else all.toMutableList().apply { add(to, removeAt(from)) }
    }

    /** Lets a failed or cancelled package wait again. It keeps its place, because an update needs its game first. */
    fun retry(item: SendItem) {
        item.isCancelled = false
        item.change { SendProgress(total = item.content.size) }
    }

    fun pause(item: SendItem, operation: Operation) {
        item.task?.pause(operation) ?: return
        item.change { if (it.state == SendState.Loading) it.copy(state = SendState.Paused, speed = 0.0, secondsLeft = null) else it }
    }

    fun resume(item: SendItem, operation: Operation) {
        item.task?.resume(operation) ?: return
        item.change { if (it.state == SendState.Paused) it.copy(state = SendState.Loading) else it }
    }

    /**
     * Sends all waiting packages, also the ones that are added or tried again in the meantime, and returns when the console has loaded everything.
     * A package that fails does not stop the others, except when the installer cannot be reached at all. Cancelling the operation while the console loads a
     * package fails with a [CancellationException]. Afterwards it only stops the web server.
     * @param ownAddress Address of this device in the network of the console.
     * @return the packages whose turn came.
     */
    fun run(host: String, installer: FoundInstaller, ownAddress: String, port: Int, operation: Operation): Set<SendItem> {
        val handled = LinkedHashSet<SendItem>()
        startServer(port).use { server ->
            log(t("The web server is running on port {0}.", server.port))
            PackageInstaller.create(host, installer, ownAddress).use { service ->
                do {
                    while (true) {
                        val item = firstWaiting ?: break
                        handled += item
                        try {
                            operation.branch { transfer ->
                                item.transfer = transfer
                                if (item.isCancelled) transfer.cancel()
                                send(item, server, service, installer, ownAddress, transfer)
                            }
                        } catch (error: CancellationException) {
                            cancel(item)
                            if (operation.isCancelled) throw error
                        } catch (error: Exception) {
                            log("${item.content.title}: ${describe(error)}")
                            item.change { it.copy(state = SendState.Failed, message = describe(error), speed = 0.0, secondsLeft = null) }
                            if (error is UserException && error.cause is IOException) throw error
                        } finally {
                            item.task = null
                            item.transfer = null
                        }
                    }
                } while (linger(server, operation))
            }
        }
        return handled
    }

    private val firstWaiting: SendItem? get() = list.value.firstOrNull { it.progress.value.state == SendState.Waiting }

    /**
     * The console can read parts of the last package again, so the server stays a moment. The connection to the installer stays open, too.
     * @return true as soon as the user has added another package or tries one again.
     */
    private fun linger(server: PkgServer, operation: Operation): Boolean {
        if (server.packages.any { it.lastRequest > 0 }) {
            try {
                operation.begin(t("The console has loaded everything. The web server stops in a moment."))
                val end = System.currentTimeMillis() + LINGER_MOST
                while (firstWaiting == null && System.currentTimeMillis() < end && System.currentTimeMillis() - server.packages.maxOf { it.lastRequest } < LINGER_TIME) operation.sleep(200)
            } catch (_: CancellationException) {
                // The console has everything, so cancelling only ends the wait. The transfer itself is complete.
            }
        }
        return !operation.isCancelled && firstWaiting != null
    }

    private fun startServer(port: Int): PkgServer = try {
        PkgServer.start(port, log)
    } catch (_: UserException) {
        // The console gets the number with the address, so every free port is fine.
        PkgServer.start(0, log)
    }

    private fun send(item: SendItem, server: PkgServer, service: PackageInstaller, installer: FoundInstaller, ownAddress: String, operation: Operation) {
        val content = item.content
        item.change { it.copy(state = SendState.Asking, message = "") }
        operation.begin(content.title)
        val open = content.open
        val shared = if (open != null) server.share(content.fileName, open(), content.key, content.icon) else null
        val address = if (shared != null) server.addressOf(shared, ownAddress) else content.address!!
        log(if (shared != null) t("{0} is offered at {1}", content.fileName, address) else address)
        val request = InstallRequest(
            address,
            content.title,
            content.contentId,
            content.contentType,
            content.size,
            content.digest,
            content.icon,
            iconUrl = shared?.let { server.iconOf(it, ownAddress) },
            manifestUrl = if (installer.kind == InstallerKind.GoldHen) server.manifestOf(content, address, ownAddress) else null,
            hasStarted = { shared != null && shared.lastRequest > 0 },
        )
        try {
            val task = service.install(request, operation)
            item.task = task
            log(t("The console has accepted {0}.", content.title))
            if (shared == null && task == null) {
                item.change { it.copy(state = SendState.Done, message = t("The console loads the package itself. Its download list shows the progress.")) }
                return
            }
            item.change { it.copy(state = SendState.Loading) }
            watch(item, shared, task, operation)
            item.change { it.copy(state = SendState.Done, loaded = it.total, speed = 0.0, secondsLeft = null, message = "") }
        } catch (error: CancellationException) {
            // A cancelled package is not offered any more.
            shared?.let(server::remove)
            throw error
        }
    }

    /** Follows the progress until the console has the whole package. */
    private fun watch(item: SendItem, shared: SharedPackage?, task: InstallTask?, operation: Operation) {
        val start = now()
        var nextCheck = start + 1000
        var state: TaskState? = null
        var speed = 0.0
        var lastLoaded = 0L
        var lastTime = start
        while (true) {
            operation.throwIfCancelled()
            if (task != null && now() >= nextCheck) {
                // The installer may be closed after the start. The own server still counts what the console has loaded.
                state = try {
                    task.read(operation)
                } catch (_: UserException) {
                    state
                }
                nextCheck = now() + 2000
            }
            val isPaused = item.progress.value.state == SendState.Paused
            if (state != null && state.error != 0 && !isPaused) throw InstallErrors.failure(state.error)
            val total = if (item.content.size > 0) item.content.size else state?.total ?: 0
            val loaded = maxOf(shared?.loaded ?: 0, state?.done ?: 0).let { if (total > 0) minOf(it, total) else it }
            if (state?.isFinished == true || (total > 0 && loaded >= total)) return
            val time = now() - lastTime
            if (time >= 1000) {
                val current = (loaded - lastLoaded).coerceAtLeast(0) * 1000.0 / time
                speed = if (speed <= 0) current else speed * 0.8 + current * 0.2
                lastLoaded = loaded
                lastTime = now()
            }
            val quiet = System.currentTimeMillis() - maxOf(shared?.lastRequest ?: 0, System.currentTimeMillis() - (now() - start))
            val hint = when {
                isPaused || shared == null -> ""
                loaded == 0L && quiet > 20_000 -> t("The console has not asked for the package yet. Look at its messages and its download list.")
                quiet > 60_000 -> t("The console has not loaded anything for {0}. Look at its download list.", ByteSize.formatTime(quiet / 1000))
                else -> ""
            }
            item.change {
                it.copy(loaded = loaded, total = total, speed = if (it.state == SendState.Paused) 0.0 else speed, secondsLeft = if (speed > SendProgress.SLOWEST && it.state != SendState.Paused) ((total - loaded) / speed).toLong() else null, message = hint)
            }
            operation.report(loaded, maxOf(1, total), describe(item), amount = "")
            operation.sleep(400)
        }
    }

    /** The progress for the notification, with the title when there are several packages. */
    private fun describe(item: SendItem): String = Texts.listOf(listOf(if (list.value.size > 1) item.content.title else null, item.progress.value.describe()))

    private fun cancel(item: SendItem) {
        val task = item.task
        if (task != null) quietly { task.remove(Operation()) }
        val message = if (task == null && item.progress.value.loaded > 0) t("Delete the unfinished download on the console, too.") else ""
        item.change { it.copy(state = SendState.Cancelled, speed = 0.0, secondsLeft = null, message = message) }
    }

    private fun now() = System.nanoTime() / 1_000_000

    private companion object {
        const val LINGER_TIME = 15_000L
        const val LINGER_MOST = 120_000L
    }
}
