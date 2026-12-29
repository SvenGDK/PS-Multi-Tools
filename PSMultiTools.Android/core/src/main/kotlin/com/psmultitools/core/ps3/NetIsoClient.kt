package com.psmultitools.core.ps3

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.i64be
import com.psmultitools.core.io.putI32be
import com.psmultitools.core.io.putI64be
import com.psmultitools.core.io.putU16be
import com.psmultitools.core.io.readAt
import com.psmultitools.core.net.ConsoleText
import com.psmultitools.core.net.connect
import com.psmultitools.core.text.t
import java.io.BufferedInputStream
import java.io.Closeable
import java.io.DataInputStream
import java.io.EOFException
import java.io.IOException
import java.net.Socket

/**
 * A file or folder on a ps3netsrv server.
 * @property path Path on the server as the server writes it. Servers on Windows do not use UTF-8.
 * @property size Size in bytes, 0 for folders.
 * @property modified Time of the last change in milliseconds since 1970.
 */
class NetIsoEntry(val name: String, val path: ByteArray, val isFolder: Boolean, val size: Long, val modified: Long)

/**
 * Reads folders and files of a ps3netsrv server with the same protocol as the console. Many servers allow one connection per device,
 * so the console is not disturbed.
 */
class NetIsoClient private constructor(private val socket: Socket) : Closeable {
    private val input = DataInputStream(BufferedInputStream(socket.getInputStream(), 1 shl 16))
    private var openFile: RemoteFileSource? = null

    /** Content of a folder, or null when it does not exist. Folders that the server adds from its lists are included. */
    @Synchronized
    fun list(folder: ByteArray): List<NetIsoEntry>? = guard {
        sendPath(NetIsoProtocol.OPEN_DIR, folder)
        if (input.readInt() != 0) return null
        socket.getOutputStream().write(command(NetIsoProtocol.READ_DIR))
        val count = input.readLong()
        if (count !in 0..MAX_ENTRIES) throw UserException(t("The ps3netsrv server sent an answer that makes no sense."))
        val list = ArrayList<NetIsoEntry>(count.toInt())
        val data = ByteArray(NetIsoProtocol.ENTRY_SIZE)
        val prefix = folder.copyOf(folder.indexOfLast { it != SLASH } + 1) + SLASH
        repeat(count.toInt()) {
            input.readFully(data)
            var end = NAME_START
            while (end < data.size && data[end] != 0.toByte()) end++
            val name = data.copyOfRange(NAME_START, end)
            if (name.isEmpty() || name.contentEquals(byteArrayOf(DOT)) || name.contentEquals(byteArrayOf(DOT, DOT))) return@repeat
            val isFolder = data[16] != 0.toByte()
            list += NetIsoEntry(ConsoleText.decode(name), prefix + name, isFolder, if (isFolder) 0 else maxOf(0, data.i64be(0)), data.i64be(8).coerceIn(0, MAX_TIME) * 1000)
        }
        list
    }

    fun list(folder: String): List<NetIsoEntry>? = list(folder.toByteArray())

    /** Size of all files in a folder, 0 when it does not exist. */
    @Synchronized
    fun sizeOfFolder(folder: ByteArray): Long = guard {
        sendPath(NetIsoProtocol.GET_DIR_SIZE, folder)
        maxOf(0, input.readLong())
    }

    /** A small file, or null when it does not exist or is too large. */
    fun readFile(path: ByteArray, maxSize: Int): ByteArray? = open(path)?.let { if (it.size > maxSize) null else it.readAt(0, it.size.toInt()) }

    /** Opens a file for reading, or returns null when it does not exist. The server has one open file per connection, so changing between two files is slow. */
    fun open(path: ByteArray): RandomSource? {
        val file = RemoteFileSource(path)
        return if (openOnServer(file)) file else null
    }

    fun open(path: String): RandomSource? = open(path.toByteArray())

    override fun close() = socket.close()

    @Synchronized
    private fun openOnServer(file: RemoteFileSource): Boolean = guard {
        openFile = null
        sendPath(NetIsoProtocol.OPEN_FILE, file.path)
        file.size = input.readLong()
        input.readLong()
        if (file.size >= 0) openFile = file
        file.size >= 0
    }

