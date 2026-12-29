package com.psmultitools.core.net

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.quietly
import java.io.IOException
import java.net.InetAddress
import java.net.InetSocketAddress
import java.nio.channels.SelectionKey
import java.nio.channels.Selector
import java.nio.channels.SocketChannel

/** Looks for open ports on many devices at the same time. */
internal object PortSweep {
    /** Older versions of Android allow 1024 open files for an app. */
    private const val MOST_CONNECTIONS = 500

    /**
     * Tries every port of every address. All ports of one address follow each other, so the system looks up each device only once.
     * @param onOpen Called on this thread for every service that accepts the connection.
     * @param onAddress Called when all ports of an address are done.
     */
    fun run(addresses: List<InetAddress>, ports: List<Int>, timeout: Int, operation: Operation, onOpen: (InetAddress, Int) -> Unit, onAddress: (InetAddress) -> Unit) {
        class Attempt(val address: InetAddress, val port: Int, val channel: SocketChannel, val end: Long)

        val left = HashMap<InetAddress, Int>()
        fun finish(address: InetAddress) {
            val count = left.getValue(address) - 1
            left[address] = count
            if (count == 0) onAddress(address)
        }

        val running = LinkedHashSet<Attempt>()
        val targets = addresses.asSequence().flatMap { address -> ports.asSequence().map { address to it } }.iterator()
        Selector.open().use { selector ->
            try {
                while (targets.hasNext() || running.isNotEmpty()) {
                    operation.throwIfCancelled()
                    while (targets.hasNext() && running.size < MOST_CONNECTIONS) {
                        val (address, port) = targets.next()
                        if (address !in left) left[address] = ports.size
                        val channel = SocketChannel.open()
                        val attempt = Attempt(address, port, channel, System.nanoTime() + timeout * 1_000_000L)
                        try {
                            channel.configureBlocking(false)
                            Connections.binder?.bind(channel.socket(), address)
                            if (channel.connect(InetSocketAddress(address, port))) {
                                onOpen(address, port)
                                channel.close()
                                finish(address)
                            } else {
                                channel.register(selector, SelectionKey.OP_CONNECT, attempt)
                                running += attempt
                            }
                        } catch (_: IOException) {
                            quietly { channel.close() }
                            finish(address)
                        }
                    }
                    selector.select(50)
                    val keys = selector.selectedKeys().iterator()
                    while (keys.hasNext()) {
                        val attempt = keys.next().attachment() as Attempt
                        keys.remove()
                        val isOpen = try {
                            attempt.channel.finishConnect()
                        } catch (_: IOException) {
                            false
                        }
                        quietly { attempt.channel.close() }
                        if (!running.remove(attempt)) continue
                        if (isOpen) onOpen(attempt.address, attempt.port)
                        finish(attempt.address)
                    }
                    // The attempts are in the order of their start, so the oldest ones come first.
                    val now = System.nanoTime()
                    while (running.isNotEmpty()) {
                        val oldest = running.first()
                        if (oldest.end > now) break
                        running.remove(oldest)
                        quietly { oldest.channel.close() }
                        finish(oldest.address)
                    }
                }
            } finally {
                running.forEach { quietly { it.channel.close() } }
            }
        }
    }
}
