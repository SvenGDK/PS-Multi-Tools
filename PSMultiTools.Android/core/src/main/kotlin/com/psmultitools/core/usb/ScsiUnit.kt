package com.psmultitools.core.usb

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.i32be
import com.psmultitools.core.io.i64be
import com.psmultitools.core.io.putI32be
import com.psmultitools.core.io.putI64be
import com.psmultitools.core.io.putU16be
import com.psmultitools.core.io.toHex
import com.psmultitools.core.io.u16be
import com.psmultitools.core.io.u32be
import com.psmultitools.core.io.u8
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t

/** Why a device did not carry out a command: the kind of the error and its exact code. */
internal data class Sense(val key: Int, val code: Int) {
    val hasNoMedium: Boolean get() = key == NOT_READY && code ushr 8 == 0x3A

    val isOtherMedium: Boolean get() = key == ATTENTION && code == 0x2800

    /** As in the manuals of drives: "03/0C/00". */
    override fun toString(): String = listOf(key, code ushr 8, code).joinToString("/") { byteArrayOf(it.toByte()).toHex() }

    companion object {
        const val RECOVERED = 1
        const val NOT_READY = 2
        const val HARDWARE = 4
        const val ILLEGAL = 5
        const val ATTENTION = 6
        const val PROTECTED = 7

        const val NEEDS_START = 0x0402
        const val OUT_OF_RANGE = 0x2100

        /** The device gives no reason. */
        val UNKNOWN = Sense(HARDWARE, 0)

        /** The command broke off and the device has started over. */
        val INTERRUPTED = Sense(0, 0)

        val NO_MEDIUM = Sense(NOT_READY, 0x3A00)
    }
}

/** What a unit says about itself. [type] is 0 for drives. */
internal class UnitInfo(val type: Int, val isRemovable: Boolean, val name: String)

/** Number and size of the blocks of a medium. */
internal class Capacity(val blocks: Long, val blockSize: Int) {
    /** False for sizes that no drive for files has. */
    val isSupported: Boolean get() = blockSize in BLOCK_SIZES && blocks in 1..Long.MAX_VALUE / blockSize

    private companion object {
        val BLOCK_SIZES = setOf(512, 1024, 2048, 4096)
    }
}

/**
 * SCSI commands for one unit of a USB mass storage device. A stick has one unit, a card reader one for each slot.
 * It repeats commands only where that does no harm: when they change nothing, or write the same data to the same place.
 */
internal class ScsiUnit(private val transport: BulkOnlyTransport, private val number: Int, packetSize: Int, private val operation: Operation, private val pause: (Long) -> Unit) {
    /** Most bytes for one command. The values for USB 2 and 3 are the ones of Linux. Longer commands are not faster, and some drives fail with them. */
    private var largest = when {
        packetSize >= 1024 -> 1 shl 20
        packetSize >= 512 -> 120 * 1024
        else -> 64 * 1024
    }

    /** Bytes of the last command that went through the pipe, and those of them that the device says it has worked on. */
    private var moved = 0
    private var handled = 0

    /** Good size for the pieces of a long transfer: a multiple of the longest command with at least 512 KB. */
    val pieceSize: Int = (512 * 1024 + largest - 1) / largest * largest

    /** Asks for type and name. Null when there is no unit with this number. */
    fun inquire(): UnitInfo? {
        val data = ByteArray(INQUIRY_SIZE)
        val sense = ask(byteArrayOf(INQUIRY.toByte(), 0, 0, 0, INQUIRY_SIZE.toByte(), 0), data, QUICK)
        if (sense == Sense.INTERRUPTED && number == 0) throw failure(sense)
        // With the upper bits of the first byte, a device says that this unit has no drive.
        if (sense != null || moved < 5 || data.u8(0) ushr 5 != 0) return null
        return UnitInfo(data.u8(0) and 31, data.u8(1) and 0x80 != 0, UsbDrive.nameOf(String(data, 8, 8, Charsets.ISO_8859_1), String(data, 16, 16, Charsets.ISO_8859_1)))
    }

    /** Waits until the medium is ready. False when there is none. */
    fun waitUntilReady(): Boolean {
        var waited = 0L
        var interruptions = 0
        var isStarted = false
        while (true) {
            operation.throwIfCancelled()
            val sense = send(byteArrayOf(TEST_UNIT_READY, 0, 0, 0, 0, 0), QUICK) ?: return true
            // A unit that does not exist refuses the command as illegal.
            if (sense.hasNoMedium || sense.key == Sense.ILLEGAL) return false
            if (sense == Sense.INTERRUPTED && ++interruptions == 3) throw failure(sense)
            if (sense.key == Sense.NOT_READY && sense.code == Sense.NEEDS_START && !isStarted) {
                isStarted = true
                send(byteArrayOf(START_STOP, 0, 0, 0, 1, 0), SLOW)
                continue
            }
            if (waited >= READY_TIME) throw failure(sense)
            // The first answer after plugging in or a reset only tells about that.
            val wait = if (sense.key == Sense.ATTENTION) 20L else 200L
            pause(wait)
            waited += wait
        }
    }

