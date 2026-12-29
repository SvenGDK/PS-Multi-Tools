// The parts of a package in app.json are read as in LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.packages

import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.JoinedSource
import com.psmultitools.core.io.JsonText
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.copyTo
import com.psmultitools.core.io.fileAt
import com.psmultitools.core.io.list
import com.psmultitools.core.io.quietly
import com.psmultitools.core.io.readAll
import com.psmultitools.core.io.requireSpace
import com.psmultitools.core.io.sha256
import com.psmultitools.core.io.slice
import com.psmultitools.core.io.toHex
import com.psmultitools.core.io.write
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.io.EOFException
import java.io.IOException

/**
 * The list of a disc backup.
 * @property path Its path in the folder that was searched, for example "app/PPSA00000/app.json".
 * @property file The file app.json.
 * @property folder The folder with the list, the parts and the checksums.
 */
class Ps5DiscList(val path: String, val file: StorageFile, val folder: StorageFolder) {
    override fun toString(): String = path
}

/**
 * The copy of a PS5 disc: the parts of a package, the list app.json and the checksums app.crc.
 *
 * The package of a disc ends with its container. The list has the SHA3-256 of the header of this container, which has the hashes of all entries, and the
 * SHA-256 of app.crc. This file has a CRC-32C for every 64 KiB of the package. Only this one finds damage in the files of the app.
 */
class Ps5DiscBackup private constructor(private val manifest: Manifest, private val pieces: List<Piece>, private val checksumsFile: StorageFile?) {
    private class Piece(val file: StorageFile, val size: Long)

    private class ManifestPiece(val disc: Int, val offset: Long, val size: Long, url: String) {
        val path: List<String> = url.split('/', '\\').filter { it.isNotEmpty() }

        /** Some lists have the address that the file came from instead of its name. */
        val name: String = url.substring(url.lastIndexOfAny(charArrayOf('/', '\\')) + 1)
    }

    private class Manifest(val size: Long, val digest: String, val pieces: List<ManifestPiece>, val checksumsHash: String, val checksumsUrl: String)

    /** The parts of the package in their order. */
    val parts: List<StorageFile> = pieces.map { it.file }

    /** Size of the complete package. */
    val size: Long = pieces.sumOf { it.size }

    /** False when app.crc is missing. Then nothing tells whether the parts are right. */
    val hasChecksums: Boolean get() = checksumsFile != null

    /** All parts as one package. Nothing is copied. */
    fun openPackage(): RandomSource {
        val files = mutableListOf<RandomSource>()
        val close = { files.forEach { quietly { it.close() } } }
        try {
            val joined = JoinedSource(pieces.map { piece -> piece.file.open().also { files += it }.slice(0, piece.size) })
            return object : RandomSource by joined {
                override fun close() = close()
            }
        } catch (error: Exception) {
            close()
            throw error
        }
    }

    /** The content ID of the app, "" when it cannot be read. */
    fun readContentId(): String = readContainer { _, container -> container.header?.contentId }.orEmpty()

    /** Compares every part with the checksums. */
    fun check(operation: Operation): CheckReport {
        val lines = mutableListOf<CheckLine>()
        val checksums = readChecksums()
        if (checksums != null) {
            val damaged = pieces.map { mutableListOf<Long>() }
            operation.report(0, size, t("Comparing the checksums"))
            openPackage().use { source ->
                Ps5ChunkChecksums.compare(source, checksums, null, operation) { chunk ->
                    val (piece, place) = locate(chunk)
                    damaged[piece] += place
                }
            }
            parts.forEachIndexed { i, part -> lines += describe(part, damaged[i]) }
        } else {
            lines += CheckLine(CheckState.Unknown, "app.crc", t("The file with the checksums is missing."))
        }
        val isDamaged = lines.any { it.state == CheckState.Wrong }
        // In a damaged package the list cannot be compared.
        if (!isDamaged) {
            lines.add(
                0,
                if (isOwnList()) CheckLine(CheckState.Right, LIST_NAME, t("The list belongs to this package."))
                else CheckLine(CheckState.Wrong, LIST_NAME, if (hasChecksums) t("The list belongs to another package.") else t("The list belongs to another package, or a part is damaged.")),
            )
        }

        for (line in lines) operation.log(Texts.titled(line.name, line.text))
        return when {
            isDamaged -> CheckReport(CheckState.Wrong, t("The backup is damaged."), lines)
            lines[0].state == CheckState.Wrong -> CheckReport(CheckState.Wrong, t("app.json does not match the parts."), lines)
            hasChecksums -> CheckReport(CheckState.Right, t("The backup is complete and undamaged."), lines)
            else -> CheckReport(CheckState.Warning, t("All parts are there. Without app.crc there is no way to tell whether they are undamaged."), lines)
        }
    }

