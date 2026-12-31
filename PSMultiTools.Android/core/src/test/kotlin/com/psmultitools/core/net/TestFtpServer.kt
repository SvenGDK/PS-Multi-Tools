package com.psmultitools.core.net

import com.psmultitools.core.io.quietly
import java.io.Closeable
import java.io.IOException
import java.io.InputStream
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ConcurrentMap
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.atomic.AtomicInteger
import kotlin.concurrent.thread

/**
 * A small FTP server for tests. Its files are in memory, so names that the PC does not allow work, too.
 * The switches stand for habits and faults of the servers on real consoles.
 */
class TestFtpServer(port: Int = 0) : Closeable {
    /** A file, a folder or a link. */
    class Node(val isFolder: Boolean, content: ByteArray = ByteArray(0), val link: String? = null) {
        private var buffer = content
        private var filled = content.size

        @Volatile var modified = 1_767_268_800_000L
        @Volatile var mode = if (isFolder) 755 else 644

        val size: Int @Synchronized get() = filled
        val data: ByteArray @Synchronized get() = buffer.copyOf(filled)

        @Synchronized fun append(bytes: ByteArray, count: Int) {
            if (filled + count > buffer.size) buffer = buffer.copyOf(maxOf(filled + count, buffer.size * 2, 1 shl 16))
            System.arraycopy(bytes, 0, buffer, filled, count)
            filled += count
        }

        @Synchronized fun write(target: java.io.OutputStream, from: Int, count: Int) = target.write(buffer, from, count)
    }

    private class Lost : IOException()

    private val listener = ServerSocket(port, 50, InetAddress.getByName("127.0.0.1"))
    private val sessions: MutableSet<Session> = ConcurrentHashMap.newKeySet()
    private val nodes: ConcurrentMap<String, Node> = ConcurrentHashMap<String, Node>().apply { put("/", Node(true)) }

    val port: Int get() = listener.localPort

    val address: FtpAddress get() = FtpAddress("127.0.0.1", port, user, password)

    /** All commands in the order they came in, without the password. */
    val commands = CopyOnWriteArrayList<String>()

    /** Number of control connections so far. */
    val connections = AtomicInteger()

    /** Number of control connections that are open now. */
    val openConnections: Int get() = sessions.size

    @Volatile var user = "anonymous"
    @Volatile var password = "anonymous"

    /** The answer to FEAT names MLSD, and the server knows it. */
    @Volatile var hasMlsd = true

    /** The answer to FEAT names MLSD, but the command is refused. */
    @Volatile var refusesMlsd = false

    /** The list of MLSD has permissions and owners. */
    @Volatile var hasRights = false

    @Volatile var hasRest = true

    @Volatile var hasAppend = true

    /** RNTO replaces an existing file. */
    @Volatile var replacesFiles = true

    /** Sends a second answer after a refused RNTO, as FTPS5 does. */
    @Volatile var answersTwice = false

    /** Links look like the folder or file behind them. */
    @Volatile var hidesLinks = false

    /** The next [drops] transfers of files lose the connection after this many bytes. */
    @Volatile var dropAfter = 0L
    val drops = AtomicInteger()

    /** A lost connection is reset, so data on its way is lost, too. */
    @Volatile var resets = false

    /** Only the data connection breaks, the answer is 426. */
    @Volatile var dropsOnlyData = false

    /** Free bytes for uploads. */
    @Volatile var space = Long.MAX_VALUE

    /** Wait time before every block of a transfer in milliseconds. */
    @Volatile var delay = 0L

    /** Accepts connections, but does not say anything. */
    @Volatile var isSilent = false

    /** Paths that cannot be read, written or deleted. */
    val refused: MutableSet<String> = ConcurrentHashMap.newKeySet()

    /** Sizes that lists show for some files instead of the real ones. */
    val listedSizes = ConcurrentHashMap<String, Long>()

    /** Answers to commands that the server does not know, such as "MTRW". */
    val answers: MutableMap<String, String> = ConcurrentHashMap()

    /** Runs after a file or folder was deleted and before the answer. */
    @Volatile var onDeleted: () -> Unit = {}

    /** Runs before every command, for example to change something in the middle of a job. */
    @Volatile var onCommand: (String) -> Unit = {}

    init {
        thread(isDaemon = true) {
            while (!listener.isClosed) {
                val client = runCatching { listener.accept() }.getOrNull() ?: break
                connections.incrementAndGet()
                thread(isDaemon = true) { Session(client).use { session -> quietly { session.run() } } }
            }
        }
    }

