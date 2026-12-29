package com.psmultitools.core.ps5

import com.psmultitools.core.Outcome
import com.psmultitools.core.OutcomeState
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.FolderWriter
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.TargetStream
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.uniqueName
import com.psmultitools.core.net.ConsoleFtp
import com.psmultitools.core.net.FtpAddress
import com.psmultitools.core.net.RemotePath
import com.psmultitools.core.net.connect
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import java.io.IOException

/** What can be copied from a PS5. */
enum class DumpSource(private val labelText: String, private val helpText: String) {
    GameAndMetadata(mark("Running game with its metadata"), mark("The game has to be open on the PS5. It is found automatically. Trophies, pictures and data of the console are copied into sce_sys.")),
    Game(mark("Running game"), mark("The game has to be open on the PS5. It is found automatically.")),
    Metadata(mark("Only the metadata of the running game"), mark("Trophies, pictures and data that the console keeps for the game, in the folder sce_sys.")),
    Disc(mark("Game disc"), mark("Everything below /mnt/disc.")),
    Folder(mark("Custom folder"), mark("Any folder of the PS5 with all its subfolders.")),
    Programs(mark("Decrypted programs of the running game"), mark("Needs a SELF dumper payload that sends its archive over the network. Saved as self-dump.tar.")),
    Libraries(
        mark("System libraries"),
        mark("All .sprx, .sbin and .self files of /system/common/lib and /system/priv/lib. The ftpsrv payload decrypts them. If the console crashes, start again: complete files are left out."),
    );

    val label: String get() = t(labelText)
    val help: String get() = t(helpText)

    /** True when the user can choose whether files that are complete are left out. */
    val canContinue: Boolean get() = this != Metadata && this != Programs && this != Libraries
}

/**
 * A copy from a PS5 to this device.
 * @property folder Folder on the console for [DumpSource.Folder].
 * @property target The folder that the user has chosen. Null creates a new one below "Dumps" in [output].
 * @property output The folder of the app for results.
 * @property skipsComplete Continues a copy that was interrupted. Files with the same size are not copied again.
 * @property programPort Port of the SELF dumper payload for [DumpSource.Programs].
 */
class DumpJob(
    val source: DumpSource,
    val address: FtpAddress,
    val folder: String = "/data",
    val target: StorageFolder? = null,
    val output: StorageFolder,
    val skipsComplete: Boolean = false,
    val programPort: Int = GameDumper.PROGRAM_PORT,
) {
    /** Question before [run], null when no file can be replaced. */
    fun question(): String? {
        if (target == null || (skipsComplete && source.canContinue) || source == DumpSource.Libraries || target.list().isEmpty()) return null
        return t("{0} already contains files. Files with the same name are replaced.", target.location)
    }

    /** Copies everything. The folder or file with the result is in [Outcome.files]. */
    fun run(operation: Operation): Outcome {
        if (source == DumpSource.Programs) {
            val (file, isComplete) = GameDumper.receivePrograms(address.host, targetFor("Programs"), operation, programPort)
            val size = ByteSize.format(file.size)
            return if (isComplete) Outcome(t("{0} was saved ({1}).", file.name, size), files = listOf(file))
            else Outcome(t("The connection was lost before the archive was complete. The received part was saved as {0} ({1}).", file.name, size), OutcomeState.Warning, listOf(file))
        }
        return ConsoleFtp.connect(address, operation).use { ftp ->
            val to: StorageFolder
            val result = when (source) {
                DumpSource.Game, DumpSource.GameAndMetadata, DumpSource.Metadata -> {
                    val game = GameDumper.findRunningGame(ftp, operation)
                    to = targetFor(game.folder)
                    if (source == DumpSource.Metadata) GameDumper.dumpMetadata(ftp, game, to, operation) else GameDumper.dumpGame(ftp, game, to, source == DumpSource.GameAndMetadata, skipsComplete, operation)
                }
                DumpSource.Disc -> {
                    to = targetFor("Disc")
                    GameDumper.dumpDisc(ftp, to, skipsComplete, operation)
                }
                DumpSource.Folder -> {
                    val remote = RemotePath.clean(folder.trim())
                    to = targetFor(RemotePath.nameOf(remote).ifEmpty { "PS5" })
                    GameDumper.dumpFolder(ftp, remote, to, skipsComplete, operation)
                }
                else -> {
                    to = targetFor("System libraries", isNew = false)
                    SystemLibraries.download(ftp, to, operation)
                }
            }
            result.toOutcome().copy(files = listOf(to))
        }
    }

    /** The chosen folder, or one below "Dumps". */
    private fun targetFor(name: String, isNew: Boolean = true): StorageFolder {
        if (target != null) return target
        val dumps = output.folder("Dumps")
        val clean = FileNames.clean(name)
        return dumps.folder(if (isNew && !(skipsComplete && source.canContinue)) dumps.uniqueName(clean, isFolder = true) else clean)
    }
}