    /** Asks for the size of the medium. Null when the device names none, as some card readers do without a card. */
    fun capacity(): Capacity? {
        val data = ByteArray(32)
        ask(ByteArray(10).also { it[0] = READ_CAPACITY_10.toByte() }, data, SLOW, CAPACITY_SIZE)?.let { throw failure(it) }
        var last = data.u32be(0)
        var blockSize = data.i32be(4)
        if (last == 0L && blockSize == 0) return null
        if (last == 0xFFFFFFFFL) {
            // The number does not fit into the short answer. With blocks of 512 bytes, this starts at 2 TB.
            val command = ByteArray(16)
            command[0] = READ_CAPACITY_16
            command[1] = 0x10
            command.putI32be(10, data.size)
            if (ask(command, data, SLOW) == null) {
                last = data.i64be(0)
                blockSize = data.i32be(8)
            }
        }
        return Capacity(last + 1, if (blockSize == 0) 512 else blockSize)
    }

    /** Tells whether the drive refuses to take data. Drives that do not know the question count as writable. */
    fun isWriteProtected(): Boolean {
        // Page and length are the ones of Windows. Many drives know only this form.
        val data = ByteArray(192)
        val sense = send(byteArrayOf(MODE_SENSE, 0, 0x3F, 0, data.size.toByte(), 0), QUICK, isInput = true, data)
        return sense == null && moved >= 4 && data.u8(2) and 0x80 != 0
    }

    fun read(capacity: Capacity, block: Long, data: ByteArray, offset: Int, count: Int) = move(false, capacity, block, data, offset, count)

    fun write(capacity: Capacity, block: Long, data: ByteArray, offset: Int, count: Int) = move(true, capacity, block, data, offset, count)

    /** Locks or unlocks the ejection of the medium. Only drives that can eject it know the command. */
    fun lock(isLocked: Boolean) {
        send(byteArrayOf(PREVENT_REMOVAL, 0, 0, 0, if (isLocked) 1 else 0, 0), QUICK)
    }

    /** Waits until the drive has stored all data. */
    fun flush() {
        val sense = ask(flushCommand(), NOTHING, FLUSH_TIME) ?: return
        // Drives without a cache do not know the command.
        if (sense.key != Sense.ILLEGAL) throw failure(sense)
    }

    /** Stores what is still in the cache and puts the drive to rest. Also works after a cancel, and ignores what the drive does not know. */
    fun finish(isSaved: Boolean) {
        if (!isSaved && send(flushCommand(), FLUSH_TIME) == Sense.INTERRUPTED) return
        lock(false)
        send(byteArrayOf(START_STOP, 0, 0, 0, 0, 0), SLOW)
    }

    private fun flushCommand() = ByteArray(10).also { it[0] = SYNCHRONIZE_CACHE }

    /** Sends a command that changes nothing, up to three times. Returns null when the device has carried it out, else the last reason. */
    private fun ask(command: ByteArray, data: ByteArray, timeout: Int, count: Int = data.size): Sense? {
        var attempt = 0
        while (true) {
            operation.throwIfCancelled()
            val sense = send(command, timeout, isInput = true, data, 0, count)
            if (sense == null || sense.key == Sense.ILLEGAL || sense.hasNoMedium || ++attempt == 3) return sense
        }
    }

    /** Sends a command once. Returns null when the device has carried it out, else the reason. */
    private fun send(command: ByteArray, timeout: Int, isInput: Boolean = false, data: ByteArray = NOTHING, offset: Int = 0, count: Int = data.size): Sense? {
        val end = transport.run(number, command, isInput, data, offset, count, timeout)
        moved = transport.moved
        handled = transport.handled
        return when (end) {
            CommandEnd.Done -> null
            CommandEnd.Refused -> askForReason().takeUnless { it.key == Sense.RECOVERED }
            CommandEnd.Interrupted -> Sense.INTERRUPTED
        }
    }

    private fun askForReason(): Sense {
        val data = ByteArray(18)
        val end = transport.run(number, byteArrayOf(REQUEST_SENSE, 0, 0, 0, data.size.toByte(), 0), true, data, 0, data.size, QUICK)
        if (end != CommandEnd.Done || transport.moved < 4) return Sense.UNKNOWN
        // There are two formats.
        val sense = if (data.u8(0) and 0x7F >= 0x72) Sense(data.u8(1) and 15, data.u16be(2)) else Sense(data.u8(2) and 15, if (transport.moved >= 14) data.u16be(12) else 0)
        return if (sense.key == 0) Sense.UNKNOWN else sense
    }