    /** Writes the complete package. With app.crc every part is checked on the way, and a damaged one stops the work. */
    fun join(target: StorageFolder, name: String, operation: Operation): StorageFile {
        val existing = target.find(name)
        if (existing != null && parts.any { it == existing || it.location == existing.location }) {
            throw UserException(t("The new package cannot have the name of a part. Choose another name."))
        }
        target.requireSpace(size)
        for (part in parts) operation.log(Texts.listOf(listOf(part.name, ByteSize.format(part.size))))
        val checksums = readChecksums()
        operation.report(0, size, t("Joining the parts"))
        return openPackage().use { source ->
            target.write(name) { output ->
                if (checksums == null) source.copyTo(output, operation) else Ps5ChunkChecksums.compare(source, checksums, output, operation) { chunk ->
                    val (piece, place) = locate(chunk)
                    throw FormatException(t(mark("LibProsperoPkg", "{0} is damaged at 0x{1}. Copy it from the disc again."), parts[piece].name, place.toString(16).uppercase()))
                }
            }
        }
    }

    private fun describe(part: StorageFile, places: List<Long>): CheckLine {
        if (places.isEmpty()) return CheckLine(CheckState.Right, part.name, t("Undamaged ({0}).", ByteSize.format(part.size)))
        val count = Texts.number(places.size.toLong())
        val first = ByteSize.format(places[0])
        val text = when {
            places.size == 1 && places[0] == 0L -> t("Damaged at the start.")
            places.size == 1 -> t("Damaged after {0}.", first)
            places[0] == 0L -> t(places.size, "Damaged in {0} place. The first one is at the start.", "Damaged in {0} places. The first one is at the start.", count)
            else -> t(places.size, "Damaged in {0} place, the first one after {1}.", "Damaged in {0} places, the first one after {1}.", count, first)
        }
        return CheckLine(CheckState.Wrong, part.name, Texts.sentences(text, t("Copy this file from the disc again.")))
    }

    /** The number of the part with a chunk, and the place of the chunk in this file. */
    private fun locate(chunk: Int): Pair<Int, Long> {
        var place = chunk.toLong() * Ps5ChunkChecksums.CHUNK_SIZE
        var piece = 0
        while (place >= pieces[piece].size) place -= pieces[piece++].size
        return piece to place
    }

    private fun isOwnList(): Boolean = readContainer { source, container ->
        container.header?.let { Sha3.hash(source.part(container.offset, HEADER_SIZE)).toHex() }
    }.equals(manifest.digest, ignoreCase = true)

    /** Null when the container is damaged or missing. */
    private fun readContainer(block: (RandomSource, Ps5Container) -> String?): String? = try {
        openPackage().use { block(it, Ps5Container.read(ReadAheadSource.of(it))) }
    } catch (_: UserException) {
        null
    } catch (_: EOFException) {
        null
    }

    private fun readChecksums(): IntArray? {
        val file = checksumsFile ?: return null
        val data = file.open().use { it.readAll() }
        if (manifest.checksumsHash.isNotEmpty() && !sha256(data).toHex().equals(manifest.checksumsHash, ignoreCase = true)) {
            throw FormatException(t(mark("LibProsperoPkg", "{0} is damaged. Copy it from the disc again."), file.name))
        }
        val checksums = Ps5ChunkChecksums.parse(data)
        val needed = (size + Ps5ChunkChecksums.CHUNK_SIZE - 1) / Ps5ChunkChecksums.CHUNK_SIZE
        if (checksums.size.toLong() != needed) {
            throw FormatException(
                t(
                    mark("LibProsperoPkg", "{0} belongs to another package. It has {1} checksums instead of {2}."),
                    file.name, Texts.number(checksums.size.toLong()), Texts.number(needed),
                ),
            )
        }
        return checksums
    }

