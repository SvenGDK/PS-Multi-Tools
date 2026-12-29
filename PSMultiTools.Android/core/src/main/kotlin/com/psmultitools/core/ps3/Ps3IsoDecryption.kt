package com.psmultitools.core.ps3

import com.psmultitools.core.discs.Neighbours
import com.psmultitools.core.discs.OrderedWork
import com.psmultitools.core.discs.openJoined
import com.psmultitools.core.discs.wouldReplace
import com.psmultitools.core.io.AesEcb
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.parseHex
import com.psmultitools.core.io.putI32be
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.readFully
import com.psmultitools.core.io.requireSpace
import com.psmultitools.core.io.u32be
import com.psmultitools.core.io.write
import com.psmultitools.core.text.t
import java.util.concurrent.ConcurrentLinkedQueue

/**
 * Decrypts disc images with the key of the disc. The first sector lists the regions that are not encrypted.
 * All sectors between them are encrypted one by one with AES-CBC, and the number of the sector is the start value.
 */
object Ps3IsoDecryption {
    private const val SECTOR_SIZE = Ps3Iso.SECTOR_SIZE
    private const val PIECE_SIZE = 1 shl 20

    /** Suggested name for the result: "Game.iso" becomes "Game_decrypted.iso". */
    fun suggestName(name: String): String = FileNames.stem(SplitFiles.joinedName(name)) + "_decrypted.iso"

    /**
     * Stops when an image does not have to or cannot be decrypted.
     * @param near The files next to it. Only a split image needs them.
     * @return Title ID of the game, or "".
     */
    fun check(iso: StorageFile, near: Neighbours = Neighbours.None): String = Ps3Iso.open(iso, near).use { image ->
        if (!image.isPs3) throw UserException(t("{0} is not a PS3 disc image. It has no folder PS3_GAME.", iso.name))
        if (image.isEncrypted == false) throw UserException(t("{0} is already decrypted.", iso.name))
        if (!image.isComplete) throw UserException(t("{0} is incomplete: {1} of {2}.", iso.name, ByteSize.format(image.data.size), ByteSize.format(image.expectedSize)))
        image.readSfo()?.text("TITLE_ID").orEmpty()
    }

    /** True when the game files can be read with the key, false for a wrong key. Null when the disc has no program that shows it. */
    fun isRightKey(iso: StorageFile, near: Neighbours, key: String): Boolean? = SplitFiles.partsOf(iso, near).openJoined().use { isRightKey(it, iso.name, bytesOf(key)) }

    /**
     * Writes the decrypted image as one file. The original stays.
     * @param near The files next to the image. Only a split image needs them.
     * @param key 32 hex characters.
     * @param name Name of the new file. An existing file is replaced when everything worked.
     */
    fun decrypt(iso: StorageFile, near: Neighbours, key: String, folder: StorageFolder, name: String, operation: Operation): StorageFile {
        check(iso, near)
        val parts = SplitFiles.partsOf(iso, near)
        if (folder.wouldReplace(name, parts)) throw UserException(t("The new files would have the same names as the source files. Choose another name or folder."))
        val bytes = bytesOf(key)
        return parts.openJoined().use { source ->
            // A wrong key gives a file without any error, so it is tried before the image is written.
            if (isRightKey(source, iso.name, bytes) == false) throw UserException(t("The key does not belong to this image. The game files are still not readable after decrypting them."))
            folder.requireSpace(source.size)
            operation.report(0, source.size, t("Decrypting {0}", iso.name))
            folder.write(name) { output -> decryptAll(source, bytes, operation) { data, count -> output.write(data, 0, count) } }
        }
    }

    private fun isRightKey(source: RandomSource, name: String, key: ByteArray): Boolean? = Ps3Iso.open(name, DecryptedSource(source, key)).isEncrypted?.not()

    private fun decryptAll(source: RandomSource, key: ByteArray, operation: Operation, write: (ByteArray, Int) -> Unit) {
        val regions = PlainRegions.read(source)
        val decrypters = ConcurrentLinkedQueue<SectorDecrypter>()
        var next = 0L
        var done = 0L
        OrderedWork.process(
            operation,
            create = { Piece(ByteArray(PIECE_SIZE), ByteArray(PIECE_SIZE)) },
            read = { piece ->
                piece.position = next
                piece.count = minOf(PIECE_SIZE.toLong(), source.size - next).toInt()
                if (piece.count > 0) source.readFully(next, piece.data, 0, piece.count)
                next += piece.count
                piece.count > 0
            },
            work = { piece ->
                val decrypter = decrypters.poll() ?: SectorDecrypter(key, regions)
                decrypter.process(piece.position / SECTOR_SIZE, piece.data, piece.result, piece.count)
                decrypters += decrypter
            },
            write = { piece ->
                write(piece.result, piece.count)
                done += piece.count
                operation.report(done, source.size)
            },
        )
    }

