// Based on LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GPL-3.0
//
// The parts of a package and the way to its files:
//
//   first block     places of the other parts
//   outer image     has pfs_image.dat and its block table. It is encrypted, except in fake-signed packages.
//   pfs_image.dat   the inner image with the files of the application
//   container       param.json, pictures, trophies and other system files
//
// pfs_image.dat can have three forms. In the first one, which the publishing tools and LibProsperoPkg write, the packed files
// follow each other, and naps_pkg_layout.dat has their places. The others are a complete image as it is, or in a PFSC container.
package com.psmultitools.core.extract

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.i32le
import com.psmultitools.core.io.readFully
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import java.io.Closeable
import java.io.EOFException

/**
 * The files of a PS5 package, ready to be read.
 * @property open Gives the content of a file of the [tree].
 */
internal class Ps5Files(val tree: PfsImage, val open: (PfsFile) -> RandomSource, private val container: RandomSource?) : Closeable {
    override fun close() {
        container?.close()
    }
}

/** Finds the image with the files of a package and opens it. */
internal class Ps5ImageOpener(private val source: RandomSource, private val container: Ps5Container, private val passcode: String, private val operation: Operation) {
    private class Layer(val image: RandomSource, val tree: PfsImage) {
        /** The path of the file can have more folders in front of the name. */
        fun find(name: String): PfsFile? = tree.file(name) ?: tree.files.firstOrNull { it.name.equals(name, ignoreCase = true) }
    }

    private val works = Pool { KrakenWork() }
    private val place = container.image!!
    private val stored: RandomSource

    /** Key number 1 of the package, when it was needed for the outer image. */
    private var key: ByteArray? = null

    init {
        // When the place in the first block is wrong, the image is everything behind this block.
        val offset = place.offset.takeIf { it > 0 && it < source.size } ?: BLOCK_SIZE
        val available = source.size - offset
        if (place.size > available) throw UserException(t(mark("LibProsperoPkg", "The package is incomplete. {0} bytes of its image are missing."), Texts.number(place.size - available)))
        stored = ImageRange(source, offset, place.size.takeIf { it > 0 } ?: available)
    }

    fun open(): Ps5Files = openInner(openOuter())

    // ---- Outer image ----

    private fun openOuter(): Layer {
        // An image with its superblock behind the files starts with a file, which can look like a superblock.
        val superblock = findSuperblock()
        val seed = if (superblock > 0) orNull { PfsSuperblock.read(stored, superblock, PfsSuperblock.PS5).seed } else null
        if (seed.contentEquals(PLAIN_SEED)) {
            operation.log(t(mark("LibProsperoPkg", "Opening the image. It is not encrypted (fake-signed package).")))
            return openFilesFirst(superblock, null) ?: throw DamagedImageException(t(mark("LibProsperoPkg", "The file system of the package is damaged.")))
        }
        val first = if (seed == null) orNull { PfsSuperblock.read(stored, 0, PfsSuperblock.PS5) } else null
        if (first != null && !first.isEncrypted) {
            operation.log(t(mark("LibProsperoPkg", "Opening the image. It is not encrypted.")))
            return Layer(stored, PfsImage.read(stored, first, operation))
        }

        operation.log(t(mark("LibProsperoPkg", "Opening the image. It is encrypted.")))
        val contentId = container.contentId
        if (contentId.isEmpty()) throw UserException(t(mark("LibProsperoPkg", "The package has no content ID. It is needed together with the passcode.")))
        if (contentId.length != PackageKeys.CONTENT_ID_LENGTH) throw UserException(t("The content ID {0} has {1} instead of 36 characters.", contentId, contentId.length))
        // Older packages use SHA-256 and make the keys of the image in a simpler way.
        for (hash in listOf(PackageKeys.SHA3, PackageKeys.SHA256)) {
            val candidate = PackageKeys.fromPasscode(contentId, passcode, PackageKeys.IMAGE, hash)
            for (isNew in listOf(true, false)) {
                operation.throwIfCancelled()
                val layer = if (seed != null) openFilesFirst(superblock, PackageKeys.ofImage(candidate, seed, isNew)) else first?.let { openSuperblockFirst(it, candidate, isNew) }
                if (layer != null) {
                    key = candidate
                    return layer
                }
            }
        }
        throw UserException(t(mark("LibProsperoPkg", "The passcode or the key is wrong.")))
    }

    /** The place in the image, or 0 when the image starts with its superblock. The publishing tools write it behind the files. */
    private fun findSuperblock(): Long {
        val inside = place.superblock - (place.offset.takeIf { it > 0 && it < source.size } ?: BLOCK_SIZE)
        return if (inside > 0 && inside < stored.size && inside % BLOCK_SIZE == 0L && stored.size % BLOCK_SIZE == 0L) inside else 0
    }

    private fun openFilesFirst(superblock: Long, keys: Pair<ByteArray, ByteArray>?): Layer? = orNull {
        val image = OuterImage(stored, stored.size, superblock / BLOCK_SIZE, keys, findDigests(superblock))
        val layer = Layer(image, PfsImage.read(image, PfsSuperblock.read(image, superblock, PfsSuperblock.PS5), operation, superblock, PfsLayout.FirstBlock))
        layer.find(IMAGE_NAME)?.let { image.innerBlocks = it.start / BLOCK_SIZE until (it.start + it.size + BLOCK_SIZE - 1) / BLOCK_SIZE }
        layer.takeIf { it.tree.files.isNotEmpty() }
    }

