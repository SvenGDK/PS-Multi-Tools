package com.psmultitools.core.ps5

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.io.ExactJson
import com.psmultitools.core.io.JsonText
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.long
import com.psmultitools.core.io.text
import com.psmultitools.core.net.HostNames
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.io.IOException
import java.net.ConnectException
import java.util.concurrent.CancellationException

/** What happened with a line of the payload list. */
enum class PayloadState { Waiting, Sending, Sent, Failed }

/** One line of the list: a file, the wait before it and its port. */
class PayloadItem internal constructor(
    /** Stays the same while the line changes. */
    val id: Long,
    /** What the app needs to find the file again after a restart. */
    val key: String,
    val name: String,
    internal val file: StorageFile?,
    /** Seconds to wait before the file is sent, counted from the end of the previous one. */
    val delay: Int = 0,
    /** Null: the payload port of the console. */
    val port: Int? = null,
    /** Sends the size in front of the file, as the mast1c0re loader expects it. */
    val usesHeader: Boolean = false,
    /** What looks wrong with the file, null when nothing does. */
    val hint: String? = null,
    val state: PayloadState = PayloadState.Waiting,
) {
    /** The place of the file in words, "" when it does not exist any more. */
    val location: String get() = file?.location.orEmpty()

    internal fun with(delay: Int = this.delay, port: Int? = this.port, usesHeader: Boolean = this.usesHeader, hint: String? = this.hint, state: PayloadState = this.state): PayloadItem =
        PayloadItem(id, key, name, file, delay, port, usesHeader, hint, state)
}

/**
 * Payloads that are sent one after the other to a PS4 or PS5.
 * @param find Finds a file of the saved list again, null when it is gone.
 * @param onChange Called with the list as text after every change, so the app can save it.
 */
class PayloadQueue(private val find: (key: String) -> StorageFile?, private val onChange: (String) -> Unit = {}) {
    private val list = MutableStateFlow<List<PayloadItem>>(emptyList())
    private var lastId = 0L

    val items: StateFlow<List<PayloadItem>> = list.asStateFlow()

    /** Adds a file at the end. Returns an error text when it is no payload, otherwise null. */
    fun add(key: String, file: StorageFile, console: ConsoleId): String? {
        if (!PayloadFiles.isPayload(file.name)) return t("{0} is not a payload. ELF, BIN, JAR, JS and LUA files can be sent.", file.name)
        val port = PayloadFiles.defaultPort(file.name, 0).takeIf { it != 0 }
        change { it + PayloadItem(nextId(), key, file.name, file, port = port, hint = hintFor(file, console)) }
        return null
    }

    fun remove(id: Long) = change { all -> all.filter { it.id != id } }

    /** Moves a line one place up or down. */
    fun move(id: Long, down: Boolean) = change { all ->
        val from = all.indexOfFirst { it.id == id }
        val to = if (down) from + 1 else from - 1
        if (from < 0 || to !in all.indices) all else all.toMutableList().also { it.add(to, it.removeAt(from)) }
    }

    fun setDelay(id: Long, seconds: Int) = change(id) { it.with(delay = seconds.coerceIn(0, MAX_DELAY)) }

    /** @param port Null for the payload port of the console. */
    fun setPort(id: Long, port: Int?) = change(id) { it.with(port = port, usesHeader = it.usesHeader || port == PayloadFiles.MAST1CORE_PORT) }

    fun setHeader(id: Long, isOn: Boolean) = change(id) { it.with(usesHeader = isOn) }

    /** Looks at the files again, because another console was chosen or a file can be gone. */
    fun check(console: ConsoleId) {
        for (item in list.value) {
            val hint = hintFor(item.file, console)
            list.update { all -> all.map { if (it.id == item.id) it.with(hint = hint) else it } }
        }
    }