    /** Reads or writes whole blocks and repeats commands that fail. */
    private fun move(isWrite: Boolean, capacity: Capacity, start: Long, data: ByteArray, offset: Int, count: Int) {
        var done = 0
        var failures = 0
        var wasReset = false
        while (done < count) {
            val block = start + done / capacity.blockSize
            val blocks = blocksAt(capacity, block, (count - done) / capacity.blockSize)
            val bytes = blocks * capacity.blockSize
            val sense = send(moveCommand(isWrite, block, blocks), SLOW, !isWrite, data, offset + done, bytes)
            // Some devices always say that they have left out a part, although they have worked on all of it. The comparison shows the truth.
            if (sense == null && (handled == bytes || (moved == bytes && failures > 0))) {
                done += bytes
                failures = 0
                wasReset = false
                continue
            }
            when {
                sense == null -> Unit
                sense == Sense.INTERRUPTED -> {
                    wasReset = true
                    // Some drives fail with long commands.
                    largest = maxOf(largest / 8, SMALLEST)
                }
                // After a reset, some devices take their medium for a new one.
                sense.key == Sense.PROTECTED || sense.key == Sense.ILLEGAL || sense.hasNoMedium || (sense.isOtherMedium && !wasReset) -> throw failure(sense, block * capacity.blockSize)
                sense.key == Sense.ATTENTION -> wasReset = true
                sense.key == Sense.NOT_READY -> if (!waitUntilReady()) throw failure(Sense.NO_MEDIUM)
            }
            if (++failures == MOST_ATTEMPTS) throw failure(sense ?: Sense.UNKNOWN)
            operation.throwIfCancelled()
            if (sense != null) {
                val problem = "$sense (${Texts.number(block * capacity.blockSize)})"
                operation.log(t("Error: {0}", problem))
            }
            pause(100L * failures)
        }
    }

    /** Number of blocks for the next command. The last ones of a drive come one by one, because some card readers fail when a longer command touches them. */
    private fun blocksAt(capacity: Capacity, block: Long, wanted: Int): Int {
        val beforeEnd = capacity.blocks - END_BLOCKS - block
        return if (beforeEnd <= 0) 1 else minOf(minOf(wanted, largest / capacity.blockSize).toLong(), beforeEnd).toInt()
    }

    private fun moveCommand(isWrite: Boolean, block: Long, blocks: Int): ByteArray = if (block + blocks <= 0xFFFFFFFFL) {
        ByteArray(10).also {
            it[0] = if (isWrite) WRITE_10 else READ_10
            it.putI32be(2, block.toInt())
            it.putU16be(7, blocks)
        }
    } else {
        ByteArray(16).also {
            it[0] = if (isWrite) WRITE_16 else READ_16
            it.putI64be(2, block)
            it.putI32be(10, blocks)
        }
    }

    /** The reason in words, with the help that fits. */
    private fun failure(sense: Sense, position: Long = -1): UserException = when {
        sense == Sense.INTERRUPTED -> transport.lost()
        sense.key == Sense.PROTECTED -> UserException(writeProtected())
        sense.hasNoMedium || sense.isOtherMedium -> UserException(noCard())
        sense.key == Sense.ILLEGAL && sense.code == Sense.OUT_OF_RANGE && position >= 0 -> WrongContentException(position)
        else -> UserException(t("The drive reports the error {0}. It may be defective. Use another one.", sense))
    }

    internal companion object {
        const val INQUIRY = 0x12
        const val INQUIRY_SIZE = 36
        const val READ_CAPACITY_10 = 0x25
        const val CAPACITY_SIZE = 8

        private const val TEST_UNIT_READY: Byte = 0x00
        private const val REQUEST_SENSE: Byte = 0x03
        private const val MODE_SENSE: Byte = 0x1A
        private const val START_STOP: Byte = 0x1B
        private const val PREVENT_REMOVAL: Byte = 0x1E
        private const val READ_10: Byte = 0x28
        private const val WRITE_10: Byte = 0x2A
        private const val SYNCHRONIZE_CACHE: Byte = 0x35
        private const val READ_16 = 0x88.toByte()
        private const val WRITE_16 = 0x8A.toByte()
        private const val READ_CAPACITY_16 = 0x9E.toByte()

        // Time limits in milliseconds. A stick that tidies up its memory can be silent for many seconds.
        private const val QUICK = 10_000
        private const val SLOW = 30_000
        private const val FLUSH_TIME = 60_000
        private const val READY_TIME = 20_000L

        private const val MOST_ATTEMPTS = 5
        private const val SMALLEST = 32 * 1024
        private const val END_BLOCKS = 8
        private val NOTHING = ByteArray(0)

        fun writeProtected(): String = t("The drive is write-protected. Look for a switch on its side. Drives without a switch protect themselves when they are worn out. Use another one then.")

        fun noCard(): String = t("There is no card in the card reader. Insert one and try again.")
    }
}
