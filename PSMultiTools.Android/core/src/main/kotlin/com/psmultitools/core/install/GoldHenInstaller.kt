package com.psmultitools.core.install

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.indexOf
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.putI64le
import com.psmultitools.core.io.putU16be
import com.psmultitools.core.io.quietly
import com.psmultitools.core.net.HostNames
import com.psmultitools.core.net.connect
import com.psmultitools.core.text.t
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.net.ServerSocket
import java.net.Socket
import java.net.SocketTimeoutException

/**
 * Installs packages through the BinLoader Server of GoldHEN. The small program ps4-installer.bin from the project DirectPackageInstaller (marcussacana, GPL-3.0,
 * https://github.com/marcussacana/DirectPackageInstaller, folder Payload) runs on the PS4, connects to this device, takes the details of one package and starts
 * its download. Then it connects again for the next package, until it gets the number 0.
 */
class GoldHenInstaller(
    private val host: String,
    private val ownAddress: String,
    private val ports: List<Int> = listOf(9090, 9021, 9020),
    private val confirmTime: Int = 60_000,
) : PackageInstaller {
    private var listener: ServerSocket? = null

    /** Connection of the program on the PS4 that waits for the next package. */
    private var waiting: Socket? = null

    override fun install(request: InstallRequest, operation: Operation): InstallTask? {
        val console = waiting ?: start(operation)
        waiting = null
        operation.begin(t("Asking the console to install the package"))
        try {
            waiting = operation.guard(console) {
                console.getOutputStream().run {
                    write(message(request))
                    flush()
                }
                // The program connects again when the PS4 has accepted the download. It only shows a message on the PS4 when that failed. This connection stays open until then.
                accept(operation, confirmTime) { request.hasStarted() }
            }
        } catch (error: IOException) {
            throw UserException(t("The PS4 ended the connection. Look at its messages."), error)
        }
        if (waiting == null && !request.hasStarted()) {
            stop()
            throw UserException(t("The PS4 did not start the download. Look at its messages."))
        }
        return null
    }

    override fun close() {
        quietly { (waiting ?: accept(Operation(), 1500) { false })?.use { it.getOutputStream().write(ByteArray(4)) } }
        stop()
    }

    private fun stop() {
        quietly { waiting?.close() }
        quietly { listener?.close() }
        waiting = null
        listener = null
    }

    /** Starts the program on the PS4 and returns its first connection. */
    private fun start(operation: Operation): Socket {
        stop()
        operation.begin(t("Starting the installer on the PS4"))
        val server = ServerSocket(0).also { listener = it }
        val program = program(ownAddress, server.localPort)
        sendProgram(program, operation)
        return accept(operation, 15_000) { false } ?: throw UserException(t("The PS4 did not connect to this device. Both devices need the same network. Look at the messages of the PS4."))
    }

    private fun sendProgram(program: ByteArray, operation: Operation) {
        var last: IOException? = null
        for (attempt in 1..2) {
            for (port in ports) {
                operation.throwIfCancelled()
                try {
                    operation.guard(operation.connect(host, port, 3000)) { socket ->
                        socket.getOutputStream().write(program)
                        socket.shutdownOutput()
                    }
                    operation.log(t("The PS4 has received the installer on port {0}.", port))
                    return
                } catch (error: IOException) {
                    last = error
                }
            }
            if (attempt == 1) operation.sleep(2000)
        }
        throw UserException(t("GoldHEN does not answer at {0}. Turn on \"BinLoader Server\" in its settings.", host.trim()), last)
    }

    /** Waits for a connection of the program. Null when the time is over. [isStarted] ends the waiting a few seconds after the download has begun. */
    private fun accept(operation: Operation, time: Int, isStarted: () -> Boolean): Socket? {
        val server = listener ?: return null
        var left = time
        server.soTimeout = 250
        while (left > 0) {
            operation.throwIfCancelled()
            try {
                val socket = server.accept()
                socket.tcpNoDelay = true
                return socket
            } catch (_: SocketTimeoutException) {
                left -= 250
                if (left > 5000 && isStarted()) left = 5000
            }
        }
        return null
    }

    companion object {
        private val MARK = ByteArray(6) { 0xB4.toByte() }

        /** The program with the address it connects to. */
        internal fun program(address: String, port: Int): ByteArray {
            val data = GoldHenInstaller::class.java.getResourceAsStream("ps4-installer.bin")!!.use { it.readBytes() }
            val place = data.indexOf(MARK)
            check(place >= 0) { "The program has no place for the address." }
            require(HostNames.isIPv4(address)) { address }
            address.split('.').forEachIndexed { i, part -> data[place + i] = part.toInt().toByte() }
            data.putU16be(place + 4, port)
            return data
        }

        /** 1 for a new package, then the texts with their length, the size and the icon. */
        internal fun message(request: InstallRequest): ByteArray {
            val output = ByteArrayOutputStream()
            fun number(value: Int) = output.write(ByteArray(4).also { it.putI32le(0, value) })
            fun data(value: ByteArray) {
                number(value.size)
                output.write(value)
            }
            number(1)
            // The buffers of the program have 2048, 601, 48 and 16 bytes.
            data(limited(request.manifestUrl ?: request.url, 2047))
            data(limited(request.name.ifEmpty { request.contentId }, 200))
            data(limited(request.contentId, 47))
            data(limited("PS4" + request.contentType.ifEmpty { "GD" }, 15))
            output.write(ByteArray(8).also { it.putI64le(0, request.size) })
            data(request.icon?.takeIf { it.size <= 4 shl 20 } ?: ByteArray(0))
            return output.toByteArray()
        }

        /** Cuts a text between two letters. */
        private fun limited(text: String, most: Int): ByteArray {
            val bytes = text.toByteArray()
            if (bytes.size <= most) return bytes
            var end = most
            while (end > 0 && bytes[end].toInt() and 0xC0 == 0x80) end--
            return bytes.copyOf(end)
        }
    }
}