    private fun bytesOf(key: String): ByteArray = parseHex(DiscKeys.fromInput(key))!!

    private class Piece(val data: ByteArray, val result: ByteArray) {
        var position = 0L
        var count = 0
    }

    /** The regions of a disc that are not encrypted: the file system, the files that are the same on all discs and the update. */
    private class PlainRegions(private val firsts: LongArray, private val lasts: LongArray) {
        /** Number of sectors from this one on that are all encrypted or all plain, at most [most]. Encrypted ones count negative. */
        fun runFrom(sector: Long, most: Int): Int {
            for (i in firsts.indices) {
                if (sector > lasts[i]) continue
                if (sector >= firsts[i]) return minOf(most.toLong(), lasts[i] - sector + 1).toInt()
                // Only the space between two plain regions is encrypted.
                val count = minOf(most.toLong(), firsts[i] - sector).toInt()
                return if (i == 0) count else -count
            }
            return most
        }

        companion object {
            private const val MAX_REGIONS = (SECTOR_SIZE - 8) / 8

            fun read(source: RandomSource): PlainRegions {
                val head = source.readAt(0, SECTOR_SIZE)
                val count = head.u32be(0)
                if (count !in 1..MAX_REGIONS) throw damaged()
                val firsts = LongArray(count.toInt()) { head.u32be(8 + 8 * it) }
                val lasts = LongArray(count.toInt()) { head.u32be(12 + 8 * it) }
                if (firsts.indices.any { lasts[it] < firsts[it] || (it > 0 && firsts[it] <= lasts[it - 1]) }) throw damaged()
                return PlainRegions(firsts, lasts)
            }

            private fun damaged() = UserException(t("The image has no list of encrypted regions. It is not a complete copy of a PS3 disc."))
        }
    }

    /** Decrypts complete sectors on one thread. */
    private class SectorDecrypter(key: ByteArray, private val regions: PlainRegions) {
        private val cipher = AesEcb(key, decrypt = true)
        private val number = ByteArray(4)

        /** The number of bytes is a multiple of the sector size, except at the end of a damaged file. The rest there stays as it is. */
        fun process(firstSector: Long, source: ByteArray, target: ByteArray, count: Int) {
            val sectors = count / SECTOR_SIZE
            var done = 0
            while (done < sectors) {
                val run = regions.runFrom(firstSector + done, sectors - done)
                val length = Math.abs(run)
                if (run > 0) source.copyInto(target, done * SECTOR_SIZE, done * SECTOR_SIZE, (done + length) * SECTOR_SIZE) else decrypt(firstSector + done, source, target, done * SECTOR_SIZE, length)
                done += length
            }
            source.copyInto(target, sectors * SECTOR_SIZE, sectors * SECTOR_SIZE, count)
        }

        /** Decrypts all blocks at once and combines each with the encrypted block before it. This is CBC, but without a new start of the cipher for every sector. */
        private fun decrypt(firstSector: Long, source: ByteArray, target: ByteArray, start: Int, sectors: Int) {
            cipher.process(source, start, sectors * SECTOR_SIZE, target, start)
            for (i in 0 until sectors) {
                val sector = start + i * SECTOR_SIZE
                if (isEmpty(source, sector)) {
                    target.fill(0, sector, sector + SECTOR_SIZE)
                    continue
                }
                for (at in sector + 16 until sector + SECTOR_SIZE) target[at] = (target[at].toInt() xor source[at - 16].toInt()).toByte()
                // The start value has the number of the sector in its last four bytes.
                number.putI32be(0, (firstSector + i).toInt())
                for (at in 0 until 4) target[sector + 12 + at] = (target[sector + 12 + at].toInt() xor number[at].toInt()).toByte()
            }
        }

        /** Sectors that contain only zeros were never written, so they are not encrypted. */
        private fun isEmpty(data: ByteArray, start: Int): Boolean {
            for (i in start until start + SECTOR_SIZE) if (data[i] != 0.toByte()) return false
            return true
        }
    }

    /** An encrypted image that is decrypted while it is read. */
    private class DecryptedSource(private val source: RandomSource, key: ByteArray) : RandomSource {
        private val decrypter = SectorDecrypter(key, PlainRegions.read(source))

        override val size: Long get() = source.size

        @Synchronized
        override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
            if (position >= size) return -1
            val first = position / SECTOR_SIZE
            val inside = (position % SECTOR_SIZE).toInt()
            val part = minOf(count.toLong(), size - position, PIECE_SIZE.toLong() - inside).toInt()
            val data = source.readAt(first * SECTOR_SIZE, minOf((inside + part + SECTOR_SIZE - 1L) / SECTOR_SIZE * SECTOR_SIZE, size - first * SECTOR_SIZE).toInt())
            val plain = ByteArray(data.size)
            decrypter.process(first, data, plain, data.size)
            plain.copyInto(buffer, offset, inside, inside + part)
            return part
        }
    }
}
