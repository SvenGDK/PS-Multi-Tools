// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.packages

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.readFully
import com.psmultitools.core.io.slice
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import java.io.IOException
import java.util.stream.IntStream
import java.util.zip.CRC32

/**
 * Compares a package with its own checksums to find damaged downloads and copies. They are at these places:
 *
 * - header of the container: 0x140 hash of entry 1, 0x160 hash of all entries together, 0x440 hash of the superblock, 0x460 hash of the first block,
 *   0xFE0 hash of the header itself
 * - entry 1: a hash for every entry
 * - imagedigs.dat: a hash for every 64 KiB of the image before it was encrypted, stored backwards
 * - installation data: playgo-chunk.crc has a CRC-32C for every 64 KiB in front of the installation data
 *
 * All hashes are SHA3-256. Packages of the store have no installation data and an encrypted image, so nothing in them tells whether the image is right.
 */
internal class Ps5PackageChecksums(private val source: RandomSource, private val container: Ps5Container) {
    private val containerHeader = container.header!!
    private val header = source.part(container.offset, HEADER_HASH + Sha3.SIZE.toLong())

    /** One checksum for every 64 KiB in front of the installation data, or null when they are missing or damaged. */
    private var checksums: IntArray? = null

    /** The container of the package has to be complete. */
    fun check(operation: Operation): List<CheckLine> {
        val lines = mutableListOf(checkContainer(operation))
        if (container.type == Ps5PackageType.Debug && container.length > container.end) lines += checkInstallationData(operation)
        if (container.first != null) {
            // The first block has the place of the image.
            val first = checkFirstBlock()
            lines += first
            if (first.state == CheckState.Right) lines += checkImage(container.first, operation)
        }
        operation.report(container.length, container.length)
        return lines
    }

    private fun checkContainer(operation: Operation): CheckLine {
        val name = t(mark("LibProsperoPkg", "Entries of the container"))
        if (!matches(Sha3.hash(header, 0, HEADER_HASH), HEADER_HASH)) return wrong(name, t(mark("LibProsperoPkg", "The header of the container is damaged.")))
        if (matches(hashOf(container.offset + containerHeader.bodyOffset, containerHeader.bodySize, operation), BODY_HASH)) {
            return right(name, t(mark("LibProsperoPkg", "All {0} entries are right."), container.entries.size))
        }

        val list = container.find(EntryNames.DIGESTS)
        val hashes = list?.let { source.part(container.offset + it.dataOffset, it.storedSize) }
        if (hashes == null || !matches(Sha3.hash(hashes), HASH_LIST_HASH) || hashes.size < container.entries.size * Sha3.SIZE) {
            return wrong(name, t(mark("LibProsperoPkg", "The list of the hashes is damaged.")))
        }
        // Encrypted entries are filled up to whole blocks of 16 bytes, and their hash covers all of them.
        val damaged = container.entries.filterIndexed { i, entry ->
            entry !== list && !hashes.hasHash(i, hashOf(container.offset + entry.dataOffset, entry.storedSize, operation))
        }
        if (damaged.isEmpty()) return wrong(name, t(mark("LibProsperoPkg", "There is damaged data between the entries.")))
        return wrong(name, t(mark("LibProsperoPkg", "Damaged: {0}."), Texts.listOf(damaged.map { it.name ?: EntryNames.ofPs5(it.id) ?: "0x${it.id.toString(16).uppercase()}" })))
    }

    /** Some packages have another hash in the header, but the right checksum in the installation data. */
    private fun checkFirstBlock(): CheckLine {
        val name = t(mark("LibProsperoPkg", "First block"))
        val block = source.part(0, BLOCK.toLong())
        val isRight = matches(Sha3.hash(block), FIRST_BLOCK_HASH) || checksums?.let { it.isNotEmpty() && Crc32C.of(block) == it[0] } == true
        return if (isRight) right(name, t(mark("LibProsperoPkg", "The first 64 KiB of the package are right."))) else wrong(name, t(mark("LibProsperoPkg", "The first 64 KiB of the package are damaged.")))
    }

    /** The archive has a checksum for each of its files. */
    private fun checkInstallationData(operation: Operation): CheckLine {
        val name = t(mark("LibProsperoPkg", "Installation data"))
        try {
            val archive = ZipReader(source.slice(container.end, container.length - container.end))
            val buffer = ByteArray(1 shl 18)
            for (item in archive.items) {
                val crc = CRC32()
                val isList = item.name.substringAfterLast('/') == "playgo-chunk.crc"
                val content = if (isList) archive.read(item) else null
                if (content != null) crc.update(content, 0, content.size) else archive.open(item).use { stream ->
                    var left = item.size
                    while (left > 0) {
                        operation.throwIfCancelled()
                        val count = stream.read(buffer, 0, minOf(left, buffer.size.toLong()).toInt())
                        if (count < 0) throw incomplete()
                        crc.update(buffer, 0, count)
                        left -= count
                    }
                }
                if (crc.value != item.crc) return wrong(name, t(mark("LibProsperoPkg", "{0} is damaged."), item.name))
                if (content != null) checksums = Ps5ChunkChecksums.parse(content)
            }
            return right(name, t(mark("LibProsperoPkg", "All {0} files are right."), archive.items.size))
        } catch (_: UserException) {
            return wrong(name, t(mark("LibProsperoPkg", "The data behind the container is damaged or not complete.")))
        } catch (_: IOException) {
            return wrong(name, t(mark("LibProsperoPkg", "The data behind the container is damaged or not complete.")))
        }
    }

