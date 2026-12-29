package com.psmultitools.core.ps3

import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.FolderWriter
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.SourceStream
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.requireSpace
import com.psmultitools.core.net.ConsoleFtp
import com.psmultitools.core.net.FtpAddress
import com.psmultitools.core.net.RemotePath
import com.psmultitools.core.text.t
import java.io.Closeable
import java.io.EOFException
import java.io.IOException
import java.io.InputStream

/**
 * A file or folder on a PS3 or on one of its network servers.
 * @property path Path on the console as text, for example "/net0/PS3ISO/Game.iso".
 * @property webPath The same path for web addresses.
 * @property size Size in bytes, 0 for folders.
 * @property serverPath Path on the ps3netsrv server, exactly as the server writes it.
 */
class RemoteFile(val name: String, val path: String, val webPath: String, val isFolder: Boolean, val size: Long, val serverPath: ByteArray = ByteArray(0)) {
    /** A file with a known name below this folder. */
    fun child(relative: String): RemoteFile =
        RemoteFile(relative.substringAfterLast('/'), "$path/$relative", "$webPath/${WebManPath.escape(relative)}", isFolder = false, 0, serverPath + "/$relative".toByteArray())

    /** The folder this file is in. */
    internal fun parent(): RemoteFile {
        val end = serverPath.lastIndexOf('/'.code.toByte())
        return RemoteFile("", RemotePath.folderOf(path), webPath.substringBeforeLast('/'), isFolder = true, 0, serverPath.copyOf(maxOf(0, end)))
    }
}

/** The whole content of a remote file, to read it once from the start to the end. */
class RemoteContent(val length: Long, val stream: InputStream, private val resource: Closeable) : Closeable {
    override fun close() = resource.close()
}

/**
 * Reaches the files of a PS3: over FTP, over webMAN MOD, or directly on the ps3netsrv server the console uses.
 * @param address Address and login of the console.
 * @param webPort Port of webMAN MOD.
 * @property server Null for the drives of the console.
 */
class Ps3Remote(private val address: FtpAddress, private val webPort: Int = WebManClient.DEFAULT_PORT, val server: WebManServer? = null) {
    /** Opens a connection. The caller closes it. */
    fun open(operation: Operation): RemoteSource {
        val web = WebManClient(address.host, webPort)
        if (server != null) return NetIsoSource.open(server, operation) ?: WebSource(web)
        return try {
            FtpSource(ConsoleFtp.connect(address, operation), web)
        } catch (error: UserException) {
            if (web.isReachable(operation)) WebSource(web) else throw error
        }
    }

    /** Reads one small file. Null when it does not exist or is too large. */
    fun read(file: RemoteFile, maxSize: Int, operation: Operation): ByteArray? = open(operation).use { it.read(file, maxSize, operation) }

    /**
     * Copies a file or folder into a folder of this device. The parts of a split image and the sheet of a CD image come along.
     * @return The new file or folder.
     */
    fun download(file: RemoteFile, target: StorageFolder, operation: Operation): StorageEntry {
        val source = open(operation)
        return source.use { if (it is FtpSource) download(it.ftp, file, target, operation) else download(it, file, target, operation) }
    }

    private fun download(ftp: ConsoleFtp, file: RemoteFile, target: StorageFolder, operation: Operation): StorageEntry {
        val name = FileNames.clean(file.name)
        if (file.isFolder) {
            val folder = target.folder(name)
            ftp.downloadFolder(file.path, folder, operation)
            return folder
        }
        if (!SplitFiles.isPart(file.name) && !hasSheet(file.name)) return ftp.downloadFile(file.path, target, name, operation)
        val parts = ftp.list(RemotePath.folderOf(file.path), operation).filter { !it.isFolder && belongsTo(file.name, it.name) }
        val all = maxOf(1, parts.sumOf { it.size }).toDouble()
        var done = 0L
        for (part in parts) {
            ftp.downloadFile(part.path, target, FileNames.clean(part.name), operation.part(done / all, (done + part.size) / all))
            done += part.size
        }
        return target.find(name) ?: throw UserException(t("{0} could not be read.", file.path))
    }

