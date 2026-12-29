package com.psmultitools.core.ps5

import com.psmultitools.core.io.UserException
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t

/** How a setting is edited. */
enum class EtaHenOptionKind { Switch, Number, Choice }

/** One entry of the etaHEN settings. */
class EtaHenOption internal constructor(
    private val groupText: String,
    /** Name in the file. */
    val key: String,
    private val labelText: String,
    val kind: EtaHenOptionKind,
    /** Value etaHEN uses when the key is missing. */
    val fallback: String,
    private val choiceTexts: List<String> = emptyList(),
    val minimum: Int = 0,
    val maximum: Int = 0,
    private val helpText: String = "",
) {
    /** Heading above this setting. */
    val group: String get() = t(groupText)

    val label: String get() = t(labelText)

    /** Names of the values 0, 1, 2 ... of a choice. */
    val choices: List<String> get() = choiceTexts.map { t(it) }

    /** Explanation, "" when none is needed. */
    val help: String get() = t(helpText)

    internal val choiceCount: Int get() = choiceTexts.size
}

/**
 * The file /data/etaHEN/config.ini. Only changed lines are written: unknown keys and sections, order, comments and line ends stay as they are.
 * The lines hold one character for each byte, so a comment in another character set stays the same, too.
 */
class EtaHenConfig private constructor(private val lines: MutableList<String>, private val newLine: String) {
    /** The value of a key, or null when the file does not contain it. */
    operator fun get(key: String): String? = indexOf(key).let { if (it < 0) null else String(clean(lines[it].substring(lines[it].indexOf('=') + 1)).toByteArray(Charsets.ISO_8859_1), Charsets.UTF_8) }

    /** Changes one line or adds the key to the section. */
    operator fun set(key: String, value: String) {
        if (value.any { it == '\r' || it == '\n' }) throw UserException(t("The value of {0} contains a line break.", key))
        val text = String(value.toByteArray(), Charsets.ISO_8859_1)
        val index = indexOf(key)
        if (index >= 0) {
            val line = lines[index]
            var start = line.indexOf('=') + 1
            while (start < line.length && line[start] == ' ') start++
            lines[index] = line.substring(0, start) + text
            return
        }
        var section = lines.indexOfFirst { isSection(it) }
        if (section < 0) {
            lines += "[$SECTION]"
            section = lines.size - 1
        }
        val end = (section + 1 until lines.size).firstOrNull { clean(lines[it]).startsWith('[') } ?: lines.size
        val insert = (section + 1 until end).lastOrNull { clean(lines[it]).isNotEmpty() }?.plus(1) ?: (section + 1)
        val separator = if (lines.subList(section + 1, insert).any { " = " in it }) " = " else "="
        lines.add(insert, key + separator + text)
    }

    /** UTF-8 without byte order mark. Every line gets a line end, because etaHEN skips a last line without one. */
    fun toBytes(): ByteArray = lines.joinToString("") { it + newLine }.toByteArray(Charsets.ISO_8859_1)

    /** When a key appears twice, etaHEN uses the first line. */
    private fun indexOf(key: String): Int {
        var isInside = false
        lines.forEachIndexed { i, line ->
            if (line.startsWith('[')) isInside = isSection(line)
            else if (isInside) {
                val equals = line.indexOf('=')
                if (equals > 0 && line.substring(0, equals).trimEnd { it <= ' ' } == key) return i
            }
        }
        return -1
    }