    /** A block is right when one of the lists has its checksum. */
    private fun checkImage(block: Ps5FirstBlock, operation: Operation): CheckLine {
        val name = t(mark("LibProsperoPkg", "Data of the image"))
        val end = container.offset / BLOCK
        val first = (block.imageOffset / BLOCK).coerceIn(0, end)
        val count = (end - first).toInt()
        var digests = readDigests(count)
        var crcs = checksums?.takeIf { it.size >= end }

        // Other tools can write lists that do not fit. The one of the superblock tells, because the header has its hash, too.
        val superblock = block.superblockOffset / BLOCK - first
        if (superblock in 0 until count) {
            val known = source.part((first + superblock) * BLOCK, BLOCK.toLong())
            if (matches(Sha3.hash(known), SUPERBLOCK_HASH)) {
                if (crcs != null && Crc32C.of(known) != crcs[(first + superblock).toInt()]) crcs = null
                if (digests != null && !hasDigest(known, 0, digests, superblock.toInt())) digests = null
            }
        }
        if (crcs == null && digests == null) {
            val text = if (block.isOfficial) t(mark("LibProsperoPkg", "The image is encrypted for the store. Only a console can check it."))
            else t(mark("LibProsperoPkg", "The package has no checksums for its image."))
            return CheckLine(CheckState.Unknown, name, text)
        }

        val data = ByteArray(BLOCKS_AT_ONCE * BLOCK)
        val isRight = BooleanArray(BLOCKS_AT_ONCE)
        var damaged = 0
        var firstDamaged = 0L
        for (start in 0 until count step BLOCKS_AT_ONCE) {
            val size = minOf(BLOCKS_AT_ONCE, count - start)
            source.readFully((first + start) * BLOCK, data, 0, size * BLOCK)
            IntStream.range(0, size).parallel().forEach { i ->
                isRight[i] = (crcs != null && Crc32C.of(data, i * BLOCK, BLOCK) == crcs[(first + start + i).toInt()]) || (digests != null && hasDigest(data, i * BLOCK, digests, start + i))
            }
            for (i in 0 until size) if (!isRight[i] && damaged++ == 0) firstDamaged = (first + start + i) * BLOCK
            operation.report((first + start + size) * BLOCK, container.length)
        }
        if (damaged == 0) return right(name, t(mark("LibProsperoPkg", "All {0} blocks are right."), Texts.number(count.toLong())))
        return wrong(
            name,
            t(
                mark("LibProsperoPkg", "{0} of {1} blocks are damaged. The first one is at 0x{2}."),
                Texts.number(damaged.toLong()), Texts.number(count.toLong()), firstDamaged.toString(16).uppercase(),
            ),
        )
    }

    /** The hashes of all blocks, or null when they cannot be compared because the image is encrypted. */
    private fun readDigests(blocks: Int): ByteArray? {
        val list = container.find(EntryNames.IMAGE_DIGESTS)?.takeIf { container.hasPlainImage && !it.isEncrypted && it.dataSize == blocks.toLong() * Sha3.SIZE } ?: return null
        return source.part(container.offset + list.dataOffset, list.dataSize)
    }

    /** The digests of the image are stored with their last byte first. */
    private fun hasDigest(data: ByteArray, offset: Int, digests: ByteArray, number: Int): Boolean {
        val digest = Sha3.hash(data, offset, BLOCK)
        for (i in digest.indices) if (digests[number * Sha3.SIZE + i] != digest[Sha3.SIZE - 1 - i]) return false
        return true
    }

    /** Hash of a part of any size. */
    private fun hashOf(position: Long, count: Long, operation: Operation): ByteArray {
        if (position < 0 || count < 0 || position > source.size - count) throw incomplete()
        val hash = Sha3()
        val buffer = ByteArray(minOf(count, 1L shl 20).toInt())
        var done = 0L
        while (done < count) {
            operation.throwIfCancelled()
            val part = minOf(buffer.size.toLong(), count - done).toInt()
            source.readFully(position + done, buffer, 0, part)
            hash.update(buffer, 0, part)
            done += part
        }
        return hash.digest()
    }

    /** Compares a hash with one in the header of the container. */
    private fun matches(hash: ByteArray, place: Int): Boolean = hash.indices.all { header[place + it] == hash[it] }

    private fun ByteArray.hasHash(number: Int, hash: ByteArray): Boolean = hash.indices.all { this[number * Sha3.SIZE + it] == hash[it] }

    private fun right(name: String, text: String) = CheckLine(CheckState.Right, name, text)

    private fun wrong(name: String, text: String) = CheckLine(CheckState.Wrong, name, text)

    private companion object {
        const val BLOCK = Ps5FirstBlock.SIZE
        const val BLOCKS_AT_ONCE = 64
        const val HASH_LIST_HASH = 0x140
        const val BODY_HASH = 0x160
        const val SUPERBLOCK_HASH = 0x440
        const val FIRST_BLOCK_HASH = 0x460
        const val HEADER_HASH = 0xFE0
    }
}