/** The mounted folder of a running game, for example "PPSA01650-app0", and its title ID. */
data class RunningGame(val folder: String, val titleId: String)

/** Copies games, discs and folders from a PS5 over FTP. The console shows a running game decrypted, so the game has to be open. */
object GameDumper {
    const val MOUNT_FOLDER = "/mnt/sandbox/pfsmnt"
    const val DISC_FOLDER = "/mnt/disc"
    const val PROGRAM_PORT = 9023
    private const val ARCHIVE = "self-dump.tar"
    private const val LONGEST_PAUSE = 180_000
    private val trophyId = Regex("NPWR[0-9]{5}_[0-9]{2}")

    fun findRunningGame(ftp: ConsoleFtp, operation: Operation): RunningGame {
        val games = ftp.list(MOUNT_FOLDER, operation).filter { it.isFolder && it.name.endsWith("app0") }.map { it.name }
        if (games.isEmpty()) throw UserException(t("No running game was found. Start the game on the PS5 and leave it open."))
        operation.log(t("Running game: {0}", games[0]))
        if (games.size > 1) operation.log(t("Also mounted: {0}. To dump one of them, enter {1}/{2} as the custom folder.", Texts.listOf(games.drop(1)), MOUNT_FOLDER, games[1]))
        return RunningGame(games[0], games[0].substringBefore('-'))
    }

    /** Copies a running game, and its trophies, pictures and data when [withMetadata] is set. */
    fun dumpGame(ftp: ConsoleFtp, game: RunningGame, target: StorageFolder, withMetadata: Boolean, skipsComplete: Boolean, operation: Operation): DumpResult {
        val part = if (withMetadata) operation.part(0.0, 0.97) else operation
        val result = DumpResult() + ftp.downloadFolder("$MOUNT_FOLDER/${game.folder}", target, part, keepGoing = true, skipComplete = skipsComplete)
        if (!withMetadata) return result
        return try {
            val more = dumpMetadata(ftp, game, target, operation.part(0.97, 1.0))
            DumpResult(result.files + more.files, result.bytes + more.bytes, result.skipped + more.skipped, result.failures + more.failures, result.notes + more.notes)
        } catch (error: UserException) {
            result.withNote(t("The metadata could not be copied. {0}", error.message))
        }
    }

    /** Copies only the data that the console keeps for a game into the folder "sce_sys". */
    fun dumpMetadata(ftp: ConsoleFtp, game: RunningGame, target: StorageFolder, operation: Operation): DumpResult {
        val titleId = game.titleId
        val userFolder = "/user/appmeta/$titleId"
        val systemFolder = "/system_data/priv/appmeta/$titleId"
        val folders = listOf(userFolder, systemFolder).filter { ftp.exists(it, operation) }
        if (folders.isEmpty()) throw UserException(t("The console has no metadata for {0}.", titleId))

        val writer = FolderWriter(target)
        var result = DumpResult()

        // The names with 00 are the ones a package needs. A file of the game itself is not replaced.
        fun save(remote: String, folder: String, name: String, otherName: String) {
            val entry = ftp.find(remote, operation)
            if (entry == null || entry.isFolder) return
            val local = writer.folder("sce_sys/$folder")
            val file = ftp.downloadFile(remote, local, if (local.find(name) == null) name else otherName, operation)
            result = result.copy(files = result.files + 1, bytes = result.bytes + file.size)
        }

        for (id in findTrophyIds(ftp.read("$systemFolder/trophy2/npbind.dat", operation))) {
            operation.log(t("Trophy ID: {0}", id))
            save("/user/np_uds/nobackup/conf/$id/uds.ucp", "uds", "uds00.ucp", "uds.ucp")
            save("/user/trophy2/nobackup/conf/$id/TROPHY.UCP", "trophy2", "trophy00.ucp", "TROPHY.UCP")
        }
        for (folder in folders) result += ftp.downloadFolder(folder, writer.folder("sce_sys"), operation, keepGoing = true)
        return result
    }

