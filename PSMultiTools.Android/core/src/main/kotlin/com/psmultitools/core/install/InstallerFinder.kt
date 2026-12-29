package com.psmultitools.core.install

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.io.JsonText
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.text
import com.psmultitools.core.net.Connections
import com.psmultitools.core.net.ConsoleHttp
import com.psmultitools.core.net.mapParallel
import java.io.IOException

/** Finds out which installers run on a console. */
object InstallerFinder {
    /** Port of the ELF loader on the PS5, which can start the receiver. */
    const val LOADER_PORT = 9021

    private const val CONNECT_TIME = 2500
    private const val ANSWER_TIME = 4000

    /**
     * All installers that answer, the most convenient one first. GoldHEN is never in the list: its BinLoader ends after every connection,
     * so a test would break what it tests. It is the way to try when a PS4 has no other installer.
     */
    fun find(host: String, console: ConsoleId, operation: Operation): List<FoundInstaller> {
        val address = Connections.resolve(host)
        Connections.binder?.requirePermission()
        val checks: List<() -> FoundInstaller?> = when (console) {
            ConsoleId.PS4 -> listOf(InstallerKind.RemoteInstaller.port, RemoteInstaller.SECOND_PORT).map { port ->
                { webService(host, port, operation)?.takeIf { it.kind == InstallerKind.RemoteInstaller } }
            }
            ConsoleId.PS5 -> listOf(
                { webService(host, InstallerKind.EtaHen2.port, operation)?.takeIf { it.kind.console == ConsoleId.PS5 } },
                { if (Connections.isOpen(address, InstallerKind.EtaHen1.port, CONNECT_TIME)) FoundInstaller(InstallerKind.EtaHen1) else null },
                { if (Connections.isOpen(address, InstallerKind.EzRemote.port, CONNECT_TIME)) FoundInstaller(InstallerKind.EzRemote) else null },
            )
            else -> emptyList()
        }
        return checks.mapParallel(operation) { it() }.filterNotNull()
    }

    /** Three installers use the same port. Their answers to a harmless request tell them apart. */
    fun webService(host: String, port: Int, operation: Operation): FoundInstaller? {
        val answer = get(host, port, "/api", operation) ?: return null
        val values = JsonText.objectOf(answer)
        if (values != null && values.text("status") == "fail") {
            return FoundInstaller(if ("POST /api/install" in values.text("error")) InstallerKind.Receiver else InstallerKind.RemoteInstaller, port)
        }
        val page = if ("etaHEN" in answer) answer else get(host, port, "/", operation).orEmpty()
        return if (page.contains("etaHEN", ignoreCase = true) || page.contains("DPIv2", ignoreCase = true)) FoundInstaller(InstallerKind.EtaHen2, port) else null
    }

    private fun get(host: String, port: Int, path: String, operation: Operation): String? = try {
        ConsoleHttp.get(host, port, path, operation, CONNECT_TIME, ANSWER_TIME).text
    } catch (_: IOException) {
        null
    }
}
