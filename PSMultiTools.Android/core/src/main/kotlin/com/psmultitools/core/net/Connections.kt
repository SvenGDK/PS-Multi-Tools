package com.psmultitools.core.net

import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.quietly
import com.psmultitools.core.text.t
import java.net.DatagramSocket
import java.net.Inet4Address
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.NetworkInterface
import java.net.Socket
import java.net.SocketException
import java.net.UnknownHostException

/** An IPv4 network that the device is part of. */
data class LocalNetwork(val name: String, val address: Inet4Address, val prefix: Int) {
    private val mask: Int get() = if (prefix == 0) 0 else -1 shl (32 - prefix)

    fun contains(other: InetAddress): Boolean = other is Inet4Address && other.toInt() and mask == address.toInt() and mask

    val broadcast: Inet4Address get() = addressOf(address.toInt() or mask.inv())

    /** All addresses of other devices, the ones close to the own address first. Large networks are limited to the 1024 addresses around the own one. */
    fun hosts(): List<Inet4Address> {
        val own = address.toInt()
        val hosts = 32 - minOf(prefix, 30)
        val narrow = -1 shl minOf(hosts, 10)
        val first = own and narrow
        val last = own or narrow.inv()
        return (first + 1 until last).filter { it != own }.sortedBy { Math.abs(it - own) }.map { addressOf(it) }
    }
}

internal fun Inet4Address.toInt(): Int = address.fold(0) { value, byte -> (value shl 8) or (byte.toInt() and 0xFF) }

internal fun addressOf(value: Int): Inet4Address = InetAddress.getByAddress(ByteArray(4) { (value ushr (24 - it * 8)).toByte() }) as Inet4Address

/** Creates the connections to consoles in the home network. */
object Connections {
    /**
     * The app sets this. Android sends connections over the mobile network when the WLAN has no internet, which is common for networks with consoles.
     * The function binds a socket to the network that the address belongs to.
     */
    @Volatile
    var binder: Binder? = null

    interface Binder {
        fun bind(socket: Socket, address: InetAddress)

        fun bind(socket: DatagramSocket, address: InetAddress)

        /** Called before the first connection. Fails when the user has not allowed the app to talk to devices in the local network. */
        fun requirePermission()

        /** Names of the interfaces that lead to a mobile network. */
        fun mobileInterfaces(): Set<String>
    }

    const val CONNECT_TIME = 6000

    /** Checks an address that the user has typed. */
    fun resolve(host: String): InetAddress {
        val name = host.trim()
        if (name.isEmpty()) throw UserException(t("Enter the IP address of the console first."))
        if (!HostNames.isValid(name)) throw UserException(t("{0} is not a valid IP address.", name))
        try {
            return InetAddress.getByName(name)
        } catch (error: UnknownHostException) {
            throw UserException(t("No device in the network has the name {0}.", name), error)
        }
    }

    /** Opens a connection. Errors are the ones of the system, the caller knows which service is missing. */
    fun open(host: String, port: Int, timeout: Int = CONNECT_TIME, prepare: (Socket) -> Unit = {}): Socket {
        if (!HostNames.isValidPort(port)) throw UserException(t("Enter a port from 1 to 65535."))
        val address = resolve(host)
        binder?.requirePermission()
        val socket = Socket()
        try {
            prepare(socket)
            socket.tcpNoDelay = true
            binder?.bind(socket, address)
            socket.connect(InetSocketAddress(address, port), timeout)
            return socket
        } catch (error: Exception) {
            socket.close()
            throw error
        }
    }

    /** True when a service accepts connections. Never throws for an address that does not answer. */
    fun isOpen(address: InetAddress, port: Int, timeout: Int): Boolean {
        val socket = Socket()
        return try {
            binder?.bind(socket, address)
            socket.connect(InetSocketAddress(address, port), timeout)
            true
        } catch (_: Exception) {
            false
        } finally {
            quietly { socket.close() }
        }
    }

    /** All IPv4 networks of the device: Wi-Fi, cable, hotspot. Mobile networks are left out, because no console is there. */
    fun localNetworks(): List<LocalNetwork> = try {
        val mobile = binder?.mobileInterfaces().orEmpty()
        NetworkInterface.getNetworkInterfaces()?.toList().orEmpty()
            .filter { it.isUp && !it.isLoopback && !it.isPointToPoint && it.name !in mobile && !it.name.startsWith("rmnet") && !it.name.startsWith("dummy") }
            .flatMap { item -> item.interfaceAddresses.mapNotNull { a -> (a.address as? Inet4Address)?.let { LocalNetwork(item.name, it, a.networkPrefixLength.toInt()) } } }
            .filter { it.address.isSiteLocalAddress || it.address.isLinkLocalAddress || !it.name.startsWith("tun") }
    } catch (_: SocketException) {
        emptyList()
    }

    /** The own address on the way to a console. Null when no network leads there. */
    fun addressTowards(host: String): String? {
        val target = runCatching { resolve(host) }.getOrNull() ?: return null
        localNetworks().firstOrNull { it.contains(target) }?.let { return it.address.hostAddress }
        // Nothing is sent, the system only looks up its routes.
        return runCatching {
            DatagramSocket().use { socket ->
                binder?.bind(socket, target)
                socket.connect(target, 9)
                socket.localAddress.takeIf { it is Inet4Address && !it.isAnyLocalAddress }?.hostAddress
            }
        }.getOrNull()
    }
}

/** Checks addresses typed by the user. */
object HostNames {
    private val name = Regex("(?=.{1,253}$)[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?(\\.[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?)*\\.?")

    /** True for a full IPv4 address, an IPv6 address or a host name. */
    fun isValid(host: String): Boolean {
        // "192.168.0" or "192.168.0.999" are typing errors, not host names.
        if (host.isNotEmpty() && host.all { it in '0'..'9' || it == '.' }) return isIPv4(host)
        if (':' in host) return host.all { it in "0123456789abcdefABCDEF:.%" || it.isLetterOrDigit() }
        return name.matches(host)
    }

    fun isIPv4(host: String): Boolean = host.split('.').let { parts -> parts.size == 4 && parts.all { part -> part.length in 1..3 && part.all { it in '0'..'9' } && part.toInt() < 256 } }

    fun isValidPort(port: Int): Boolean = port in 1..65535
}

/** Paths on a console. They always use "/" and start at the root. */
object RemotePath {
    /** Full path without double and trailing slashes: "data//homebrew/" becomes "/data/homebrew". Spaces stay, because a name can end with one. Text from an input field has to be trimmed first. */
    fun clean(path: String): String = "/" + path.split('/').filter { it.isNotEmpty() && it != "." }.joinToString("/")

    fun combine(folder: String, name: String): String = clean("$folder/$name")

    /** The folder a file or folder is in. The root is its own parent. */
    fun folderOf(path: String): String = clean(path).let { it.substring(0, it.lastIndexOf('/')).ifEmpty { "/" } }

    /** Last part of a path, "" for the root. */
    fun nameOf(path: String): String = clean(path).substringAfterLast('/')

    /** Path below a folder: "/data" and "/data/a/b" give "a/b". */
    fun relative(folder: String, path: String): String {
        val prefix = clean(folder).let { if (it == "/") it else "$it/" }
        val full = clean(path)
        require(full.startsWith(prefix)) { "$path is not below $folder" }
        return full.substring(prefix.length)
    }
}
