package com.psmultitools.core.net

import com.psmultitools.core.io.Operation
import java.io.Closeable
import java.net.Socket
import java.util.concurrent.atomic.AtomicReference

/** Opens a connection to a console. Cancelling ends the attempt at once instead of after the whole waiting time. */
fun Operation.connect(host: String, port: Int, timeout: Int = Connections.CONNECT_TIME, prepare: (Socket) -> Unit = {}): Socket {
    val attempt = AtomicReference<Socket?>()
    return watch(Closeable { attempt.get()?.close() }) {
        Connections.open(host, port, timeout) { socket ->
            attempt.set(socket)
            prepare(socket)
        }
    }
}
