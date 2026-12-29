package com.psmultitools.core.ps5

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.i32be
import com.psmultitools.core.io.putI64le
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.u16le
import com.psmultitools.core.net.PayloadSender
import com.psmultitools.core.text.t
import java.io.IOException

/** Kinds of files that payload loaders on a console accept, and the ports they listen on. */
object PayloadFiles {
    /** Port of the network loader for the PS2 emulator exploit. It expects a header in front of each file. */
    const val MAST1CORE_PORT = 9045

    /** Port of the Remote JS loader of Y2JB. */
    const val Y2JB_PORT = 50000

    private const val JAR_PORT = 9025
    private const val LUA_PORT = 9026
    private val extensions = setOf(".elf", ".bin", ".jar", ".js", ".lua")

    fun isPayload(name: String): Boolean = FileNames.extension(name) in extensions

    /** The usual port for a file: JAR, JS and LUA have their own loaders, everything else goes to the payload port of the settings. */
    fun defaultPort(name: String, payloadPort: Int): Int = when (FileNames.extension(name)) {
        ".jar" -> JAR_PORT
        ".js" -> Y2JB_PORT
        ".lua" -> LUA_PORT
        else -> payloadPort
    }

    /** All payloads below a folder, newest first. Folders without access are left out. */
    fun find(folder: StorageFolder, operation: Operation): List<StorageFile> {
        val found = ArrayList<StorageFile>()
        fun search(folder: StorageFolder) {
            operation.throwIfCancelled()
            val entries = try {
                folder.list()
            } catch (_: IOException) {
                emptyList<StorageEntry>()
            }
            for (entry in entries) {
                if (entry is StorageFolder) search(entry)
                else if (entry is StorageFile && isPayload(entry.name)) found += entry
            }
        }
        search(folder)
        return found.sortedByDescending { it.modified }
    }

    /** What the network loader of mast1c0re expects before the data: the magic number 0x0000EA6E and the size, both little-endian. */
    fun mast1coreHeader(size: Long): ByteArray = ByteArray(12).also {
        it.putI32le(0, 0xEA6E)
        it.putI64le(4, size)
    }

    /** A hint for the user when a file does not look like the console can run it. Null when nothing is wrong. */
    fun warning(file: StorageFile, console: ConsoleId): String? {
        if (FileNames.extension(file.name) != ".elf") return null
        val head = file.open().use { it.readUpTo(0, 20) }
        if (head.size < 20 || head.i32be(0) != 0x7F454C46) return t("The file has the extension .elf but is not an ELF file.")
        // PS4 and PS5 use x86-64. A MIPS file is a program for the PS2 and belongs to mast1c0re.
        return when (head.u16le(18)) {
            0x3E -> null
            0x08 -> t("This is a program for the PS2. Send it to the mast1c0re loader on port 9045.")
            else -> t("This ELF file is not made for the {0}.", console.label)
        }
    }

    /** Sends a file to a loader. Its answer goes into the log. */
    internal fun send(file: StorageFile, host: String, port: Int, operation: Operation, withHeader: Boolean = false) {
        val answer = file.open().use { PayloadSender.send(host, port, file.name, it, operation, header = if (withHeader) mast1coreHeader(it.size) else ByteArray(0)) }
        if (answer.isNotEmpty()) operation.log(answer)
    }
}

/** Sends PS2 games to the network game loader of mast1c0re, which runs on a PS4 or PS5. */
object Ps2GameSender {
    /** What the user has to do before. */
    val note: String
        get() = t("The console needs the network game loader first: send its ELF file on the Payloads page. Then send the game, and at the end the config file if the game needs one. Both go to port 9045.")

    /** Question before [sendGame]. */
    fun question(game: StorageFile, console: ConsoleId, host: String): String =
        t("{0} ({1}) will be sent to the {2} at {3}. The network game loader has to be running there.", game.name, ByteSize.format(game.size), console.label, host)

    /** Sends the disc image and returns a message for the user. */
    fun sendGame(game: StorageFile, host: String, operation: Operation, port: Int = PayloadFiles.MAST1CORE_PORT): String {
        PayloadFiles.send(game, host, port, operation, withHeader = true)
        return t("The game was sent. Send the config file now if the game needs one.")
    }

    /** Sends the optional config file, which comes after the game, and returns a message for the user. */
    fun sendConfig(config: StorageFile, host: String, operation: Operation, port: Int = PayloadFiles.MAST1CORE_PORT): String {
        PayloadFiles.send(config, host, port, operation, withHeader = true)
        return t("The config file was sent.")
    }
}