    fun folder(path: String): TestFtpServer {
        var current = ""
        for (part in path.split('/').filter { it.isNotEmpty() }) {
            current += "/$part"
            nodes.putIfAbsent(current, Node(true))
        }
        return this
    }

    fun put(path: String, data: ByteArray): TestFtpServer {
        folder(path.substringBeforeLast('/'))
        nodes[path] = Node(false, data)
        return this
    }

    fun put(path: String, text: String): TestFtpServer = put(path, text.toByteArray())

    /** Adds a link to a file or folder of the server. */
    fun link(path: String, target: String): TestFtpServer {
        folder(path.substringBeforeLast('/'))
        nodes[path] = Node(false, link = target)
        return this
    }

    fun node(path: String): Node? = nodes[path]

    fun data(path: String): ByteArray? = nodes[path]?.takeIf { !it.isFolder }?.data

    fun text(path: String): String? = data(path)?.toString(Charsets.UTF_8)

    fun exists(path: String): Boolean = path in nodes

    /** All paths in the order of their names, without the root. */
    val paths: List<String> get() = nodes.keys.filter { it != "/" }.sorted()

    /** Renames something without a command, as if the answer of the server was lost. */
    fun move(from: String, to: String) {
        nodes.remove(from)?.let { nodes[to] = it }
    }

    /** Ends all connections, as a console does that is switched off. */
    fun disconnectAll() = sessions.forEach { it.close() }

    override fun close() {
        listener.close()
        disconnectAll()
    }

    /** Follows links in all parts of a path. */
    private fun resolve(path: String, followsLast: Boolean = true): String {
        var current = ""
        val parts = path.split('/').filter { it.isNotEmpty() }
        parts.forEachIndexed { i, part ->
            current += "/$part"
            val target = nodes[current]?.link
            if (target != null && (followsLast || i < parts.size - 1)) current = target
        }
        return current.ifEmpty { "/" }
    }

    private fun children(folder: String): List<Pair<String, Node>> {
        val prefix = if (folder == "/") "/" else "$folder/"
        return nodes.entries.filter { it.key.startsWith(prefix) && it.key.length > prefix.length && '/' !in it.key.substring(prefix.length) }.map { it.key.substring(prefix.length) to it.value }.sortedBy { it.first }
    }

