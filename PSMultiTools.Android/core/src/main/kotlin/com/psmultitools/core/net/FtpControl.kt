package com.psmultitools.core.net

import com.psmultitools.core.io.UserException
import com.psmultitools.core.text.t
import java.io.BufferedInputStream
import java.io.Closeable
import java.io.EOFException
import java.io.IOException
import java.net.InetSocketAddress
import java.net.Socket

/** Answer of an FTP server: a number and its text. */
internal class FtpReply(val code: Int, val text: String) {
    val isSuccess: Boolean get() = code in 200..399
}

/** The server refused a command. */
internal class FtpRefusal(val reply: FtpReply) : IOException("${reply.code} ${reply.text}") {
    /** 421, 425 and 426 are lost connections and no refusals. */
    val isFinal: Boolean get() = reply.code in 400..599 && reply.code !in setOf(421, 425, 426)

    val saysMissing: Boolean get() = listOf("no such", "not found", "exist").any { reply.text.contains(it, ignoreCase = true) }
}

/** The control connection of FTP: commands and answers as lines of text. */
internal class FtpControl(val socket: Socket) : Closeable {
    private val input = BufferedInputStream(socket.getInputStream(), 1 shl 14)
    private val output = socket.getOutputStream()

    var hasMlsd = false
        private set

    fun login(user: String, password: String) {
        var reply = readReply(COMMAND_TIME)
        // 120 announces that the server needs some more time.
        while (reply.code in 100..199) reply = readReply(SLOW_TIME)
        if (!reply.isSuccess) throw FtpRefusal(reply)
        reply = execute("USER $user")
        if (reply.code == 331 || reply.code == 332) reply = execute("PASS $password")
        if (!reply.isSuccess) throw UserException(t("The FTP server at {0}:{1} refused the user name or password.", socket.inetAddress.hostAddress, socket.port), FtpRefusal(reply))
        val features = execute("FEAT").takeIf { it.isSuccess }?.text.orEmpty().uppercase()
        hasMlsd = "MLSD" in features || "MLST" in features
        if ("UTF8" in features) execute("OPTS UTF8 ON")
        command("TYPE I")
    }

    /** Sends a command and returns the answer, also when it is a refusal. */
    fun execute(command: String, timeout: Int = COMMAND_TIME): FtpReply {
        checkText(command)
        output.write("$command\r\n".toByteArray(Charsets.UTF_8))
        output.flush()
        return readReply(timeout)
    }

    /** Sends a command and fails when the server refuses it. */
    fun command(command: String, timeout: Int = COMMAND_TIME): FtpReply = execute(command, timeout).also { if (!it.isSuccess) throw FtpRefusal(it) }

    /** Sends a command and tells whether the server has accepted it. */
    fun attempt(command: String): Boolean {
        val reply = execute(command)
        if (!reply.isSuccess && !FtpRefusal(reply).isFinal) throw FtpRefusal(reply)
        return reply.isSuccess
    }

    fun readReply(timeout: Int): FtpReply {
        socket.soTimeout = timeout
        val lines = mutableListOf<String>()
        var line = readLine()
        val code = line.take(3).toIntOrNull()?.takeIf { it in 100..699 } ?: throw IOException("Not an FTP answer: ${line.take(80)}")
        lines += line.drop(4)
        if (line.getOrNull(3) == '-') {
            while (true) {
                line = readLine()
                if (line.startsWith("$code ") || line == code.toString()) {
                    lines += line.drop(4)
                    break
                }
                lines += line.removePrefix("$code-")
            }
        }
        return FtpReply(code, lines.map { it.trim() }.filter { it.isNotEmpty() }.joinToString("\n"))
    }

    /** Opens a data connection. The address in the answer to PASV is ignored: it is wrong on consoles with LAN and WLAN. */
    fun openData(): Socket {
        val reply = command("PASV")
        val numbers = Regex("(\\d+),(\\d+),(\\d+),(\\d+),(\\d+),(\\d+)").find(reply.text)?.groupValues?.drop(1)?.map { it.toInt() } ?: throw IOException("PASV: ${reply.text}")
        val data = Socket()
        try {
            data.receiveBufferSize = 1 shl 20
            data.sendBufferSize = 1 shl 20
            Connections.binder?.bind(data, socket.inetAddress)
            data.connect(InetSocketAddress(socket.inetAddress, numbers[4] * 256 + numbers[5]), 8000)
            data.soTimeout = DATA_TIME
            return data
        } catch (error: IOException) {
            data.close()
            throw error
        }
    }

    private fun readLine(): String {
        val line = java.io.ByteArrayOutputStream()
        while (true) {
            val value = input.read()
            if (value < 0) throw EOFException()
            if (value == '\n'.code) break
            if (value != '\r'.code) line.write(value)
            if (line.size() > 1 shl 16) throw IOException("The answer is too long.")
        }
        return line.toString("UTF-8")
    }

    override fun close() = socket.close()

    companion object {
        /** Time limits for answers in milliseconds: simple commands, answers that need work on the console, data, and the answer after a broken transfer. */
        const val COMMAND_TIME = 20_000
        const val SLOW_TIME = 120_000
        const val DATA_TIME = 30_000
        const val BROKEN_TIME = 1500

        /** A line break in a file name would start a second command. */
        fun checkText(text: String) {
            if (text.any { it == '\r' || it == '\n' || it == '\u0000' }) throw UserException(t("Names with line breaks cannot be used on the console."))
        }
    }
}