    companion object {
        const val REMOTE_PATH = "/data/etaHEN/config.ini"
        private const val SECTION = "Settings"
        private val shares = listOf(mark("Hold the Create button"), mark("Press the Create button once"))

        /** All options with the names and value ranges of etaHEN 2.5. Groups of similar height are next to each other. */
        val options: List<EtaHenOption> = listOf(
            choice(mark("Startup"), "StartOption", mark("Open after startup"), mark("Nothing"), mark("Home screen"), mark("Settings"), mark("etaHEN toolbox"), mark("Itemzflow")),
            switch(mark("Startup"), "toolbox_auto_start", mark("Start the toolbox automatically"), "1"),
            switch(mark("Startup"), "launch_itemzflow", mark("Start Itemzflow automatically")),
            switch(mark("Startup"), "auto_eject_disc", mark("Eject the disc after startup")),

            choice(mark("Controller shortcuts"), "Cheats_shortcut_opt", mark("Cheats menu"), mark("Off"), mark("Hold R3 + L3"), mark("Hold L2 + Triangle"), mark("Hold Options"), shares[0], shares[1]),
            choice(mark("Controller shortcuts"), "Toolbox_shortcut_opt", mark("etaHEN toolbox"), mark("Off"), mark("Hold L2 + R3"), shares[0], shares[1]),
            choice(mark("Controller shortcuts"), "Games_shortcut_opt", mark("Games menu"), mark("Off"), mark("Hold R1 + L1"), mark("Hold L2 + Circle"), shares[0], shares[1]),
            choice(mark("Controller shortcuts"), "Kstuff_shortcut_opt", mark("Pause or resume kstuff"), mark("Off"), mark("Hold R2 + L2"), mark("Hold L2 + Square"), shares[0], shares[1]),

            switch(mark("Services"), "FTP", mark("FTP server (port 1337)"), "1"),
            switch(mark("Services"), "ALLOW_FTP_DEV_ACCESS", mark("FTP access to /dev")),
            switch(mark("Services"), "Klog", mark("Kernel log (port 9081)")),
            switch(mark("Services"), "DPI", mark("PKG installer version 1 (port 9090)")),
            switch(mark("Services"), "DPI_v2", mark("PKG installer version 2 (port 12800)")),
            switch(mark("Services"), "discord_rpc", mark("Discord RPC server (port 8000)")),

            choice(mark("Overlay"), "Overlay_pos", mark("Position"), mark("Top left"), mark("Top right"), mark("Bottom left"), mark("Bottom right")),
            switch(mark("Overlay"), "overlay_ram", mark("Memory"), "1"),
            switch(mark("Overlay"), "overlay_cpu", mark("Processor"), "1"),
            switch(mark("Overlay"), "overlay_gpu", mark("Graphics"), "1"),
            switch(mark("Overlay"), "overlay_fps", mark("Frames per second")),
            switch(mark("Overlay"), "overlay_ip", mark("IP address")),
            switch(mark("Overlay"), "overlay_kstuff", mark("Warning while kstuff is paused")),
            switch(mark("Overlay"), "Display_tids", mark("Title IDs on the home screen")),

            switch(mark("For developers"), "PS5Debug", mark("Load PS5Debug automatically")),
            switch(mark("For developers"), "testkit", mark("Testkit mode")),
            switch(mark("For developers"), "Allow_data_in_sandbox", mark("Allow /data in the sandbox of apps"), "1"),
            switch(mark("For developers"), "APP_JB_Debug_Msg", mark("Show a message when an app is jailbroken")),

            number(mark("Rest mode"), "Rest_Mode_Delay_Seconds", mark("Seconds to wait after rest mode"), "0", 0, 3600, mark("Before the toolbox is loaded again.")),
            switch(mark("Rest mode"), "Util_rest_kill", mark("Stop the etaHEN services in rest mode")),
            switch(mark("Rest mode"), "Game_rest_kill", mark("Close the game in rest mode")),
            switch(mark("Rest mode"), "disable_toolbox_auto_start_for_rest_mode", mark("Do not start the toolbox after rest mode")),

            switch("kstuff", "pause_kstuff_on_open", mark("Pause kstuff when a game starts")),
            number("kstuff", "pause_kstuff_on_open_secs", mark("Seconds until kstuff pauses"), "10", 0, 999),
            switch("kstuff", "enable_kstuff_on_close", mark("Resume kstuff when a game closes")),

            switch(mark("Fan and games"), "enable_fan_speed", mark("Set the fan threshold")),
            number(mark("Fan and games"), "fan_threshold", mark("Fan threshold in °C"), "77", 10, 99, mark("The fan speeds up above this temperature.")),
            switch(mark("Fan and games"), "etaHEN_Game_Options", mark("etaHEN entries in the options menu of games"), "1"),
        )

        fun parse(data: ByteArray): EtaHenConfig {
            // Versions before 17 of the desktop program wrote a byte order mark, which etaHEN reads as part of the first line.
            val hasMark = data.size >= 3 && data[0] == 0xEF.toByte() && data[1] == 0xBB.toByte() && data[2] == 0xBF.toByte()
            val start = if (hasMark) 3 else 0
            val text = String(data, start, data.size - start, Charsets.ISO_8859_1)
            val lines = text.split('\n').mapTo(ArrayList()) { it.trimEnd('\r') }
            if (lines.last().isEmpty()) lines.removeAt(lines.size - 1)
            return EtaHenConfig(lines, if ("\r\n" in text) "\r\n" else "\n")
        }

        /** Checks a value before it is written. Returns an error text or null. */
        fun check(option: EtaHenOption, value: String): String? {
            if (option.kind != EtaHenOptionKind.Number) return null
            val number = numberOf(value)
            return if (number != null && number in option.minimum..option.maximum) null else t("{0}: enter a number from {1} to {2}.", option.label, option.minimum, option.maximum)
        }

        /** The number of a text that has only digits. */
        internal fun numberOf(text: String): Int? = if (text.isNotEmpty() && text.all { it in '0'..'9' }) text.toIntOrNull() else null

        private fun switch(group: String, key: String, label: String, fallback: String = "0") = EtaHenOption(group, key, label, EtaHenOptionKind.Switch, fallback)

        private fun choice(group: String, key: String, label: String, vararg choices: String) = EtaHenOption(group, key, label, EtaHenOptionKind.Choice, "0", choices.asList())

        private fun number(group: String, key: String, label: String, fallback: String, minimum: Int, maximum: Int, help: String = "") =
            EtaHenOption(group, key, label, EtaHenOptionKind.Number, fallback, minimum = minimum, maximum = maximum, helpText = help)

        private fun clean(text: String): String = text.trim { it <= ' ' }

        private fun isSection(line: String): Boolean = clean(line).let { it.length > 1 && it.first() == '[' && it.last() == ']' && clean(it.substring(1, it.length - 1)) == SECTION }
    }
}