    companion object {
        private const val LIST_NAME = "app.json"

        /** The copy of a complete disc has the list in app/PPSA00000. */
        private const val MOST_FOLDERS = 3
        private const val LARGEST_LIST = 1 shl 20
        private const val HEADER_SIZE = 0xFE0L

        /** The lists of all backups in a folder, for example in the copy of a disc. */
        fun find(folder: StorageFolder, operation: Operation? = null): List<Ps5DiscList> {
            val found = mutableListOf<Ps5DiscList>()
            collect(folder, "", 0, found, operation)
            return found.sortedBy { it.path.lowercase() }
        }

        private fun collect(folder: StorageFolder, path: String, depth: Int, found: MutableList<Ps5DiscList>, operation: Operation?) {
            operation?.throwIfCancelled()
            for (entry in folder.list()) {
                if (entry is StorageFolder && depth < MOST_FOLDERS) collect(entry, "$path${entry.name}/", depth + 1, found, operation)
                if (entry is StorageFile && entry.name.equals(LIST_NAME, ignoreCase = true) && isList(entry)) found += Ps5DiscList(path + entry.name, entry, folder)
            }
        }

        /** True for a list with the parts of a package. Other programs have files with this name, too. */
        fun isList(file: StorageFile): Boolean = try {
            file.size <= LARGEST_LIST && readManifest(file).pieces.isNotEmpty()
        } catch (_: UserException) {
            false
        } catch (_: IOException) {
            false
        }

        fun open(list: Ps5DiscList): Ps5DiscBackup = open(list.file, list.folder)

        /**
         * @param list The file app.json.
         * @param folder The folder with the list and the parts.
         */
        fun open(list: StorageFile, folder: StorageFolder): Ps5DiscBackup {
            val manifest = readManifest(list)
            if (manifest.pieces.isEmpty()) throw FormatException(t(mark("LibProsperoPkg", "app.json names no parts.")))

            // The pieces must follow each other without a gap, and every file must have all of its bytes. Otherwise the data behind it would be at the wrong place.
            var offset = 0L
            val pieces = manifest.pieces.sortedBy { it.offset }.map { piece ->
                val file = findFile(folder, piece.path, piece.name) ?: throw missing(piece, manifest)
                val length = file.size
                val size = if (piece.size > 0) piece.size else length
                if (length < size) {
                    throw FormatException(t(mark("LibProsperoPkg", "{0} is not complete. It has {1} of {2} bytes."), piece.name, Texts.number(length), Texts.number(size)))
                }
                if (piece.offset != offset) {
                    throw FormatException(
                        t(
                            mark("LibProsperoPkg", "The parts in app.json do not follow each other. {0} starts at {1} instead of {2}."),
                            piece.name, Texts.number(piece.offset), Texts.number(offset),
                        ),
                    )
                }
                offset += size
                Piece(file, size)
            }
            if (manifest.size > 0 && offset != manifest.size) {
                throw FormatException(
                    t(
                        mark("LibProsperoPkg", "All parts together have {0} bytes, but the package needs {1}. app.json is not complete."),
                        Texts.number(offset), Texts.number(manifest.size),
                    ),
                )
            }
            val checksums = ManifestPiece(0, 0, 0, manifest.checksumsUrl)
            return Ps5DiscBackup(manifest, pieces, findFile(folder, checksums.path, checksums.name))
        }

        /** Finds a file next to app.json. Some copies of a disc have all names in capital letters. */
        private fun findFile(folder: StorageFolder, path: List<String>, name: String): StorageFile? {
            if (name.isEmpty()) return null
            val exact = if (path.any { it == "." || it == ".." }) null else folder.fileAt(path.joinToString("/"))
            return exact ?: if (name == "." || name == "..") null else folder.find(name) as? StorageFile
        }

        private fun missing(piece: ManifestPiece, manifest: Manifest): UserException = when {
            piece.name.isEmpty() -> FormatException(t(mark("LibProsperoPkg", "A part in app.json has no name.")))
            // The first disc has the number 0.
            manifest.pieces.any { it.disc != piece.disc } -> UserException(t(mark("LibProsperoPkg", "{0} is missing. It is on disc {1}."), piece.name, piece.disc + 1))
            else -> UserException(t(mark("LibProsperoPkg", "{0} is missing."), piece.name))
        }

        private fun readManifest(file: StorageFile): Manifest {
            val text = String(file.open().use { it.readAll(LARGEST_LIST) }, Charsets.UTF_8)
            val root = try {
                JsonText.parse(text)
            } catch (error: SerializationException) {
                throw FormatException(t(mark("LibProsperoPkg", "{0} is damaged. {1}"), file.name, error.message.orEmpty().lineSequence().first()), error)
            }
            if (root !is JsonObject) throw FormatException(t(mark("LibProsperoPkg", "app.json has no values.")))
            val pieces = root.list("pieces").filterIsInstance<JsonObject>().map {
                ManifestPiece(it.number("discNumber").toInt(), it.number("fileOffset"), it.number("fileSize"), it.string("url"))
            }
            return Manifest(root.number("originalFileSize"), root.string("packageDigest"), pieces, root.string("playgoChunkCrcHashValue"), root.string("playgoChunkCrcUrl"))
        }

        private fun JsonObject.number(key: String): Long = (this[key] as? JsonPrimitive)?.takeIf { !it.isString }?.content?.toLongOrNull() ?: 0

        private fun JsonObject.string(key: String): String = (this[key] as? JsonPrimitive)?.takeIf { it.isString }?.content.orEmpty()
    }
}