    private inner class Session(private val socket: Socket) : Closeable {
        private val input = socket.getInputStream().buffered()
        private var data: ServerSocket? = null
        private var folder = "/"
        private var name = ""
        private var isLoggedIn = false
        private var restart = 0L
        private var oldName: String? = null

        fun run() {
            sessions += this
            if (isSilent) {
                while (input.read() >= 0) continue
                return
            }
            reply("220-Test server\r\n220 Ready")
            while (true) {
                val line = readLine(input) ?: return
                val word = line.substringBefore(' ').uppercase()
                commands += if (word == "PASS") "PASS" else line
                onCommand(line)
                if (!handle(word, line.substringAfter(' ', ""))) return
            }
        }

        override fun close() {
            sessions -= this
            quietly { data?.close() }
            quietly { socket.close() }
        }

        private fun reply(text: String) {
            socket.getOutputStream().write("$text\r\n".toByteArray())
        }

        private fun pathOf(text: String): String = "/" + (if (text.startsWith('/')) text else "$folder/$text").split('/').filter { it.isNotEmpty() && it != "." }.joinToString("/")

        private fun handle(command: String, value: String): Boolean {
            when (command) {
                "USER" -> {
                    name = value
                    reply("331 Password please.")
                }
                "PASS" -> {
                    isLoggedIn = name == user && value == password
                    reply(if (isLoggedIn) "230 Welcome." else "530 Wrong password.")
                }
                "QUIT" -> {
                    reply("221 Bye.")
                    return false
                }
                else -> if (isLoggedIn) execute(command, value) else reply("530 Log in first.")
            }
            return true
        }

        private fun execute(command: String, value: String) {
            val offset = restart
            restart = 0
            val path = pathOf(value)
            when (command) {
                "FEAT" -> reply("211-Features:\r\n UTF8\r\n SIZE\r\n" + (if (hasMlsd || refusesMlsd) " MLSD\r\n" else "") + (if (hasRest) " REST STREAM\r\n" else "") + "211 End")
                "OPTS", "TYPE", "NOOP", "MODE", "STRU" -> reply("200 OK")
                "SYST" -> reply("215 UNIX Type: L8")
                "PWD" -> reply("257 \"$folder\"")
                "CWD" -> if (nodes[resolve(path)]?.isFolder == true) {
                    folder = path
                    reply("250 OK")
                } else {
                    reply("550 No such file or directory")
                }
                "PASV" -> {
                    data?.close()
                    data = ServerSocket(0, 1, InetAddress.getByName("127.0.0.1")).apply { soTimeout = 10_000 }
                    // The address is wrong on purpose, clients have to take the one of the control connection.
                    val number = data!!.localPort
                    reply("227 Entering Passive Mode (10,0,0,1,${number / 256},${number % 256}).")
                }
                "MLSD" -> if (hasMlsd && !refusesMlsd) sendList { entry -> mlsdLine(entry.first, entry.second) } else reply("502 Not implemented.")
                "LIST" -> sendList { entry -> listLine(entry.first, entry.second) }
                "SIZE" -> nodes[resolve(path)].let { reply(if (it == null || it.isFolder) "550 No such file" else "213 ${it.size}") }
                "REST" -> if (hasRest) {
                    restart = value.trim().toLong()
                    reply("350 Restarting at $restart.")
                } else {
                    reply("502 Command not implemented.")
                }
                "RETR" -> send(path, offset)
                "STOR" -> receive(path, append = false)
                "APPE" -> if (hasAppend) receive(path, append = true) else reply("502 Command not implemented.")
                "DELE" -> {
                    val node = nodes[resolve(path, followsLast = false)]
                    if (node == null) reply("550 No such file or directory") else if (node.isFolder || path in refused) reply("550 Operation not permitted") else {
                        nodes.remove(resolve(path, followsLast = false))
                        onDeleted()
                        reply("250 Deleted.")
                    }
                }
                "MKD" -> {
                    val target = resolve(path)
                    if (target in nodes) reply("550 File exists") else if (nodes[target.substringBeforeLast('/').ifEmpty { "/" }]?.isFolder != true) reply("550 No such file or directory") else {
                        nodes[target] = Node(true)
                        reply("257 \"$path\" created.")
                    }
                }
                "RMD" -> {
                    val target = resolve(path)
                    if (nodes[target]?.isFolder != true) reply("550 No such file or directory") else if (children(target).isNotEmpty()) reply("550 Directory not empty") else {
                        nodes.remove(target)
                        onDeleted()
                        reply("250 Removed.")
                    }
                }
                "RNFR" -> if (resolve(path, followsLast = false) in nodes) {
                    oldName = resolve(path, followsLast = false)
                    reply("350 Ready for RNTO.")
                } else {
                    reply("550 No such file or directory")
                }
                "RNTO" -> rename(resolve(path, followsLast = false))
                "SITE" -> chmod(value)
                else -> reply(answers[command] ?: "502 Command not implemented.")
            }
        }

        private fun chmod(value: String) {
            val parts = value.split(' ', limit = 3)
            val node = parts.getOrNull(2)?.let { nodes[resolve(pathOf(it))] }
            if (!parts[0].equals("CHMOD", ignoreCase = true)) return reply("504 Unknown command.")
            if (node == null) return reply("550 No such file or directory")
            node.mode = parts[1].toInt()
            reply("200 Permissions changed.")
        }

        private fun rename(target: String) {
            val from = oldName ?: return reply("503 RNFR first.")
            oldName = null
            if (target in nodes && target != from && (!replacesFiles || nodes[target]!!.isFolder)) {
                reply("550 File exists")
                if (answersTwice) reply("226 Rename done.")
                return
            }
            val moved = nodes.entries.filter { it.key == from || it.key.startsWith("$from/") }.map { it.key to it.value }
            moved.forEach { nodes.remove(it.first) }
            moved.forEach { nodes[target + it.first.substring(from.length)] = it.second }
            reply("250 Renamed.")
        }

        private fun shown(node: Node): Node = if (hidesLinks && node.link != null) nodes[resolve(node.link)] ?: node else node

        private fun sizeOf(name: String, node: Node): Long = listedSizes[pathOf(name)] ?: if (node.isFolder) 0 else node.size.toLong()

        private fun mlsdLine(name: String, entry: Node): String {
            val node = shown(entry)
            val time = format("yyyyMMddHHmmss").format(Date(node.modified))
            val type = if (node.link != null) "OS.unix=symlink" else if (node.isFolder) "dir" else "file"
            val rights = if (hasRights) "UNIX.mode=0${node.mode};UNIX.owner=root;" else ""
            return "type=$type;size=${sizeOf(name, node)};modify=$time;$rights $name"
        }

        private fun listLine(name: String, entry: Node): String {
            val node = shown(entry)
            val rights = node.mode.toString().map { "rwx".mapIndexed { i, c -> if ((it.digitToInt() shr (2 - i)) and 1 == 1) c else '-' }.joinToString("") }.joinToString("")
            val type = if (node.link != null) 'l' else if (node.isFolder) 'd' else '-'
            return "$type$rights   1 root     wheel    ${sizeOf(name, node).toString().padStart(12)} ${format("MMM dd HH:mm").format(Date(node.modified))} $name" + if (node.link != null) " -> ${node.link}" else ""
        }

        private fun format(pattern: String) = SimpleDateFormat(pattern, Locale.US).apply { timeZone = TimeZone.getTimeZone("UTC") }

        private fun sendList(line: (Pair<String, Node>) -> String) = transfer { connection ->
            val self = listOf("." to Node(true), ".." to Node(true))
            connection.getOutputStream().write((self + children(resolve(folder))).joinToString("") { line(it) + "\r\n" }.toByteArray())
            "226 Transfer complete."
        }

        private fun send(path: String, offset: Long) {
            val node = nodes[resolve(path)]
            if (node == null || node.isFolder) return refuse("550 No such file or directory")
            if (path in refused) return refuse("550 Permission denied")
            transfer { connection ->
                val limit = Limit()
                var position = offset.toInt()
                while (position < node.size) {
                    if (delay > 0) Thread.sleep(delay)
                    val count = limit.allow(minOf(BLOCK, node.size - position))
                    node.write(connection.getOutputStream(), position, count)
                    position += count
                    limit.count(count, connection)
                }
                "226 Transfer complete."
            }
        }

        private fun receive(path: String, append: Boolean) {
            val target = resolve(path)
            if (nodes[target.substringBeforeLast('/').ifEmpty { "/" }]?.isFolder != true) return refuse("550 No such file or directory")
            if (path in refused || nodes[target]?.isFolder == true) return refuse("550 Permission denied")
            transfer { connection ->
                val node = if (append) nodes.getOrPut(target) { Node(false) } else Node(false).also { nodes[target] = it }
                val limit = Limit()
                val buffer = ByteArray(BLOCK)
                while (true) {
                    if (delay > 0) Thread.sleep(delay)
                    val read = connection.getInputStream().read(buffer, 0, limit.allow(BLOCK))
                    if (read < 0) break
                    if (nodes.values.sumOf { it.size.toLong() } + read > space) return@transfer "552 No space left on device"
                    node.append(buffer, read)
                    limit.count(read, connection)
                }
                "226 Transfer complete."
            }
        }

        private fun refuse(text: String) {
            data?.close()
            data = null
            reply(text)
        }

        /** Counts the bytes of a transfer that is meant to break. */
        private inner class Limit {
            private val limit = if (drops.get() > 0) dropAfter else -1L
            private var done = 0L

            fun allow(count: Int): Int = if (limit < 0) count else minOf(count.toLong(), limit - done).toInt()

            fun count(bytes: Int, connection: Socket) {
                done += bytes
                if (limit < 0 || done < limit) return
                drops.decrementAndGet()
                if (resets) connection.setSoLinger(true, 0)
                if (dropsOnlyData) throw Lost()
                if (resets) socket.setSoLinger(true, 0) else connection.shutdownOutput()
                connection.close()
                close()
                throw Lost()
            }
        }

        private fun transfer(block: (Socket) -> String) {
            val server = data ?: return reply("425 Use PASV first.")
            data = null
            reply("150 Opening data connection.")
            val end = server.use {
                it.accept().use { connection ->
                    try {
                        block(connection)
                    } catch (error: IOException) {
                        if (socket.isClosed) throw error
                        "426 Connection closed; transfer aborted."
                    }
                }
            }
            reply(end)
        }
    }

    companion object {
        private const val BLOCK = 1 shl 16

        /** False when a program of this PC uses one of the ports that ConsoleFtp.connectToAny tries. Tests must not talk to it. */
        fun usualPortsAreFree(): Boolean = listOf(2121, 1337).all { port -> runCatching { ServerSocket(port).close() }.isSuccess }

        private fun readLine(input: InputStream): String? {
            val line = java.io.ByteArrayOutputStream()
            while (true) {
                val value = input.read()
                if (value < 0) return null
                if (value == '\n'.code) return line.toString("UTF-8").trimEnd('\r')
                line.write(value)
            }
        }
    }
}