    fun dumpDisc(ftp: ConsoleFtp, target: StorageFolder, skipsComplete: Boolean, operation: Operation): DumpResult {
        if (ftp.list(DISC_FOLDER, operation).isEmpty()) throw UserException(t("There is no disc in the drive of the PS5."))
        return DumpResult() + ftp.downloadFolder(DISC_FOLDER, target, operation, keepGoing = true, skipComplete = skipsComplete)
    }

    fun dumpFolder(ftp: ConsoleFtp, remote: String, target: StorageFolder, skipsComplete: Boolean, operation: Operation): DumpResult {
        if (ftp.list(remote, operation).isEmpty()) throw UserException(t("The folder {0} is empty.", remote))
        return DumpResult() + ftp.downloadFolder(remote, target, operation, keepGoing = true, skipComplete = skipsComplete)
    }

    /**
     * Saves the TAR archive that a SELF dumper payload sends. When the connection breaks, the received part is kept under another name.
     * @return The file and whether it is complete.
     */
    fun receivePrograms(host: String, folder: StorageFolder, operation: Operation, port: Int = PROGRAM_PORT): Pair<StorageFile, Boolean> {
        val name = host.trim()
        operation.begin(t("Connecting to {0}:{1}", name, port))
        val socket = try {
            operation.connect(name, port)
        } catch (error: IOException) {
            operation.throwIfCancelled()
            throw UserException(t("No connection to {0}:{1}. Send a SELF dumper payload to the PS5 first.", name, port), error)
        }
        return operation.guard(socket) {
            socket.soTimeout = LONGEST_PAUSE
            // An archive of an earlier dump is only replaced by a complete one.
            folder.create(folder.uniqueName("self-dump (incomplete).tar")).use { pending ->
                operation.begin(t("Waiting for the first data"))
                val input = socket.getInputStream()
                val buffer = ByteArray(1 shl 18)
                var isBroken = false
                var total = 0L
                var lastTotal = 0L
                var lastTime = System.nanoTime()
                TargetStream(pending.target).use { output ->
                    while (true) {
                        val read = try {
                            input.read(buffer)
                        } catch (_: IOException) {
                            operation.throwIfCancelled()
                            isBroken = true
                            break
                        }
                        if (read < 0) break
                        output.write(buffer, 0, read)
                        total += read
                        val now = System.nanoTime()
                        if (now - lastTime < 500_000_000) continue
                        operation.begin(t("{0} received, {1}", ByteSize.format(total), ByteSize.formatSpeed((total - lastTotal) * 1e9 / (now - lastTime))))
                        lastTime = now
                        lastTotal = total
                    }
                }
                if (total == 0L) throw UserException(t("The payload on the PS5 ended the connection without data. Start it again."))
                // A TAR archive ends with two empty blocks, so an archive with this end is complete in any case.
                val isComplete = !isBroken || endsWithZeros(pending.target)
                val file = pending.commit()
                if (!isComplete) return@guard file to false
                folder.find(ARCHIVE)?.delete()
                file.rename(ARCHIVE) as StorageFile to true
            }
        }
    }

    /** The trophy IDs such as NPWR12345_00 in a npbind.dat. */
    internal fun findTrophyIds(data: ByteArray?): List<String> = if (data == null) emptyList() else trophyId.findAll(String(data, Charsets.ISO_8859_1)).map { it.value }.distinct().toList()

    private fun endsWithZeros(file: RandomSource): Boolean = file.size >= 1024 && file.readAt(file.size - 1024, 1024).all { it == 0.toByte() }
}
