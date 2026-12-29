package com.psmultitools.core.ps5

import com.psmultitools.core.io.JsonText
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.text
import com.psmultitools.core.text.t
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.io.OutputStream
import java.time.LocalDateTime
import java.time.format.DateTimeFormatter
import java.util.Locale
import java.util.concurrent.CancellationException

/** What the page shows of the log. Only lines with one of the words in [showOnly] and without those in [hide] are visible. Several words are separated by commas. */
data class LogFilter(val showOnly: String = "", val hide: String = "", val hidesPriority: Boolean = true) {
    private val wanted = wordsOf(showOnly)
    private val unwanted = wordsOf(hide)

    /** The line as it is shown, or null when it is hidden. */
    fun shown(line: String): String? {
        val text = if (hidesPriority) KernelLogReader.withoutPriority(line) else line
        return text.takeIf { (wanted.isEmpty() || wanted.any { word -> text.contains(word, ignoreCase = true) }) && unwanted.none { word -> text.contains(word, ignoreCase = true) } }
    }

    /** Arabic, Persian, Chinese and Japanese keyboards have their own commas. */
    private fun wordsOf(text: String): List<String> = text.split(',', '\u060C', '\u3001', '\uFF0C').map { it.trim() }.filter { it.isNotEmpty() }
}

/**
 * The visible lines at one moment. Later changes of the log do not change it.
 * @property first Number of the first line since the last [KernelLog.clear] or change of the filter. It grows when the oldest lines are dropped, so first + index stays the same for a line.
 * @property total All lines, also the hidden ones.
 */
class LogView internal constructor(private val lines: Array<String?>, override val size: Int, val first: Long, val total: Int) : AbstractList<String>(), RandomAccess {
    override fun get(index: Int): String {
        if (index !in 0..<size) throw IndexOutOfBoundsException("$index of $size")
        return lines[index]!!
    }

    val countText: String
        get() = if (size == total) t(total, "{0} line", "{0} lines", total) else t(total, "{0} of {1} line", "{0} of {1} lines", size, total)

    // Two views are never compared line by line, that would take too long.
    override fun equals(other: Any?): Boolean = this === other

    override fun hashCode(): Int = System.identityHashCode(this)
}

/** State of the connection to the log. */
enum class LogConnection { None, Connecting, Connected }

/** The lines of the kernel log with their filter. All functions can be called from every thread. */
class KernelLog(private val maxLines: Int = 100_000) {
    private val all = ArrayList<String>()
    private var shown = arrayOfNulls<String>(1024)
    private var count = 0
    private var first = 0L
    private val currentView = MutableStateFlow(LogView(shown, 0, 0, 0))
    private val currentText = MutableStateFlow(t("Not connected"))
    private val currentConnection = MutableStateFlow(LogConnection.None)

    /** The visible lines. */
    val view: StateFlow<LogView> = currentView.asStateFlow()

    /** The state of the connection in words. */
    val stateText: StateFlow<String> = currentText.asStateFlow()

    val connection: StateFlow<LogConnection> = currentConnection.asStateFlow()

    var filter: LogFilter = LogFilter()
        @Synchronized set(value) {
            if (field == value) return
            field = value
            rebuild()
            publish()
        }

    /** Shows the log of a console until the operation is cancelled or the console closes the connection. */
    fun run(host: String, port: Int, operation: Operation) {
        currentConnection.value = LogConnection.Connecting
        currentText.value = t("Connecting to {0}:{1}", host, port)
        var end = t("Not connected")
        try {
            KernelLogReader.read(host, port, operation, {
                currentConnection.value = LogConnection.Connected
                currentText.value = t("Connected to {0}:{1}", host, port)
            }, ::add)
            end = t("The console closed the connection")
        } catch (error: CancellationException) {
            end = t("Disconnected")
            throw error
        } finally {
            currentText.value = end
            currentConnection.value = LogConnection.None
        }
    }

    @Synchronized
    fun add(lines: List<String>) {
        all += lines
        if (all.size > maxLines) {
            all.subList(0, all.size - maxLines / 2).clear()
            val before = first + count
            rebuild()
            // The numbers go on, so the page keeps its place.
            first = before + lines.count { filter.shown(it) != null } - count
        } else lines.forEach { append(it) }
        publish()
    }

    @Synchronized
    fun clear() {
        all.clear()
        rebuild()
        publish()
    }

    /** Writes the visible lines as text. */
    fun save(output: OutputStream) {
        val writer = output.bufferedWriter()
        for (line in view.value) writer.append(line).append('\n')
        writer.flush()
    }

    /** All visible lines as one text, for the clipboard. It ends when [maxLength] is reached, because Android refuses larger ones. */
    fun text(maxLength: Int = 400_000): String {
        val lines = view.value
        // The newest lines are the important ones.
        var start = lines.size
        var length = 0
        while (start > 0 && length + lines[start - 1].length + 1 <= maxLength) length += lines[--start].length + 1
        return buildString(length) { for (i in start until lines.size) append(lines[i]).append('\n') }
    }

    private fun rebuild() {
        shown = arrayOfNulls(1024)
        count = 0
        first = 0
        all.forEach { append(it) }
    }

