package com.psmultitools.core.ps3

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.UserException
import com.psmultitools.core.net.ConsoleHttp
import com.psmultitools.core.net.ConsoleText
import com.psmultitools.core.net.HttpStream
import com.psmultitools.core.net.NotConnectedException
import com.psmultitools.core.text.t
import java.io.EOFException
import java.io.IOException
import java.net.SocketTimeoutException
import java.util.TreeMap

/** Answer of webMAN MOD to a command. */
data class WebManReply(val isAccepted: Boolean, val text: String)

/**
 * A file or folder in a list of webMAN MOD.
 * @property path Complete path for web addresses, escaped.
 * @property size Size in bytes. Large files of old versions are rounded.
 */
data class WebManEntry(val name: String, val path: String, val isFolder: Boolean, val size: Long)

/** A ps3netsrv server the console is connected with. [name] is the first part of its paths on the console, for example "net0". */
data class WebManServer(val name: String, val host: String, val port: Int)

/** What webMAN MOD found out about a backup during its last scan: the title on the XMB and the path or web address of the picture, "" when there is none. */
data class WebManGame(val title: String, val icon: String)

/** Temperatures in degrees Celsius. */
data class WebManStatus(val cpu: Int, val rsx: Int)

/** The web server of webMAN MOD on the PS3: commands, lists of folders on the console and on its network servers, and files. */
class WebManClient(host: String, val port: Int = DEFAULT_PORT) {
    val host: String = host.trim()

    /** Start page of the web interface. */
    val address: String get() = addressOf("/")

    /** Address of a page such as "/setup.ps3" for a browser. */
    fun addressOf(path: String): String = "http://${if (':' in host) "[$host]" else host}${if (port == DEFAULT_PORT) "" else ":$port"}$path"

    /** Sends a command. Fails when the console cannot be reached, a refused command is a normal answer. */
    fun send(command: WebManCommand, values: List<String>, operation: Operation): WebManReply = send(command.pathFor(values), operation, command.takesLong, command.endsConnection)

    /**
     * Sends a command. Cancelling stops the waiting, the console may finish the command anyway.
     * @param path The address behind the host name, escaped.
     * @param takesLong Waits up to ten minutes for the answer.
     * @param endsConnection A connection that ends without an answer is a success.
     */
    fun send(path: String, operation: Operation, takesLong: Boolean = false, endsConnection: Boolean = false): WebManReply = try {
        operation.guard(HttpStream.open(host, port, path, operation, answerTime = if (takesLong) LONG_TIME else USUAL_TIME)) { answer ->
            val page = ConsoleText.decode(answer.readAll(MAX_PAGE) ?: ByteArray(0))
            if (answer.isSuccess) {
                val mounted = WebManPages.mountAnswer(page)
                val text = WebManPages.textOf(page)
                if (mounted == null) {
                    // Some errors come as a normal page: "ERROR: Not in XMB!".
                    WebManReply("ERROR" !in text, text)
                } else {
                    if (mounted.isNotEmpty()) WebManReply(true, mounted) else WebManReply(false, t("webMAN MOD could not mount the backup."))
                }
            } else {
                WebManReply(false, reasonOf(answer.status, WebManPages.textOf(page)))
            }
        }
    } catch (error: IOException) {
        // A console that restarts does not finish its answer.
        if (endsConnection && error !is NotConnectedException && error !is SocketTimeoutException) WebManReply(true, "") else throw noConnection(error)
    }

    private fun reasonOf(status: Int, text: String): String = when (status) {
        403 -> t("webMAN MOD does not allow connections from this device. Allow remote access in its setup.")
        501 -> t("This version of webMAN MOD does not know the command.")
        503 -> t("webMAN MOD is busy. Try again when it has finished.")
        404 -> t("The path does not exist on the PS3.")
        else -> text.ifEmpty { t("The console answered with error {0}.", status) }
    }

    /** True when webMAN MOD answers. */
    fun isReachable(operation: Operation): Boolean = try {
        operation.guard(HttpStream.open(host, port, "/", operation, answerTime = 8000)) { it.isSuccess }
    } catch (_: IOException) {
        false
    }

    /** Temperatures, or null when the answer has none. */
    fun readStatus(operation: Operation): WebManStatus? = WebManPages.temperatures(send("/cpursx_ps3", operation).text)

    /** Files and folders of a folder. Null when it does not exist. [path] is escaped, for example "/net0/PS3ISO". */
    fun list(path: String, operation: Operation): List<WebManEntry>? {
        val folder = path.trimEnd('/')
        val page = get("$folder/", MAX_PAGE, operation) ?: return null
        return WebManPages.parseList(ConsoleText.decode(page), folder)
    }

    /** The network servers that are turned on in the setup of webMAN MOD. */
    fun listServers(operation: Operation): List<WebManServer> = get("/", MAX_PAGE, operation)?.let { WebManPages.parseServers(ConsoleText.decode(it)) }.orEmpty()

    /** Titles and pictures from the last scan, by readable path in upper or lower case. Empty when there was none. */
    fun readGames(operation: Operation): Map<String, WebManGame> = get(GAME_LIST, 32 shl 20, operation)?.let { WebManPages.parseGames(ConsoleText.decode(it)) }.orEmpty()