    @Synchronized
    private fun read(file: RemoteFileSource, position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
        if (openFile !== file && !openOnServer(file)) throw UserException(t("The ps3netsrv server could not read the file."))
        return guard {
            val command = command(NetIsoProtocol.READ_FILE)
            command.putI32be(4, count)
            command.putI64be(8, position)
            socket.getOutputStream().write(command)
            val received = input.readInt()
            if (received !in 0..count) throw UserException(t("The ps3netsrv server could not read the file."))
            input.readFully(buffer, offset, received)
            received
        }
    }

    private fun command(number: Int) = ByteArray(NetIsoProtocol.COMMAND_SIZE).also { it.putU16be(0, number) }

    private fun sendPath(number: Int, path: ByteArray) {
        require(path.size <= 0xFFFF) { "The path is too long." }
        val command = command(number)
        command.putU16be(2, path.size)
        socket.getOutputStream().write(command + path)
    }

    private inline fun <R> guard(work: () -> R): R = try {
        work()
    } catch (error: IOException) {
        throw UserException(t("The connection to the ps3netsrv server was lost."), error)
    }

    private inner class RemoteFileSource(val path: ByteArray) : RandomSource {
        override var size = 0L

        /** Small reads are frequent in file tables, so a little more is loaded at once. */
        private val block = ByteArray(BLOCK_SIZE)
        private var start = 0L
        private var filled = 0

        @Synchronized
        override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
            if (position >= size) return -1
            if (count >= BLOCK_SIZE) return load(position, buffer, offset, minOf(count.toLong(), size - position, MAX_READ).toInt())
            if (position < start || position >= start + filled) {
                filled = 0
                filled = load(position, block, 0, minOf(BLOCK_SIZE.toLong(), size - position).toInt())
                start = position
            }
            val inside = (position - start).toInt()
            val part = minOf(count, filled - inside)
            System.arraycopy(block, inside, buffer, offset, part)
            return part
        }

        private fun load(position: Long, buffer: ByteArray, offset: Int, count: Int): Int = read(this, position, buffer, offset, count).also { if (it <= 0) throw EOFException() }
    }

    companion object {
        const val DEFAULT_PORT = 38008
        private const val MAX_ENTRIES = 100_000L
        private const val MAX_READ = 1L shl 20
        private const val BLOCK_SIZE = 1 shl 14
        private const val NAME_START = 17
        private const val MAX_TIME = 1L shl 40
        private const val SLASH = '/'.code.toByte()
        private const val DOT = '.'.code.toByte()

        /** Connects to a server. The connection belongs into [Operation.guard] or [Operation.watch]. */
        fun connect(host: String, port: Int, operation: Operation): NetIsoClient {
            val socket = try {
                operation.connect(host, port, 4000)
            } catch (error: IOException) {
                throw UserException(t("No connection to the ps3netsrv server {0}:{1}.", host.trim(), port), error)
            }
            socket.soTimeout = 20_000
            return NetIsoClient(socket)
        }
    }
}

/** Numbers of the ps3netsrv protocol. All values are big endian. */
internal object NetIsoProtocol {
    const val OPEN_FILE = 0x1224
    const val READ_FILE_CRITICAL = 0x1225
    const val READ_CD_2048_CRITICAL = 0x1226
    const val READ_FILE = 0x1227
    const val CREATE_FILE = 0x1228
    const val WRITE_FILE = 0x1229
    const val OPEN_DIR = 0x122A
    const val READ_DIR_ENTRY = 0x122B
    const val DELETE_FILE = 0x122C
    const val MKDIR = 0x122D
    const val RMDIR = 0x122E
    const val READ_DIR_ENTRY_V2 = 0x122F
    const val STAT_FILE = 0x1230
    const val GET_DIR_SIZE = 0x1231
    const val READ_DIR = 0x1232

    const val COMMAND_SIZE = 16

    /** Size, time, kind and 512 bytes for the name. */
    const val ENTRY_SIZE = 529
}
