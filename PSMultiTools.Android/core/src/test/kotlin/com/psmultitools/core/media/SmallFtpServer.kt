package com.psmultitools.core.media

import com.psmultitools.core.io.quietly
import com.psmultitools.core.net.FtpAddress
import java.io.Closeable
import java.io.IOException
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import kotlin.concurrent.thread

/** An FTP server that only reads: files by their complete path. Files in [refused] exist, but cannot be downloaded. */
internal class SmallFtpServer(private val files: Map<String, ByteArray>, private val refused: Set<String> = emptySet()) : Closeable {
    private val server = ServerSocket(0, 5, InetAddress.getLoopbackAddress())
    val address = FtpAddress("127.0.0.1", server.localPort)

    /** Paths of the downloaded files. */
    val sent: MutableList<String> = java.util.Collections.synchronizedList(ArrayList())

    init {
        thread(isDaemon = true) {
            while (!server.isClosed) {
                val client = try {
                    server.accept()
                } catch (_: IOException) {
                    break
                }
                thread(isDaemon = true) { quietly { client.use(::serve) } }
            }
        }
    }

    private fun serve(client: Socket) {
        val output = client.getOutputStream()
        fun say(text: String) = output.write("$text\r\n".toByteArray())
        var folder = "/"
        var data: ServerSocket? = null
        fun send(content: ByteArray) {
            say("150 Opening data connection")
            data!!.accept().use { it.getOutputStream().write(content) }
            say("226 Done")
        }
        say("220 Ready")
        for (line in client.getInputStream().bufferedReader().lineSequence()) {
            val argument = line.substringAfter(' ', "")
            when (line.substringBefore(' ')) {
                "FEAT" -> say("211-Features\r\n MLSD\r\n211 End")
                "CWD" -> if (files.keys.any { it.startsWith("$argument/") }) {
                    folder = argument
                    say("250 OK")
                } else {
                    say("550 No such folder")
                }
                "PASV" -> {
                    data?.close()
                    val next = ServerSocket(0, 1, InetAddress.getLoopbackAddress())
                    data = next
                    say("227 Entering passive mode (127,0,0,1,${next.localPort shr 8},${next.localPort and 255})")
                }
                "MLSD" -> send(files.filterKeys { it.substringBeforeLast('/') == folder }.map { (path, content) -> "type=file;size=${content.size}; ${path.substringAfterLast('/')}\r\n" }.joinToString("").toByteArray())
                "RETR" -> if (argument in refused || argument !in files) {
                    say("550 Not allowed")
                } else {
                    sent += argument
                    send(files.getValue(argument))
                }
                else -> say("200 OK")
            }
        }
        data?.close()
    }

    override fun close() = server.close()
}
