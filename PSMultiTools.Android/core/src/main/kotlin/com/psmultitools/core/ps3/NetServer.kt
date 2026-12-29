package com.psmultitools.core.ps3

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.quietly
import com.psmultitools.core.net.Connections
import com.psmultitools.core.net.HostNames
import com.psmultitools.core.net.LocalNetwork
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.anyOf
import com.psmultitools.core.text.t
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import java.io.Closeable
import java.io.IOException
import java.net.BindException
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong

/**
 * What the server shares and with whom.
 * @property port TCP port. webMAN MOD uses 38008 if nothing else is set.
 * @property allowedHost Address of the only console that may connect, or null for all devices of the own network.
 * @property allowsWriting Lets the console create, change and delete files in the shared folders.
 */
class NetServerOptions(val share: NetServerShare, val port: Int = NetIsoClient.DEFAULT_PORT, val allowedHost: String? = null, val allowsWriting: Boolean = false)

/**
 * Gives webMAN MOD on a PS3 access to folders of this device, with the protocol of ps3netsrv: disc images of all consoles, also split and encrypted ones,
 * and game folders that the console sees as a disc image.
 */
class NetServer private constructor(val options: NetServerOptions, private val allowed: InetAddress?, private val listener: ServerSocket, private val log: (String) -> Unit) : Closeable {
    private val files = NetServerFiles(options.share)
    private val connections = ArrayList<NetServerConnection>()
    private val connected = MutableStateFlow<List<String>>(emptyList())
    private val isClosed = AtomicBoolean()
    private val ended = CountDownLatch(1)
    private val sent = AtomicLong()

    /** The port that is really used. */
    val port: Int = listener.localPort

    /** Addresses of the consoles that are connected. */
    val clients: StateFlow<List<String>> get() = connected

    /** Bytes that all consoles have read since the start. */
    val bytesSent: Long get() = sent.get()

    /** Ends all connections. A file that a console is reading stops at once. */
    override fun close() {
        if (!isClosed.compareAndSet(false, true)) return
        files.close()
        quietly { listener.close() }
        synchronized(connections) { connections.toList() }.forEach { it.close() }
        ended.countDown()
    }

    /** Waits until the server is closed and all its files are. */
    fun waitForEnd() {
        ended.await()
        val until = System.nanoTime() + TimeUnit.SECONDS.toNanos(3)
        synchronized(connections) { connections.toList() }.forEach { it.waitForEnd(until) }
    }

    private fun accept() {
        while (!isClosed.get()) {
            val socket = try {
                listener.accept()
            } catch (_: IOException) {
                if (isClosed.get()) return
                // The system has no free file at the moment. Clients that end give some back.
                Thread.sleep(200)
                continue
            }
            try {
                serve(socket)
            } catch (_: IOException) {
                quietly { socket.close() }
            }
        }
    }

    private fun serve(socket: Socket) {
        val address = socket.inetAddress.hostAddress.orEmpty()
        if (!mayConnect(socket)) {
            socket.close()
            log(t("{0} tried to connect, but has no permission.", address))
            return
        }
        socket.tcpNoDelay = true
        socket.keepAlive = true
        val connection = NetServerConnection(socket, address, files, options.allowsWriting, log, sent) { remove(it) }
        var isNew = false
        val replaced = synchronized(connections) {
            // A console that was turned off without a farewell leaves connections behind, so the oldest ones make room.
            val own = connections.filter { it.address == address }
            isNew = own.isEmpty()
            val oldest = if (own.size >= MOST_PER_ADDRESS) own.minBy { it.lastUse } else if (connections.size >= MOST_CONNECTIONS) connections.minBy { it.lastUse } else null
            connections += connection
            show()
            oldest
        }
        replaced?.close()
        if (isNew) log(t("{0} has connected.", address))
        connection.start()
        if (isClosed.get()) connection.close()
    }

    private fun remove(connection: NetServerConnection) {
        val isLast = synchronized(connections) {
            connections -= connection
            show()
            connections.none { it.address == connection.address }
        }
        if (isLast && !isClosed.get()) log(t("{0} has disconnected.", connection.address))
    }

    private fun show() {
        connected.value = connections.map { it.address }.distinct()
    }