    /** A wrong key gives noise instead of nodes, so the file system cannot be opened with it. */
    private fun openSuperblockFirst(superblock: PfsSuperblock, key: ByteArray, isNew: Boolean): Layer? = orNull {
        val image = decrypt(stored, superblock, key, isNew)
        Layer(image, PfsImage.read(image, superblock, operation)).takeIf { it.tree.files.isNotEmpty() }
    }

    private fun decrypt(image: RandomSource, superblock: PfsSuperblock, key: ByteArray, isNew: Boolean): RandomSource {
        val (dataKey, tweakKey) = PackageKeys.ofImage(key, superblock.seed, isNew)
        return EncryptedImage(image, dataKey, tweakKey, superblock.blockSize / EncryptedImage.SECTOR_SIZE)
    }

    /** The digests of all blocks. They are only used when the one of the superblock is right, because packages of other tools can have different ones. */
    private fun findDigests(superblock: Long): RandomSource? {
        val entry = container.find(DIGESTS)
        if (container.isNeighbour || entry == null || entry.isEncrypted || entry.size != stored.size / BLOCK_SIZE * Sha3.SIZE) return null
        val digests = ImageRange(source, entry.offset, entry.size)
        return orNull {
            val block = ByteArray(BLOCK_SIZE.toInt())
            val digest = ByteArray(Sha3.SIZE)
            stored.readFully(superblock, block)
            digests.readFully(superblock / BLOCK_SIZE * Sha3.SIZE, digest)
            digests.takeIf { OuterImage.isDigest(Sha3.of(block), digest, 0) }
        }
    }

    // ---- Inner image ----

    private fun openInner(outer: Layer): Ps5Files {
        val file = outer.find(IMAGE_NAME) ?: return Ps5Files(outer.tree, { openFile(it, outer.image) }, null)
        val stored = file.open(outer.image)
        var content: RandomSource? = null
        try {
            val table = outer.find(BlockTable.FILE_NAME)
            if (table != null) {
                operation.log(t(mark("LibProsperoPkg", "Reading the files with {0}."), BlockTable.FILE_NAME))
                val inner = InnerImage(stored, BlockTable.read(table.open(outer.image)), works, operation)
                return Ps5Files(inner.tree, inner::open, null)
            }

            // The first versions of LibProsperoPkg did not mark a Kraken container in its node, so the content counts.
            val head = stored.readUpTo(0, 16)
            val isPacked = head.size == 16 && head.i32le(0) == ZlibImage.MAGIC
            operation.log(if (isPacked) t(mark("LibProsperoPkg", "Opening the inner image (in a PFSC container).")) else t(mark("LibProsperoPkg", "Opening the inner image (not packed).")))
            if (isPacked) {
                // Both containers have the same magic. The version is 0 for zlib and 2 or 3 for Kraken.
                content = if (KrakenImage.isContainer(head)) KrakenImage.open(file.open(outer.image, file.plainSize.takeIf { it > 0 } ?: file.size), works) else ZlibImage.openPs5(stored)
            }

            // This image has a superblock of its own. It tells whether the image is encrypted, too.
            val packed = content ?: stored
            val superblock = PfsSuperblock.read(packed, 0, PfsSuperblock.PS5)
            val image = if (superblock.isEncrypted) {
                decrypt(packed, superblock, key ?: throw DamagedImageException(t(mark("LibProsperoPkg", "The package is encrypted. Its passcode or its image key is needed."))), isNew = false)
            } else {
                packed
            }
            return Ps5Files(PfsImage.read(image, superblock, operation), { openFile(it, image) }, content)
        } catch (error: Exception) {
            content?.close()
            if (!isDamage(error)) throw error
            val reason = if (error is DamagedImageException || error is EOFException) describe(error) else t(mark("LibProsperoPkg", "The file system of the package is damaged."))
            throw DamagedImageException(t(mark("LibProsperoPkg", "The inner image of the package cannot be opened. {0}"), reason), error)
        }
    }

    /** The content of a file. Some files are compressed on their own. Files of the outer image can have the mark without being compressed. */
    private fun openFile(file: PfsFile, image: RandomSource): RandomSource {
        val stored = file.open(image)
        val head = if (file.isCompressed && file.size >= KrakenImage.SMALLEST) stored.readUpTo(0, 6) else return stored
        if (head.i32le(0) != ZlibImage.MAGIC) return stored
        val content = if (KrakenImage.isContainer(head)) KrakenImage.open(stored, works) else ZlibImage.openPs5(stored)
        return object : RandomSource by ImageRange(content, 0, file.plainSize) {
            override fun close() = content.close()
        }
    }

    /** Runs a block that tries something. Returns null when the data is damaged or the key is wrong. */
    private inline fun <T> orNull(block: () -> T?): T? = try {
        block()
    } catch (error: Exception) {
        if (!isDamage(error)) throw error
        null
    }

    private companion object {
        const val BLOCK_SIZE = OuterImage.BLOCK_SIZE.toLong()
        const val IMAGE_NAME = "pfs_image.dat"

        /** Number of the entry with the digests of the image. */
        const val DIGESTS = 0x40AL

        /** Fake-signed packages have this text in place of the seed. */
        val PLAIN_SEED = "PPRPLAIN-NOAUTH!".toByteArray()
    }
}