    private fun download(source: RemoteSource, file: RemoteFile, target: StorageFolder, operation: Operation): StorageEntry {
        val name = FileNames.clean(file.name)
        val files = ArrayList<Pair<RemoteFile, String>>()
        if (file.isFolder) {
            collect(source, file, "$name/", files, 0, operation)
        } else if (SplitFiles.isPart(file.name) || hasSheet(file.name)) {
            source.list(file.parent(), operation).orEmpty().filter { !it.isFolder && belongsTo(file.name, it.name) }.forEach { files += it to FileNames.clean(it.name) }
        }
        if (files.isEmpty() && !file.isFolder) files += file to name

        val total = files.sumOf { it.first.size }
        target.requireSpace(total)
        val writer = FolderWriter(target)
        var copied = 0L
        for ((entry, place) in files) {
            operation.throwIfCancelled()
            val content = source.open(entry, operation) ?: throw UserException(t("{0} could not be read.", entry.path))
            operation.guard(content) {
                val all = maxOf(total, copied + content.length, 1)
                operation.report(copied, all, t("Copying {0}", entry.name))
                writer.write(place) { output ->
                    val buffer = ByteArray(1 shl 18)
                    var left = content.length
                    while (left > 0) {
                        val read = readContent(content.stream, buffer, minOf(buffer.size.toLong(), left).toInt())
                        output.write(buffer, 0, read)
                        left -= read
                        operation.report(copied + content.length - left, all)
                    }
                }
                copied += content.length
            }
        }
        if (file.isFolder) return target.folder(name)
        return target.find(name) ?: throw UserException(t("{0} could not be read.", file.path))
    }

    /** An error of the connection has to be told from one of the own storage. */
    private fun readContent(stream: InputStream, buffer: ByteArray, count: Int): Int = try {
        stream.read(buffer, 0, count).also { if (it <= 0) throw EOFException() }
    } catch (error: IOException) {
        throw UserException(t("The connection to the PS3 was lost."), error)
    }

    private fun collect(source: RemoteSource, folder: RemoteFile, target: String, files: MutableList<Pair<RemoteFile, String>>, depth: Int, operation: Operation) {
        if (depth > 40) return
        for (entry in source.list(folder, operation) ?: throw UserException(t("{0} could not be listed.", folder.path))) {
            val place = target + FileNames.clean(entry.name)
            if (entry.isFolder) collect(source, entry, "$place/", files, depth + 1, operation) else files += entry to place
        }
    }

    companion object {
        private val sheets = setOf(".cue", ".ccd", ".sub", ".mds")

        /** True when a file next to a backup is a part of it. */
        fun belongsTo(backup: String, file: String): Boolean {
            if (backup.equals(file, ignoreCase = true)) return true
            val hasSameName = FileNames.stem(backup).equals(FileNames.stem(file), ignoreCase = true)
            if (SplitFiles.isPart(backup)) return SplitFiles.isPart(file) && hasSameName
            return hasSheet(backup) && FileNames.extension(file) in sheets && hasSameName
        }

        private fun hasSheet(name: String): Boolean = FileNames.extension(name) in setOf(".bin", ".img", ".mdf")
    }
}

/** An open connection to the files of a PS3 or of a network server. */
abstract class RemoteSource : Closeable {
    /** True when any part of a large file is read quickly. */
    open val hasFastFiles: Boolean get() = false

    /** Content of a folder, or null when it does not exist. */
    abstract fun list(folder: RemoteFile, operation: Operation): List<RemoteFile>?

    /** A small file, or null when it does not exist or is too large. */
    abstract fun read(file: RemoteFile, maxSize: Int, operation: Operation): ByteArray?

    /** A whole file to read it from the start to the end, or null when it does not exist. It belongs into [Operation.guard]. */
    abstract fun open(file: RemoteFile, operation: Operation): RemoteContent?

    /** A file of which only the first [maxSize] bytes are needed, or null when it does not exist. */
    abstract fun openStart(file: RemoteFile, maxSize: Int, operation: Operation): RandomSource?

    /** Size of all files in a folder, 0 when it is not known. */
    open fun sizeOf(folder: RemoteFile, operation: Operation): Long = 0
}

