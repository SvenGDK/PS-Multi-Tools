package com.psmultitools.core.ps5

import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.readAll
import com.psmultitools.core.io.write
import com.psmultitools.core.net.ConsoleFtp
import com.psmultitools.core.net.FtpAddress
import com.psmultitools.core.text.Dates
import com.psmultitools.core.text.t
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import java.io.IOException

/** One setting with its value in the file and the value on the page. */
class EtaHenItem private constructor(val option: EtaHenOption, private val original: String, private val input: String) {
    /** The text for the file. Unchanged settings keep the exact text, also when it has a meaning this version does not know. */
    val value: String
        get() = when (option.kind) {
            EtaHenOptionKind.Switch -> if ((input != "0") == (original != "0")) original else input
            // An empty field changes nothing.
            EtaHenOptionKind.Number -> if (input.isEmpty() || input == shown(option, original)) original else EtaHenConfig.numberOf(input)?.toString() ?: input
            EtaHenOptionKind.Choice -> input
        }

    val isChanged: Boolean get() = value != original

    /** Position of a switch. */
    val isOn: Boolean get() = input != "0"

    /** Text in the field of a number. */
    val text: String get() = input

    /** What is wrong with the value on the page, null when it can be saved. */
    val problem: String? get() = if (isChanged) EtaHenConfig.check(option, value) else null

    /** The names of the values. A value this version does not know gets an entry of its own, so it is kept. */
    val choices: List<String> get() = option.choices.let { if (isKnown) it else it + t("Other value ({0})", original) }

    /** The chosen entry of [choices]. */
    val index: Int get() = indexOf(input) ?: option.choiceCount

    private val isKnown: Boolean get() = indexOf(original) != null

    internal fun withInput(text: String): EtaHenItem = EtaHenItem(option, original, text)

    internal fun withIndex(index: Int): EtaHenItem = withInput(if (index in 0 until option.choiceCount) index.toString() else original)

    internal fun undone(): EtaHenItem = withInput(shown(option, original))

    /** The index of a known value. "01" is known to etaHEN as well, but only "1" is written. */
    private fun indexOf(text: String): Int? = EtaHenConfig.numberOf(text)?.takeIf { it < option.choiceCount }

    internal companion object {
        /** Takes over a value of the file. */
        fun of(option: EtaHenOption, value: String?): EtaHenItem {
            val original = if (value.isNullOrEmpty()) option.fallback else value
            return EtaHenItem(option, original, shown(option, original))
        }

        /** The field of a number stays empty when the file has another text there. */
        private fun shown(option: EtaHenOption, value: String): String = if (option.kind == EtaHenOptionKind.Number) EtaHenConfig.numberOf(value)?.toString().orEmpty() else value
    }
}

/** What the page of the etaHEN settings shows. */
data class EtaHenState(
    val items: List<EtaHenItem> = EtaHenConfig.options.map { EtaHenItem.of(it, null) },
    /** True when a file was loaded, from the console or from the copy of the last visit. */
    val isLoaded: Boolean = false,
    /** Where the values come from, in words. */
    val source: String = "",
) {
    /** The settings below their headings. */
    val groups: List<Pair<String, List<EtaHenItem>>> get() = items.groupBy { it.option.group }.toList()

    val changes: Int get() = items.count { it.isChanged }

    val changeText: String get() = changes.let { if (it == 0) t("No changes") else t(it, "{0} change", "{0} changes", it) }
}

/**
 * Edits the settings of etaHEN on a PS5.
 * @param copies Folder of this app for a copy of the last file of each console, so its settings can be prepared while the console is off.
 */
class EtaHenEditor(private val backups: ConsoleBackups, private val copies: StorageFolder) {
    private val current = MutableStateFlow(EtaHenState())

    val state: StateFlow<EtaHenState> = current.asStateFlow()

    fun setSwitch(option: EtaHenOption, isOn: Boolean) = change(option) { it.withInput(if (isOn) "1" else "0") }

    /** Takes the text of a field with a number. [EtaHenItem.problem] tells when it is not a good one. */
    fun setNumber(option: EtaHenOption, text: String) = change(option) { it.withInput(text.trim()) }

    /** Chooses an entry of [EtaHenItem.choices]. */
    fun choose(option: EtaHenOption, index: Int) = change(option) { it.withIndex(index) }

    /** Puts one setting back to the value of the file. */
    fun undo(option: EtaHenOption) = change(option) { it.undone() }

    fun undoAll() = current.update { state -> state.copy(items = state.items.map { it.undone() }) }

