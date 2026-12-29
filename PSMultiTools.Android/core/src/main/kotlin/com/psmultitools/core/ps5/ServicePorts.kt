package com.psmultitools.core.ps5

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.net.Connections
import com.psmultitools.core.net.HostNames
import com.psmultitools.core.net.mapParallel
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import java.io.IOException

/** A network service of a PS5 and its usual port. */
class ConsoleService internal constructor(val port: Int, private val nameText: String, private val providerText: String) {
    val name: String get() = t(nameText)

    /** The homebrew that offers the service. */
    val provider: String get() = t(providerText)
}

/** The services that homebrew on a PS5 offers. */
object ServicePorts {
    private const val CHECK_TIME = 2000

    val all: List<ConsoleService> = listOf(
        ConsoleService(9020, mark("ELF loader"), mark("The exploit itself")),
        ConsoleService(9021, mark("ELF loader"), "elfldr, etaHEN"),
        ConsoleService(1337, mark("FTP server"), "etaHEN, FTPS5"),
        ConsoleService(2121, mark("FTP server"), "ftpsrv"),
        ConsoleService(3232, mark("Kernel log"), "klogsrv"),
        ConsoleService(9081, mark("Kernel log"), "etaHEN"),
        ConsoleService(8000, mark("Discord RPC"), "etaHEN"),
        ConsoleService(9090, mark("PKG installer"), mark("etaHEN (Direct Package Installer V1)")),
        ConsoleService(12800, mark("PKG installer"), mark("etaHEN (Direct Package Installer V2)")),
        ConsoleService(8080, mark("Web server"), "websrv"),
        ConsoleService(8084, mark("Payload manager"), "Payload Manager (PLK)"),
        ConsoleService(2323, mark("Shell server"), "shsrv"),
        ConsoleService(50000, mark("Lapse loader"), "Y2JB"),
    )

    /** Checks one port. */
    fun check(host: String, port: Int): Boolean = try {
        Connections.isOpen(Connections.resolve(host), port, CHECK_TIME)
    } catch (_: IOException) {
        false
    }
}

/** Result of a port check. */
enum class PortState(private val label: String) {
    Unknown(mark("Not checked")),
    Checking(mark("Checking")),
    Open(mark("state of a port", "Open")),
    Closed(mark("state of a port", "Closed"));

    val text: String get() = t(label)
}

/** A service with the result of its check. */
data class PortResult(val service: ConsoleService, val state: PortState = PortState.Unknown)

/** Checks which services of a PS5 answer. The app can check all ports again and again while the page is visible. */
class PortCheck {
    private val current = MutableStateFlow(ServicePorts.all.map { PortResult(it) })

    /** The known services, then the ports that the user has added. */
    val results: StateFlow<List<PortResult>> = current.asStateFlow()

    /** Forgets the results, for example because the address has changed. */
    fun reset() = current.update { list -> list.map { it.copy(state = PortState.Unknown) } }

    /** Checks all ports at the same time and returns a summary for the page. */
    fun checkAll(host: String, operation: Operation): String = check(host, current.value.map { it.service.port }, operation)

    /** Checks one port. Unknown ones are added to the list. */
    fun checkOwn(host: String, port: Int, operation: Operation): String {
        if (!HostNames.isValidPort(port)) throw UserException(t("Enter a port from 1 to 65535."))
        current.update { list -> if (list.any { it.service.port == port }) list else list + PortResult(ConsoleService(port, mark("Other port"), "")) }
        return check(host, listOf(port), operation)
    }

    private fun check(host: String, ports: List<Int>, operation: Operation): String {
        val address = host.trim()
        ports.forEach { set(it, PortState.Checking) }
        try {
            ports.mapParallel(operation) { port ->
                val isOpen = ServicePorts.check(address, port)
                operation.throwIfCancelled()
                set(port, if (isOpen) PortState.Open else PortState.Closed)
            }
        } finally {
            current.update { list -> list.map { if (it.state == PortState.Checking && it.service.port in ports) it.copy(state = PortState.Unknown) else it } }
        }
        val count = current.value.count { it.state == PortState.Open }
        return if (count == 0) t("Nothing answers at {0}. Check the address and that a payload is running.", address)
        else t(count, "{0} service answers at {1}.", "{0} services answer at {1}.", count, address)
    }

    private fun set(port: Int, state: PortState) = current.update { list -> list.map { if (it.service.port == port) it.copy(state = state) else it } }
}