    private fun append(line: String) {
        val text = filter.shown(line) ?: return
        // Views that are in use keep the old array, new lines only fill places that they do not know.
        if (count == shown.size) shown = shown.copyOf(count * 2)
        shown[count++] = text
    }

    private fun publish() {
        currentView.value = LogView(shown, count, first, all.size)
    }

    companion object {
        /** Words of the log that are worth a color. */
        val knownWords: List<String> = listOf(
            "[Amm]", "[AppMgr]", "[AppMgr Trace]", "[AutoMounterWrapper]", "[AvControl]", "[AppDb]", "[BAPM]", "[CRSUI]",
            "[DRIVEAUTH]", "[ERROR]", "[INF]", "[Info]", "[KERNEL]", "[libSceSaveData]", "[MediaEventListener]", "[NoticeScreenSkip]",
            "[NotificationDb]", "[NotifyGameDiscInserted]", "[NpPush]", "[PFAuthClient]", "[PFS]", "[PGraphics]", "[PlayGoCore]", "[PSM]",
            "[PSM/N video_csharp]", "[PPR PFS]", "[ProfileCacheManager]", "[PsvrUpdater]", "[PUBSUB]", "[ResArbitrator]", "[SceCdlgApp]", "[SceHidConfigService]",
            "[SceLncService]", "[SceLncUtil]", "[ScePatchChecker]", "[sceProcessStarter]", "[ScePs4AppCategory]", "[ScePsmUtil]", "[SceRnpsAppMgr]", "[SceShellCore]",
            "[SceShellUI]", "[SceSystemStateMgr]", "[SceWorkaroundCtl]", "[Syscore App]", "[Syscore Umd]", "[TTS Arbitrator]",
        )

        val fontSizes: List<Int> = listOf(6, 7, 8, 9, 10, 11, 12, 14, 16, 18, 20)

        /** Name of the file for a saved log. */
        fun fileName(time: LocalDateTime = LocalDateTime.now()): String = "PS5 log ${time.format(DateTimeFormatter.ofPattern("yyyy-MM-dd HH-mm", Locale.ROOT))}.txt"
    }
}

/** A word that is drawn in an own color. The color has the form 0xAARRGGBB. */
data class LogRule(val word: String, val color: Int)

/** Part of a line that has a color. */
data class LogColor(val start: Int, val end: Int, val color: Int)

/** The words with own colors. Every change makes a new list. */
data class LogRules(val rules: List<LogRule> = emptyList()) {
    /** The color that a new word gets when the user does not choose one. */
    val nextColor: Int get() = palette[rules.size % palette.size]

    /** Adds a word or changes its color. */
    fun plus(word: String, color: Int): LogRules {
        val name = word.trim()
        return when {
            name.isEmpty() -> this
            rules.any { it.word == name } -> LogRules(rules.map { if (it.word == name) LogRule(name, color) else it })
            else -> LogRules(rules + LogRule(name, color))
        }
    }

    fun minus(word: String): LogRules = LogRules(rules.filter { it.word != word })

    /** The colored parts of a line. When two of them overlap, the later one is drawn over the earlier one. */
    fun colorsIn(line: String): List<LogColor> {
        if (rules.isEmpty()) return emptyList()
        val parts = ArrayList<LogColor>()
        for (rule in rules) {
            var at = line.indexOf(rule.word)
            while (at >= 0) {
                parts += LogColor(at, at + rule.word.length, rule.color)
                at = line.indexOf(rule.word, at + rule.word.length)
            }
        }
        return parts
    }

    /** Text for the settings, in the form of the desktop program. */
    fun toJson(): String = JsonArray(rules.map { JsonObject(mapOf("Word" to JsonPrimitive(it.word), "Color" to JsonPrimitive("#%08x".format(Locale.ROOT, it.color)))) }).toString()

    companion object {
        val palette: List<Int> = listOf(0xF07672, 0xE3A740, 0x45BF87, 0x5FD3C0, 0x7AB0FF, 0xB69CFF, 0xF08BA6, 0xD4D04A).map { it or (0xFF shl 24) }

        /** Reads the text of the settings. Entries that cannot be read are left out. */
        fun parse(json: String?): LogRules {
            if (json.isNullOrBlank()) return LogRules()
            val list = try {
                JsonText.parse(json) as? JsonArray
            } catch (_: SerializationException) {
                null
            }
            return LogRules(list.orEmpty().mapNotNull { entry ->
                val rule = entry as? JsonObject ?: return@mapNotNull null
                val word = rule.text("Word")
                if (word.isEmpty()) null else colorOf(rule.text("Color"))?.let { LogRule(word, it) }
            })
        }

        private val color = Regex("#([0-9A-Fa-f]{6}|[0-9A-Fa-f]{8})")

        /** Reads "#F07672" and "#FFF07672". */
        fun colorOf(text: String): Int? {
            if (!color.matches(text)) return null
            val number = text.substring(1).toUInt(16)
            return if (text.length == 7) number.toInt() or (0xFF shl 24) else number.toInt()
        }
    }
}

/** Fails when there is nothing to save. */
fun LogView.requireLines() {
    if (isEmpty()) throw UserException(t("There are no lines to save."))
}