    /** A small file, or null when it does not exist or is too large. [path] is escaped. */
    fun get(path: String, maxSize: Int, operation: Operation): ByteArray? = try {
        operation.guard(HttpStream.open(host, port, path, operation, answerTime = USUAL_TIME)) { if (it.isSuccess) it.readAll(maxSize) else null }
    } catch (error: IOException) {
        throw noConnection(error)
    }

    /**
     * The start of a large file, null when it does not exist. The server only sends files from the beginning, so later parts need the data in front of them.
     * Everything up to the last position that was read stays in memory, at most [maxSize] bytes.
     */
    fun openStart(path: String, maxSize: Int, operation: Operation): RandomSource? = request(path, operation)?.let { StartSource(it, maxSize) }

    /** A whole file, to read it once from the start to the end. Null when it does not exist. It belongs into [Operation.guard]. */
    fun open(path: String, operation: Operation): RemoteContent? = request(path, operation)?.let { RemoteContent(it.length, it.content, it) }

    private fun request(path: String, operation: Operation): HttpStream? {
        val answer = try {
            HttpStream.open(host, port, path, operation, answerTime = USUAL_TIME)
        } catch (error: IOException) {
            throw noConnection(error)
        }
        if (answer.isSuccess && answer.length >= 0) return answer
        answer.close()
        return null
    }

    private fun noConnection(error: IOException) = UserException(t("No answer from {0}. Check the address and that webMAN MOD is running on the PS3.", host), error)

    /** Keeps the received start of a file, so it can be read at any position up to a limit. */
    private class StartSource(private val answer: HttpStream, private val maxSize: Int) : RandomSource {
        private var data = ByteArray(1 shl 18)
        private var received = 0

        override val size: Long get() = answer.length

        @Synchronized
        override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
            if (position >= size) return -1
            val part = minOf(count.toLong(), size - position).toInt()
            val wanted = position + part
            if (wanted > maxSize) throw EOFException()
            if (wanted > data.size) data = data.copyOf(minOf(maxSize.toLong(), maxOf(wanted, data.size * 2L)).toInt())
            while (received < wanted) {
                val read = try {
                    answer.content.read(data, received, wanted.toInt() - received)
                } catch (error: IOException) {
                    throw UserException(t("The connection to the PS3 was lost."), error)
                }
                if (read < 0) throw EOFException()
                received += read
            }
            System.arraycopy(data, position.toInt(), buffer, offset, part)
            return part
        }

        override fun close() = answer.close()
    }

    companion object {
        const val DEFAULT_PORT = 80

        /** List of the games, written by the last scan. */
        private const val GAME_LIST = "/dev_hdd0/xmlhost/game_plugin/mygames.xml"
        private const val USUAL_TIME = 30_000
        private const val LONG_TIME = 600_000
        private const val MAX_PAGE = 8 shl 20
    }
}

/** Paths of the console in web addresses. */
object WebManPath {
    /** Escapes everything except for "/". File names can contain #, ? and %, which would break the request. */
    fun escape(path: String): String = ConsoleHttp.encodePath(path)

    /** Escapes everything, also "/". */
    fun escapeValue(value: String): String = ConsoleHttp.encode(value)

    /** Escapes a name whose letters are not UTF-8, for example from a server on Windows. */
    fun escape(name: ByteArray): String {
        val text = StringBuilder(name.size * 2)
        for (byte in name) {
            val value = byte.toInt() and 0xFF
            val c = value.toChar()
            if (c in 'a'..'z' || c in 'A'..'Z' || c in '0'..'9' || c in "-._~/") text.append(c) else text.append('%').append(value.toString(16).uppercase().padStart(2, '0'))
        }
        return text.toString()
    }

    /** The readable path. webMAN MOD writes "+" for a space. */
    fun unescape(path: String): String = ConsoleText.decode(ConsoleText.unescape(path))
}

/** Reads the pages of webMAN MOD. */
internal object WebManPages {
    private val listRow = Regex("<tr><td[^>]*><a class=\"[^\"]*\"(?: href=\"([^\"]*)\")?[^>]*>(.*?)</a>\\s*<td>(.*?)<td>", RegexOption.DOT_MATCHES_ALL)
    private val serverLink = Regex("href=\"/(net\\d)\"[^>]*>\\s*net\\d\\s*\\(([^():]+):(\\d{1,5})\\)")
    private val gameTable = Regex("<T(?:able)? key=\"[^\"]*\"[^>]*>(.*?)</T(?:able)?>", RegexOption.DOT_MATCHES_ALL)
    private val gamePair = Regex("<P(?:air)? key=\"(\\w+)\"><(?:String)?>(.*?)</(?:String)?></P(?:air)?>", RegexOption.DOT_MATCHES_ALL)
    private val exactSize = Regex("title=\"([\\d.,' \\u00A0]+)\\s*\\D[^\"]*\">")
    private val roundedSize = Regex("([\\d.,']+)\\s*([KMGB])", RegexOption.IGNORE_CASE)
    private val temperatures = Regex("CPU:\\s*(\\d+).*?RSX:\\s*(\\d+)", RegexOption.DOT_MATCHES_ALL)
    private val scripts = Regex("<(script|noscript|style|title)[^>]*>.*?</\\1>", setOf(RegexOption.DOT_MATCHES_ALL, RegexOption.IGNORE_CASE))
    private val lineBreaks = Regex("<(?:br|hr|p|h1|h2|div|tr)\\b[^>]*>", RegexOption.IGNORE_CASE)
    private val tags = Regex("<[^>]*>")
    private val spaces = Regex("[\\s\\u0085\\p{Z}]+")