/** The drives of the console over FTP. Parts of large files come from webMAN MOD. */
internal class FtpSource(val ftp: ConsoleFtp, private val web: WebManClient) : RemoteSource() {
    override fun list(folder: RemoteFile, operation: Operation): List<RemoteFile> =
        ftp.list(folder.path, operation).map { RemoteFile(it.name, it.path, WebManPath.escape(it.path), it.isFolder, if (it.isFolder) 0 else it.size) }

    override fun read(file: RemoteFile, maxSize: Int, operation: Operation): ByteArray? = if (file.size > maxSize) null else try {
        ftp.read(file.path, operation, maxSize)
    } catch (error: UserException) {
        // The size of a file that was not listed is not known before.
        if ((ftp.find(file.path, operation)?.size ?: 0) > maxSize) null else throw error
    }

    override fun open(file: RemoteFile, operation: Operation): RemoteContent? = web.open(file.webPath, operation)

    override fun openStart(file: RemoteFile, maxSize: Int, operation: Operation): RandomSource? = web.openStart(file.webPath, maxSize, operation)

    override fun sizeOf(folder: RemoteFile, operation: Operation): Long = ftp.listTree(folder.path, operation).sumOf { if (it.isFolder) 0 else it.size }

    override fun close() = ftp.close()
}

/** Drives and network folders over the web server of webMAN MOD. */
internal class WebSource(private val web: WebManClient) : RemoteSource() {
    override fun list(folder: RemoteFile, operation: Operation): List<RemoteFile>? =
        web.list(folder.webPath, operation)?.map { RemoteFile(it.name, "${folder.path.trimEnd('/')}/${it.name}", it.path, it.isFolder, it.size) }

    override fun read(file: RemoteFile, maxSize: Int, operation: Operation): ByteArray? = web.get(file.webPath, maxSize, operation)

    override fun open(file: RemoteFile, operation: Operation): RemoteContent? = web.open(file.webPath, operation)

    override fun openStart(file: RemoteFile, maxSize: Int, operation: Operation): RandomSource? = web.openStart(file.webPath, maxSize, operation)

    override fun close() {}
}

/** The files of a ps3netsrv server, read directly from it. */
internal class NetIsoSource private constructor(private val client: NetIsoClient, private val mountPoint: String) : RemoteSource() {
    override val hasFastFiles: Boolean get() = true

    override fun list(folder: RemoteFile, operation: Operation): List<RemoteFile>? = operation.watch(client) {
        client.list(folder.serverPath.ifEmpty { "/".toByteArray() })?.map { RemoteFile(it.name, "${folder.path}/${it.name}", "/$mountPoint${WebManPath.escape(it.path)}", it.isFolder, it.size, it.path) }
    }

    private fun ByteArray.ifEmpty(other: () -> ByteArray) = if (isEmpty()) other() else this

    override fun read(file: RemoteFile, maxSize: Int, operation: Operation): ByteArray? = operation.watch(client) { client.readFile(file.serverPath, maxSize) }

    /** Cancelling closes the connection to the server, because the file has none of its own. */
    override fun open(file: RemoteFile, operation: Operation): RemoteContent? = operation.watch(client) {
        client.open(file.serverPath)?.let { source ->
            // The server joins the parts of a split file when the first one is opened. Whoever copies all parts needs only this one here.
            val length = if (SplitFiles.isPart(file.name) && file.size > 0) minOf(file.size, source.size) else source.size
            RemoteContent(length, SourceStream(source, 0, length), source)
        }
    }

    override fun openStart(file: RemoteFile, maxSize: Int, operation: Operation): RandomSource? = operation.watch(client) { client.open(file.serverPath) }

    override fun sizeOf(folder: RemoteFile, operation: Operation): Long = operation.watch(client) { client.sizeOfFolder(folder.serverPath) }

    override fun close() = client.close()

    companion object {
        /** Null when the server cannot be reached from this device or does not accept it. */
        fun open(server: WebManServer, operation: Operation): NetIsoSource? {
            val client = try {
                NetIsoClient.connect(server.host, server.port, operation)
            } catch (_: UserException) {
                return null
            }
            return try {
                operation.watch(client) { it.list("/") }
                NetIsoSource(client, server.name)
            } catch (error: Exception) {
                client.close()
                // The list of the console is used then.
                if (error is UserException) null else throw error
            }
        }
    }
}