    /**
     * Sends all payloads in their order and returns a message for the user.
     * @param payloadPort Port for the lines without an own one.
     * @param onRefused GoldHEN ends its BinLoader after every payload. The app shows this question and returns true when the user has turned it on again.
     */
    fun run(host: String, payloadPort: Int, console: ConsoleId, operation: Operation, onRefused: (question: String) -> Boolean = { false }): String {
        val jobs = list.value
        if (jobs.isEmpty()) throw UserException(t("Add a payload first."))
        jobs.forEach { setState(it, PayloadState.Waiting) }
        // All lines are checked first, so the list does not stop half way because of a typing error.
        for (job in jobs) {
            if (!exists(job.file)) throw UserException(t("{0} does not exist anymore. Remove the line or choose the file again.", job.location.ifEmpty { job.name }))
            if (!HostNames.isValidPort(job.port ?: payloadPort)) throw UserException(t("{0}: enter a port from 1 to 65535.", job.name))
        }
        val address = host.trim()
        jobs.forEachIndexed { i, job ->
            for (left in job.delay downTo 1) {
                operation.begin(t("{0} will be sent in {1} s", job.name, left))
                operation.sleep(1000)
            }
            setState(job, PayloadState.Sending)
            val port = job.port ?: payloadPort
            try {
                send(job, address, port, console, operation, onRefused)
                setState(job, PayloadState.Sent)
                operation.log(t("{0} was sent to {1}:{2}.", job.name, address, port))
            } catch (error: CancellationException) {
                setState(job, PayloadState.Waiting)
                throw error
            } catch (error: Exception) {
                setState(job, PayloadState.Failed)
                if (jobs.size == 1) throw error
                throw UserException(Texts.sentences(Texts.titled(job.name, describe(error)), if (i + 1 < jobs.size) t("The payloads after it were not sent.") else null), error)
            }
        }
        return if (jobs.size == 1) t("{0} was sent.", jobs[0].name) else t(jobs.size, "{0} payload was sent.", "{0} payloads were sent.", jobs.size)
    }

    /** The list for the settings. */
    fun toJson(): String = ExactJson.write(
        JsonArray(
            list.value.map {
                JsonObject(
                    linkedMapOf(
                        "Path" to JsonPrimitive(it.key), "Name" to JsonPrimitive(it.name), "Delay" to JsonPrimitive(it.delay),
                        "Port" to JsonPrimitive(it.port ?: 0), "Header" to JsonPrimitive(it.usesHeader),
                    ),
                )
            },
        ),
    )

    /** Reads the list of the last visit. Damaged text gives an empty list. */
    fun load(json: String?, console: ConsoleId) {
        val saved = try {
            if (json.isNullOrEmpty()) null else JsonText.parse(json) as? JsonArray
        } catch (_: SerializationException) {
            null
        }
        list.value = saved.orEmpty().filterIsInstance<JsonObject>().filter { it.text("Path").isNotEmpty() }.map { entry ->
            val key = entry.text("Path")
            val file = try {
                find(key)
            } catch (_: IOException) {
                null
            } catch (_: UserException) {
                null
            }
            PayloadItem(
                nextId(), key, file?.name ?: entry.text("Name").ifEmpty { key.substringAfterLast('/') }, file, (entry.long("Delay") ?: 0).coerceIn(0, MAX_DELAY.toLong()).toInt(),
                (entry.long("Port") ?: 0).takeIf { it in 1..65535 }?.toInt(), entry.text("Header") == "true", hintFor(file, console),
            )
        }
    }

    /** Sends one payload. The user gets the time to turn the BinLoader of GoldHEN on again. */
    private fun send(job: PayloadItem, host: String, port: Int, console: ConsoleId, operation: Operation, onRefused: (String) -> Boolean) {
        while (true) {
            try {
                return PayloadFiles.send(job.file!!, host, port, operation, job.usesHeader)
            } catch (error: UserException) {
                if (console != ConsoleId.PS4 || !isRefused(error.cause)) throw error
                val question = t("The PS4 refuses the connection for {0}. GoldHEN turns its BinLoader off after every payload. Turn on \"BinLoader Server\" in the GoldHEN settings, then continue.", job.name)
                if (!onRefused(question)) throw error
                operation.throwIfCancelled()
            }
        }
    }

    /** Other reasons, such as a console that is off, have the same class but another message on some systems. */
    private fun isRefused(error: Throwable?): Boolean = error is ConnectException && error.message.orEmpty().contains("refused", ignoreCase = true)

    private fun hintFor(file: StorageFile?, console: ConsoleId): String? = try {
        if (exists(file)) PayloadFiles.warning(file!!, console) else t("This file does not exist anymore.")
    } catch (error: IOException) {
        describe(error)
    } catch (error: UserException) {
        describe(error)
    }

    private fun exists(file: StorageFile?): Boolean = try {
        file?.open()?.close()
        file != null
    } catch (_: IOException) {
        false
    }

    private fun setState(item: PayloadItem, state: PayloadState) = list.update { all -> all.map { if (it.id == item.id) it.with(state = state) else it } }

    private fun change(id: Long, block: (PayloadItem) -> PayloadItem) = change { all -> all.map { if (it.id == id) block(it) else it } }

    private fun change(block: (List<PayloadItem>) -> List<PayloadItem>) {
        list.update(block)
        onChange(toJson())
    }

    @Synchronized
    private fun nextId(): Long = ++lastId

    companion object {
        /** An hour is more than any payload needs. */
        const val MAX_DELAY = 3600

        /** Title of the question that [run] asks. */
        val refusedTitle: String get() = t("The payload receiver is off")
    }
}
