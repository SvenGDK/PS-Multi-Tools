package com.psmultitools.core.net

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.install.InstallerFinder
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.quietly
import com.psmultitools.core.text.t
import java.io.IOException
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.SocketTimeoutException
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/**
 * A console in the home network.
 * @property console Null when the services do not tell which console it is.
 * @property version Version of the system software such as "9.60", "" when it is not known.
 * @property services Names of the services that answer.
 */
data class FoundConsole(
    val address: String,
    val console: ConsoleId? = null,
    val name: String = "",
    val version: String = "",
    val isStandby: Boolean = false,
    val services: List<String> = emptyList(),
)

/**
 * Looks for consoles in three ways at the same time: it asks for them with the discovery message that the remote play apps use, it listens for the pkg-sender
 * receiver, which announces itself, and it tries the ports of the usual services on all devices of the network.
 */
class ConsoleFinder(private val networks: List<LocalNetwork> = Connections.localNetworks(), private val ports: Ports = Ports()) {
    /** Only tests change these numbers. */
    data class Ports(
        val discovery: Map<Int, String> = mapOf(987 to "00020020", 9302 to "00030010"),
        val beacon: Int = 12801,
        val webMan: Int = 80,
        val ftp: List<Int> = listOf(2121, 1337),
        val log: List<Int> = listOf(3232, 9081),
        val installer: List<Int> = listOf(12800, 12801),
        val timeout: Int = 1500,
    )

    private val found = ConcurrentHashMap<String, FoundConsole>()

    /**
     * Searches for a few seconds.
     * @param onChange Gets the consoles found so far, from worker threads.
     */
    fun find(operation: Operation, onChange: (List<FoundConsole>) -> Unit = {}): List<FoundConsole> {
        Connections.binder?.requirePermission()
        val usable = networks.filter { !it.address.isLinkLocalAddress && it.prefix in 8..30 }
        if (usable.isEmpty()) return emptyList()
        operation.begin(t("Looking for consoles"))
        val workers = Executors.newCachedThreadPool { Thread(it, "Console finder").apply { isDaemon = true } }
        val isDone = java.util.concurrent.atomic.AtomicBoolean()
        fun add(item: FoundConsole) {
            found.merge(item.address, item, ::join)
            onChange(list())
        }
        try {
            usable.forEach { network -> workers.execute { quietly { ask(network, isDone::get, ::add) } } }
            workers.execute { quietly { listen(isDone::get, ::add) } }

            val checks = Executors.newFixedThreadPool(8) { Thread(it, "Console finder").apply { isDaemon = true } }
            val hosts = usable.flatMap { it.hosts() }.distinct()
            val open = HashMap<InetAddress, MutableList<Int>>()
            var done = 0L
            val services = listOf(ports.webMan) + ports.ftp + ports.log + ports.installer
            try {
                PortSweep.run(hosts, services.distinct(), ports.timeout, operation, onOpen = { address, port -> open.getOrPut(address) { ArrayList() } += port }) { address ->
                    operation.report(++done, hosts.size.toLong())
                    open.remove(address)?.let { list -> checks.execute { quietly { identify(address, list, operation)?.let(::add) } } }
                }
                checks.shutdown()
                while (!checks.awaitTermination(100, TimeUnit.MILLISECONDS)) operation.throwIfCancelled()
            } finally {
                checks.shutdownNow()
            }
        } finally {
            isDone.set(true)
            workers.shutdownNow()
        }
        return list()
    }

    private fun list(): List<FoundConsole> = found.values.sortedWith(compareBy({ it.console == null }, { it.console }, { it.address.split('.').fold(0L) { sum, part -> sum * 256 + (part.toLongOrNull() ?: 0) } }))

    /** The answer to the discovery message knows most, so its values win. */
    private fun join(a: FoundConsole, b: FoundConsole) = FoundConsole(
        a.address,
        if (a.name.isNotEmpty()) a.console ?: b.console else if (b.name.isNotEmpty()) b.console ?: a.console else a.console ?: b.console,
        a.name.ifEmpty { b.name },
        a.version.ifEmpty { b.version },
        a.isStandby || b.isStandby,
        (a.services + b.services).distinct(),
    )