    fun temperatures(text: String): WebManStatus? = temperatures.find(text)?.let { match -> WebManStatus(match.groupValues[1].toIntOrNull() ?: return null, match.groupValues[2].toIntOrNull() ?: return null) }

    fun parseList(page: String, folder: String): List<WebManEntry> = listRow.findAll(page).mapNotNull { row ->
        val (link, cell, size) = row.destructured
        val label = ConsoleText.decodeHtml(tags.replace(cell, "")).trim()
        if (label == ".." || label == "." || link.isEmpty()) return@mapNotNull null
        val path = if (link[0] == '/') link else "$folder/$link"
        val name = WebManPath.unescape(path.substringAfterLast('/'))
        if (name.isEmpty()) return@mapNotNull null
        // The start page only lists drives, and shows their free space instead of a size.
        val isFolder = folder.isEmpty() || size.contains("&lt;dir", ignoreCase = true)
        WebManEntry(name, path, isFolder, if (isFolder) 0 else parseSize(size))
    }.toList()

    fun parseServers(page: String): List<WebManServer> =
        serverLink.findAll(page).map { WebManServer(it.groupValues[1], it.groupValues[2].trim(), it.groupValues[3].toInt()) }.distinctBy { it.name }.toList()

    /** The list has a format of its own: older versions write complete tags, newer ones only the first letters. */
    fun parseGames(list: String): Map<String, WebManGame> {
        val games = TreeMap<String, WebManGame>(String.CASE_INSENSITIVE_ORDER)
        for (table in gameTable.findAll(list)) {
            val values = gamePair.findAll(table.groupValues[1]).associate { it.groupValues[1] to ConsoleText.decodeHtml(it.groupValues[2]).trim() }
            val title = values["title"].orEmpty()
            val action = values["module_action"].orEmpty()
            val start = action.indexOf("/mount_ps3/", ignoreCase = true)
            if (start < 0 || title.isEmpty()) continue
            val path = WebManPath.unescape(action.substring(start + 10))
            if (path !in games) games[path] = WebManGame(title, values["icon"].orEmpty())
        }
        return games
    }

    /** The size is exact in the tooltip and rounded in the text: title="4,697,882,624 Byte">4480 MB. */
    private fun parseSize(cell: String): Long {
        exactSize.find(cell)?.let { return digitsOf(it.groupValues[1]) }
        val rounded = roundedSize.find(tags.replace(cell, "")) ?: return 0
        val shift = when (rounded.groupValues[2].uppercase()) {
            "K" -> 10
            "M" -> 20
            "G" -> 30
            else -> 0
        }
        return digitsOf(rounded.groupValues[1]) shl shift
    }

    private fun digitsOf(text: String): Long = text.filter { it in '0'..'9' }.toLongOrNull() ?: 0

    /**
     * What a page says about a mounted backup: the text behind the picture of the game. Returns "" when the mount has failed and null when the page is about something else.
     * A failure is only the word "Error!" in the language of the console. Every other text has a second part or something in bold.
     */
    fun mountAnswer(page: String): String? {
        val content = contentOf(page)
        val start = content.indexOf("id=\"mount\"")
        val picture = content.lastIndexOf("<img ")
        if (start < 0 || picture < start) return null
        val line = content.indexOf("<hr", picture)
        if (line <= 0) return null
        val answer = content.substring(line + 3)
        if ("<hr" !in answer && "<b>" !in answer) return ""
        // Behind the next line is only the link that unmounts the game.
        return textOf("<hr" + answer.substringBefore("<hr").replace("<br>", " ")).ifEmpty { null }
    }

    /** The part of a page with the answer. Newer versions put it into its own element behind the menu. */
    private fun contentOf(page: String): String {
        var content = page
        val start = content.indexOf("id=\"content\"")
        val open = if (start >= 0) content.indexOf('>', start) else -1
        if (open > 0) content = content.substring(open + 1)
        val end = content.indexOf("<div style=\"position:fixed")
        return if (end >= 0) content.substring(0, end) else content
    }

    /** The readable part of an answer, without the name of the program and buttons. */
    fun textOf(page: String): String {
        val text = ConsoleText.decodeHtml(tags.replace(lineBreaks.replace(scripts.replace(contentOf(page), ""), "\n"), ""))
        val result = text.split('\n').map { spaces.replace(it, " ").trim() }.filter { it.length > 1 && !it.startsWith("webMAN", ignoreCase = true) }.take(6).joinToString("\n")
        return if (result.length <= 400) result else result.substring(0, 400) + "..."
    }
}
