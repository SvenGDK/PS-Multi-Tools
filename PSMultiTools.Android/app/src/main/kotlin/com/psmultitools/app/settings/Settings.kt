package com.psmultitools.app.settings

import android.content.Context
import android.util.AtomicFile
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.psmultitools.app.AppLog
import com.psmultitools.app.theme.ThemeChoice
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.net.FtpAddress
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import java.io.FileNotFoundException
import java.io.IOException
import java.util.concurrent.Executors

/** Address and ports of one console. */
@Serializable
data class ConsoleAddress(
    val host: String = "",
    val ftpPort: Int = 2121,
    val payloadPort: Int = 9021,
    val user: String = "anonymous",
    val password: String = "anonymous",
) {
    val ftp: FtpAddress get() = FtpAddress(host, ftpPort, user.ifEmpty { "anonymous" }, password)

    companion object {
        /** The usual ports of the services on a console. */
        fun usual(console: ConsoleId): ConsoleAddress = when (console) {
            ConsoleId.PS3 -> ConsoleAddress(ftpPort = 21, payloadPort = 0)
            ConsoleId.PS4 -> ConsoleAddress(payloadPort = 9090)
            else -> ConsoleAddress()
        }
    }
}

/** A folder of the library. */
@Serializable
data class LibraryFolder(val address: String, val name: String)

/** What the app remembers. */
@Serializable
data class Settings(
    /** Code of a language, null for the one of the system. */
    val language: String? = null,
    val theme: ThemeChoice = ThemeChoice.Automatic,
    /** Address of the folder for results, null for Download/PS Multi Tools. */
    val outputFolder: String? = null,
    val consoles: Map<ConsoleId, ConsoleAddress> = emptyMap(),
    /** The console the user works with most, chosen first by tools for several consoles. */
    val lastConsole: ConsoleId? = null,
    val recentTools: List<String> = emptyList(),
    val checksForUpdates: Boolean = true,
    val loadsCovers: Boolean = true,
    val libraryFolders: List<LibraryFolder> = emptyList(),
    /** Web address of the own download server, "" for the one of this version. */
    val downloadServer: String = "",
    /** Values of single tools, for example "sender.port". */
    val values: Map<String, String> = emptyMap(),
) {
    fun console(id: ConsoleId): ConsoleAddress = consoles[id] ?: ConsoleAddress.usual(id)
}

/** Keeps the settings in a file of the app. Changes come from the main thread and are saved on another one. */
class SettingsStore(context: Context) {
    private val file = AtomicFile(context.filesDir.resolve("settings.json"))
    private val writer = Executors.newSingleThreadExecutor()
    private val json = Json {
        ignoreUnknownKeys = true
        coerceInputValues = true
    }

    /** The current values. Screens that read them are drawn again after a change. */
    var current by mutableStateOf(read())
        private set

    fun update(change: (Settings) -> Settings) {
        val next = change(current)
        if (next == current) return
        current = next
        writer.execute { write(next) }
    }

    fun setConsole(id: ConsoleId, address: ConsoleAddress) = update { it.copy(consoles = it.consoles + (id to address)) }

    fun value(key: String): String? = current.values[key]

    fun setValue(key: String, value: String?) = update { it.copy(values = if (value == null) it.values - key else it.values + (key to value)) }

    private fun read(): Settings = try {
        json.decodeFromString<Settings>(file.readFully().toString(Charsets.UTF_8))
    } catch (_: FileNotFoundException) {
        Settings()
    } catch (error: IOException) {
        AppLog.error("Settings", "The settings could not be read", error)
        Settings()
    } catch (error: SerializationException) {
        AppLog.error("Settings", "The settings are damaged", error)
        Settings()
    }

    private fun write(settings: Settings) {
        try {
            val stream = file.startWrite()
            try {
                stream.write(json.encodeToString(settings).toByteArray())
                file.finishWrite(stream)
            } catch (error: IOException) {
                file.failWrite(stream)
                throw error
            }
        } catch (error: IOException) {
            AppLog.error("Settings", "The settings could not be saved", error)
        }
    }
}