    /** Only devices of the own network may connect. Phones can also have an address that the whole mobile network can reach. */
    private fun mayConnect(socket: Socket): Boolean {
        val other = socket.inetAddress
        if (allowed != null) return other == allowed
        if (other.isLoopbackAddress) return true
        val network = Connections.localNetworks().firstOrNull { it.address == socket.localAddress } ?: return false
        return other.isSiteLocalAddress || other.isLinkLocalAddress || network.contains(other)
    }

    companion object {
        private const val MOST_CONNECTIONS = 16
        private const val MOST_PER_ADDRESS = 4

        /** Stops when the options make no sense. */
        fun check(options: NetServerOptions) {
            if (options.share.folder == null && options.share.lists.values.all { it.isEmpty() }) throw UserException(t("The folder lists are empty. Add folders to them first."))
            if (options.port != 0 && options.port !in 1024..65535) throw UserException(t("Enter a port from 1024 to 65535."))
        }

        /**
         * Starts the server. It runs until it is closed.
         * @param log Gets a line for each console and each file that it opens, from worker threads.
         */
        fun start(options: NetServerOptions, log: (String) -> Unit = {}): NetServer {
            check(options)
            val allowed = options.allowedHost?.let { Connections.resolve(it) }
            val listener = try {
                ServerSocket().apply {
                    reuseAddress = true
                    bind(InetSocketAddress(options.port), 50)
                }
            } catch (error: BindException) {
                throw UserException(t("Port {0} is in use by another program. Choose another port.", options.port), error)
            } catch (error: IOException) {
                throw UserException(Texts.sentences(t("The server could not start on port {0}.", options.port), error.message), error)
            }
            val server = NetServer(options, allowed, listener, log)
            Thread({ server.accept() }, "Net server").apply { isDaemon = true }.start()
            return server
        }

        /** Runs the server as a job, until the operation is cancelled. [onStart] gets the server when consoles can connect. */
        fun run(options: NetServerOptions, operation: Operation, onStart: (NetServer) -> Unit = {}) {
            operation.begin(t("Sharing {0}", options.share.location))
            val server = start(options, operation::log)
            operation.guard(server) {
                onStart(it)
                it.waitForEnd()
            }
            operation.throwIfCancelled()
        }

        /** The addresses of this device that a console can reach: those in its own network, otherwise all of them. [console] is "" when its address is not known. */
        fun addressesFor(console: String): List<String> = choose(Connections.localNetworks(), console)

        internal fun choose(networks: List<LocalNetwork>, console: String): List<String> {
            val address = if (HostNames.isIPv4(console.trim())) Connections.resolve(console) else null
            val near = networks.filter { address != null && it.contains(address) }.ifEmpty { networks }
            return near.mapNotNull { it.address.hostAddress }.distinct()
        }

        /**
         * The path of a shared file for webMAN MOD, for example "/net0/PS3ISO/Game.iso", escaped for web addresses. Null when the console is not set up for this server.
         * @param path Path on the server, see [NetServerShare.pathOf].
         */
        fun findOnConsole(client: WebManClient, port: Int, path: String, operation: Operation): String? {
            val own = Connections.localNetworks().mapNotNull { it.address.hostAddress } + "127.0.0.1" + "localhost"
            return client.listServers(operation).firstOrNull { it.port == port && it.host in own }?.let { "/${it.name}${WebManPath.escape(path)}" }
        }
    }
}

/** What the page of the server shows. [address] is what has to be entered in the setup of webMAN MOD, "" while the server is stopped. */
class NetServerState private constructor(val title: String, val text: String, val address: String) {
    companion object {
        /**
         * @param server The running server, null when it is stopped.
         * @param problem Why the server has ended, null when the user has stopped it.
         * @param console Address of the PS3, "" when it is not known.
         */
        fun of(server: NetServer?, problem: String? = null, console: String = ""): NetServerState {
            if (server == null) return NetServerState(t("Nothing is shared"), problem ?: t("Start sharing to play backups from this device."), "")
            val clients = server.clients.value
            val connected = if (clients.isEmpty()) t("No console is connected at the moment.") else t("Connected: {0}", Texts.listOf(clients))
            val share = server.options.share
            val place = if (share.folder == null) t("The folders of the lists on port {0}.", server.port) else t("{0} on port {1}.", share.location, server.port)
            return NetServerState(t("The PS3 can use the shared folders"), Texts.sentences(place, connected), Texts.anyOf(NetServer.addressesFor(console).map { "$it:${server.port}" }))
        }
    }
}
