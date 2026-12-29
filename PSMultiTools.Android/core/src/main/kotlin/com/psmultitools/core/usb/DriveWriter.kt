package com.psmultitools.core.usb

import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.readFully
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import java.io.IOException

/** Writes a disk image to a USB drive and compares the drive with the image afterwards. */
object DriveWriter {
    /** Finds what makes a drive unfit for every image: a hard disk or write protection. Null when nothing does. */
    fun findProblem(drive: UsbDrive): String? = when {
        !drive.isRemovable -> t("{0} is a hard disk or SSD. The app only writes to USB sticks and memory cards.", drive.name)
        drive.isWriteProtected -> ScsiUnit.writeProtected()
        else -> null
    }

    /**
     * Finds everything that speaks against writing an image to a drive. Null when nothing does.
     * @param volume ID of the file system with the image, null when unknown.
     */
    fun findProblem(image: StorageFile, drive: UsbDrive, volume: String? = null): String? {
        findProblem(drive)?.let { return it }
        // Comes before the first look at the file, because Android has already closed the file system.
        if (drive.holds(volume)) return t("{0} is on the drive that would be overwritten. Copy it to another drive first.", image.name)
        val size = try {
            image.size
        } catch (error: Exception) {
            // Not every app tells the size of its files. Only opening them gives it then.
            return if (error is UserException) describe(error) else unreadable(image.name)
        }
        if (size == 0L) return t("{0} is empty.", image.name)
        return if (size > drive.size) t("{0} has {1}, but the drive holds only {2}.", image.name, ByteSize.format(size), ByteSize.format(drive.size)) else null
    }

    /**
     * Writes the image. Directly before, it asks the device again for its drives. The chosen one has to be there without a change.
     * @param drive The drive as the user has confirmed it.
     * @param volume ID of the file system with the image, null when unknown.
     */
    fun write(image: StorageFile, drive: UsbDrive, storage: UsbStorage, operation: Operation, volume: String? = null) {
        operation.begin(t("Checking the drive"))
        val current = storage.drives().find { it.unit == drive.unit } ?: throw UserException(t("The chosen drive is not connected anymore. Nothing was written."))
        if (current != drive) throw UserException(t("A different drive is connected now: {0}. Nothing was written. Choose the drive again.", current.description))
        findProblem(image, drive, volume)?.let { throw UserException(it) }
        val source = try {
            image.open()
        } catch (error: IOException) {
            throw UserException(unreadable(image.name), error)
        }
        val writer = Writer(image.name, source, drive, operation)
        try {
            operation.guard(source) { storage.open(drive).use(writer::run) }
        } catch (error: Exception) {
            throw writer.explain(error)
        }
    }

    private fun unreadable(name: String): String = t("{0} does not exist or cannot be read.", name)

    private class Writer(private val name: String, private val source: RandomSource, private val drive: UsbDrive, private val operation: Operation) {
        private val size = source.size
        private var isChanged = false
        private var isWritten = false

        fun run(target: DriveContent) {
            // The size of a file from another app is only sure when it is open.
            if (size == 0L || size > drive.size) throw UserException(unreadable(name))
            operation.log(t("Image: {0}, {1}", name, ByteSize.format(size)))
            operation.log(if (drive.serial.isEmpty()) Texts.titled(t("USB drive"), drive.description) else t("Drive: {0}, {1}", drive.description, drive.serial))
            val writing = operation.part(0.0, WRITING)
            forEachPiece(target, writing, t("Writing to {0}", drive.name)) { piece, length ->
                isChanged = true
                target.write(piece.position, piece.data, 0, length)
            }
            writing.report(size, size, t("Waiting for the drive"))
            target.flush()
            isWritten = true
            operation.log(t("{0} was written.", ByteSize.format(size)))
            val found = ByteArray(target.pieceSize)
            forEachPiece(target, operation.part(WRITING, 1.0), t("Comparing the drive with the image")) { piece, length ->
                target.readFully(piece.position, found, 0, length)
                val same = sameBytes(piece.data, found, length)
                if (same < length) throw WrongContentException(piece.position + same)
            }
            operation.log(t("The drive has the same content as the image."))
        }

        /** Reads the image in pieces. The last one gets zeros up to a whole block. */
        private fun forEachPiece(target: DriveContent, progress: Operation, label: String, action: (ReadAhead.Piece, Int) -> Unit) = ReadAhead(source, target.pieceSize).use { pieces ->
            progress.report(0, size, label)
            pieces.forEach { piece ->
                val length = (piece.count + drive.blockSize - 1) / drive.blockSize * drive.blockSize
                piece.data.fill(0, piece.count, length)
                action(piece, length)
                progress.report(piece.position + piece.count, size)
            }
        }

        private fun sameBytes(first: ByteArray, second: ByteArray, count: Int): Int {
            var i = 0
            while (i < count && first[i] == second[i]) i++
            return i
        }

        /** Tells the user what the error means for the drive. */
        fun explain(error: Exception): Exception {
            if (!isChanged || error is WrongContentException) return error
            val reason = if (operation.isCancelled) null else describe(error)
            if (isWritten) return UserException(Texts.sentences(t("The image was written, but the comparison was stopped."), reason), error)
            val end = if (reason == null) t("Writing was stopped.") else t("Writing failed. {0}", reason)
            return UserException(Texts.sentences(end, t("The content of the drive is incomplete now. Write the image again or format the drive.")), error)
        }
    }

    /** Part of the progress bar for writing. Most sticks read faster than they write. */
    private const val WRITING = 0.65
}