    /** Sends the discovery message three times and collects the answers. */
    private fun ask(network: LocalNetwork, isDone: () -> Boolean, add: (FoundConsole) -> Unit) {
        DatagramSocket(null).use { socket ->
            socket.broadcast = true
            Connections.binder?.bind(socket, network.broadcast)
            socket.bind(InetSocketAddress(network.address, 0))
            socket.soTimeout = 200
            val packet = DatagramPacket(ByteArray(2048), 2048)
            val start = System.nanoTime()
            var sent = 0
            while (true) {
                val time = (System.nanoTime() - start) / 1_000_000
                if (time > 4000 || (isDone() && time > 1500)) return
                if (sent < 3 && time >= sent * 700L) {
                    sent++
                    ports.discovery.forEach { (port, version) ->
                        val message = "SRCH * HTTP/1.1\ndevice-discovery-protocol-version:$version\n".toByteArray()
                        quietly { socket.send(DatagramPacket(message, message.size, network.broadcast, port)) }
                    }
                }
                try {
                    packet.length = packet.data.size
                    socket.receive(packet)
                    read(String(packet.data, 0, packet.length, Charsets.UTF_8), packet.address.hostAddress.orEmpty())?.let(add)
                } catch (_: SocketTimeoutException) {
                    continue
                }
            }
        }
    }

    /** The receiver of pkg-sender announces itself every three seconds. */
    private fun listen(isDone: () -> Boolean, add: (FoundConsole) -> Unit) {
        DatagramSocket(null).use { socket ->
            socket.reuseAddress = true
            socket.bind(InetSocketAddress(ports.beacon))
            socket.soTimeout = 200
            val packet = DatagramPacket(ByteArray(256), 256)
            while (!isDone()) {
                try {
                    packet.length = packet.data.size
                    socket.receive(packet)
                } catch (_: SocketTimeoutException) {
                    continue
                }
                val text = String(packet.data, 0, packet.length, Charsets.US_ASCII)
                if (text.startsWith("PKGSENDER ")) add(FoundConsole(packet.address.hostAddress.orEmpty(), ConsoleId.PS5, services = listOf("pkg-sender")))
            }
        }
    }

    /** Finds out what is behind open ports. Null when it is no console. */
    private fun identify(address: InetAddress, open: List<Int>, operation: Operation): FoundConsole? {
        val host = address.hostAddress.orEmpty()
        var console: ConsoleId? = null
        val services = ArrayList<String>()
        if (ports.webMan in open) {
            val page = try {
                ConsoleHttp.send(host, ports.webMan, "GET", "/", operation, connectTime = 2500, answerTime = 5000, maxSize = 1 shl 16).text
            } catch (_: IOException) {
                ""
            }
            if (page.contains("webMAN", ignoreCase = true) || page.contains("wMAN MOD", ignoreCase = true)) {
                console = ConsoleId.PS3
                services += "webMAN MOD"
            }
        }
        for (port in ports.installer.filter { it in open }) {
            val installer = InstallerFinder.webService(host, port, operation) ?: continue
            console = installer.kind.console
            services += installer.kind.label
        }
        val ftpPort = ports.ftp.firstOrNull { it in open }
        if (ftpPort != null) {
            try {
                ConsoleFtp.connect(FtpAddress(host, ftpPort), operation).use { ftp ->
                    services += t("FTP server")
                    if (console == null) console = systemOf(ftp, operation)
                }
            } catch (_: Exception) {
                operation.throwIfCancelled()
                // Another service uses the port.
            }
        }
        if (ports.log.any { it in open } && (console != null || services.isNotEmpty())) services += t("Kernel log")
        return if (services.isEmpty()) null else FoundConsole(host, console, services = services)
    }

    /** The system apps of the PS4 have IDs such as NPXS20103, the ones of the PS5 such as NPXS40002. */
    private fun systemOf(ftp: ConsoleFtp, operation: Operation): ConsoleId? {
        for (folder in listOf("/system_ex/app", "/system/vsh/app")) {
            val names = try {
                ftp.list(folder, operation).map { it.name }
            } catch (_: Exception) {
                continue
            }
            if (names.any { it.startsWith("NPXS4") }) return ConsoleId.PS5
            if (names.any { it.startsWith("NPXS2") }) return ConsoleId.PS4
        }
        return null
    }

    companion object {
        /** Reads the answer to the discovery message. Null for other messages. */
        internal fun read(text: String, address: String): FoundConsole? {
            val lines = text.split('\n').map { it.trim('\r', ' ', '\u0000') }
            val first = lines.first().split(' ')
            if (!first[0].startsWith("HTTP/")) return null
            val values = lines.drop(1).filter { ':' in it }.associate { it.substringBefore(':').trim().lowercase() to it.substringAfter(':').trim() }
            val console = when (values["host-type"]?.uppercase()) {
                "PS4" -> ConsoleId.PS4
                "PS5" -> ConsoleId.PS5
                else -> return null
            }
            // "09600004" is version 9.60.
            val version = values["system-version"].orEmpty().takeIf { it.length == 8 && it.all(Char::isDigit) }?.let { "${it.substring(0, 2).toInt()}.${it.substring(2, 4)}" }.orEmpty()
            return FoundConsole(address, console, values["host-name"].orEmpty(), version, isStandby = first.getOrNull(1) == "620")
        }
    }
}
