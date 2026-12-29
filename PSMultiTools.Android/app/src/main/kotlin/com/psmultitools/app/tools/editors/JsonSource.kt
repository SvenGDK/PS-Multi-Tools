package com.psmultitools.app.tools.editors

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.fileAt
import com.psmultitools.core.io.readAll
import com.psmultitools.core.io.write
import com.psmultitools.core.net.ConsoleFtp
import com.psmultitools.core.net.FtpAddress
import com.psmultitools.core.net.RemotePath
import com.psmultitools.core.packages.Ps5Package
import com.psmultitools.core.text.t
import java.io.FileNotFoundException

/** Where a JSON file comes from and where it is saved. */
internal sealed class JsonSource(val name: String, val place: String) {
    /** True for files inside of packages, which can only be saved somewhere else. */
    open val isReadOnly: Boolean get() = false

    /** Null when the file does not exist any more. */
    abstract fun read(operation: Operation): ByteArray?

    abstract fun write(data: ByteArray, operation: Operation)
}

/** A file on this device. */
internal class LocalSource(val file: StorageFile) : JsonSource(file.name, file.location) {
    override fun read(operation: Operation): ByteArray? = try {
        file.open().use { it.readAll(MAX_SIZE) }
    } catch (_: FileNotFoundException) {
        null
    }

    override fun write(data: ByteArray, operation: Operation) = file.replace(data)
}

/** The file of a backup that has none yet. Saving puts it in its place. */
internal class BackupSource(val folder: StorageFolder, private val path: String) : JsonSource(path.substringAfterLast('/'), "${folder.location}/$path") {
    override fun read(operation: Operation): ByteArray? = folder.fileAt(path)?.let { LocalSource(it).read(operation) }

    override fun write(data: ByteArray, operation: Operation) {
        path.split('/').dropLast(1).fold(folder) { place, name -> place.folder(name) }.write(name, data)
    }
}

/** A file on the console. When the settings change while the file is open, it still belongs to the same console. */
internal class ConsoleSource(private val address: FtpAddress, val path: String) : JsonSource(RemotePath.nameOf(path), "${address.host}: $path") {
    override fun read(operation: Operation): ByteArray? = ConsoleFtp.connectToAny(address, operation).use { it.read(path, operation, MAX_SIZE) }

    override fun write(data: ByteArray, operation: Operation) = ConsoleFtp.connectToAny(address, operation).use { it.write(path, data, operation) }
}

/** The param.json of a package. */
internal class PackageSource(private val file: StorageFile) : JsonSource("param.json", file.location) {
    override val isReadOnly: Boolean get() = true

    override fun read(operation: Operation): ByteArray =
        Ps5Package.open(file).use { it.paramJson }?.toByteArray() ?: throw UserException(t("{0} contains no readable param.json.", file.name))

    override fun write(data: ByteArray, operation: Operation) = throw UserException(t("Files inside of a package cannot be changed."))
}

private const val MAX_SIZE = 16 shl 20