    /** Shows the copy of the last visit when there is one. */
    fun loadCopy(host: String) {
        val file = copies.find(copyName(host)) as? StorageFile ?: return
        val data = try {
            file.open().use { it.readAll(MAX_SIZE) }
        } catch (_: IOException) {
            return
        }
        show(EtaHenConfig.parse(data), t("Safety copy from {0}", Dates.dateTime(file.modified)))
    }

    /** Question before the settings are loaded again, null when nothing would be lost. */
    fun loadQuestion(): String? = current.value.changes.let { if (it == 0) null else t(it, "{0} change on this page will be lost.", "{0} changes on this page will be lost.", it) }

    fun load(address: FtpAddress, operation: Operation) {
        val data = ConsoleFtp.connect(address, operation).use { it.read(EtaHenConfig.REMOTE_PATH, operation, MAX_SIZE) }
            ?: throw UserException(t("The console has no {0}. Start etaHEN once to create the file.", EtaHenConfig.REMOTE_PATH))
        keep(address.host, data)
        show(EtaHenConfig.parse(data), t("Loaded from {0} at {1}", address.host.trim(), Dates.time()))
    }

    /** Writes the changes to the console. The backup is null when the console had no file yet. */
    fun save(address: FtpAddress, operation: Operation): Pair<String, ConsoleBackup?> {
        val changes = current.value.items.filter { it.isChanged }
        if (changes.isEmpty()) throw UserException(t("Nothing was changed."))
        changes.firstNotNullOfOrNull { it.problem }?.let { throw UserException(it) }
        var backup: ConsoleBackup? = null
        ConsoleFtp.connect(address, operation).use { ftp ->
            // The changes go into the current file, so nothing is lost that etaHEN has written since the file was loaded.
            val before = ftp.read(EtaHenConfig.REMOTE_PATH, operation, MAX_SIZE)
            if (before == null) operation.log(t("The console has no settings file yet. It will be created."))
            else backup = backups.create(ftp.host, TOOL_ID, t(changes.size, "{0} etaHEN setting changed", "{0} etaHEN settings changed", changes.size)).also { it.add("config.ini", EtaHenConfig.REMOTE_PATH, before) }
            val config = EtaHenConfig.parse(before ?: ByteArray(0))
            for (item in changes) {
                val key = item.option.key
                operation.log("$key: ${config[key] ?: t("not set")} -> ${item.value}")
                config[key] = item.value
            }
            val data = config.toBytes()
            ftp.write(EtaHenConfig.REMOTE_PATH, data, operation)
            if (!data.contentEquals(ftp.read(EtaHenConfig.REMOTE_PATH, operation, MAX_SIZE))) throw UserException(t("The file on the console differs from the one that was sent. Save again."))
            keep(address.host, data)
            show(config, t("Saved on {0} at {1}", address.host.trim(), Dates.time()))
        }
        return t("The settings were saved on the console. etaHEN uses them the next time it starts.") to backup
    }

    /** Question before [restore]. */
    fun restoreQuestion(backup: ConsoleBackup, host: String): String = t("The settings from the backup \"{0}\" will be written to the PS5 at {1}.", backup.title, host)

    /** Writes the file of a backup to the console and returns a message for the user. */
    fun restore(backup: ConsoleBackup, address: FtpAddress, operation: Operation): String {
        ConsoleFtp.connect(address, operation).use { backup.restore(it, operation) }
        backup.files.firstOrNull()?.let { backup.find(it.name) }?.open()?.use { it.readAll(MAX_SIZE) }?.let { data ->
            keep(address.host, data)
            show(EtaHenConfig.parse(data), t("Restored on {0} at {1}", address.host.trim(), Dates.time()))
        }
        return t("The old settings are back on the console. etaHEN uses them the next time it starts.")
    }

    private fun change(option: EtaHenOption, block: (EtaHenItem) -> EtaHenItem) =
        current.update { state -> state.copy(items = state.items.map { if (it.option.key == option.key) block(it) else it }) }

    private fun show(config: EtaHenConfig, source: String) {
        current.value = EtaHenState(EtaHenConfig.options.map { EtaHenItem.of(it, config[it.key]) }, true, source)
    }

    /** The console has the settings already, so a full storage of the device is no reason to report a failure. */
    private fun keep(host: String, data: ByteArray) {
        try {
            copies.write(copyName(host), data)
        } catch (_: IOException) {
            return
        }
    }

    private fun copyName(host: String): String = FileNames.clean(host.trim(), "console") + ".ini"

    companion object {
        /** Backups are stored under the name of the tool. */
        const val TOOL_ID = "ps5.etahen"
        private const val MAX_SIZE = 4 shl 20
    }
}
