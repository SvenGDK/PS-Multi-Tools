package com.psmultitools.core.usb

import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.i32le
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.u32le
import com.psmultitools.core.io.u8
import com.psmultitools.core.text.t

/** How a command has ended. */
internal enum class CommandEnd {
    Done,

    /** The device refuses the command or could not carry it out. It tells the reason on request. */
    Refused,

    /** Command and answer did not fit together, or no answer came. The device has started over and takes the next command. */
    Interrupted,
}

/**
 * The Bulk-Only Transport of USB mass storage devices: 31 bytes with the command, then its data, then 13 bytes with the result.
 * It follows the standard, and it accepts the known deviations of real devices.
 * @param name What the user calls the device.
 */
internal class BulkOnlyTransport(private val pipes: UsbPipes, private val name: String, private val pause: (Long) -> Unit) {
    private val wrapper = ByteArray(WRAPPER_SIZE)

    // Room for a whole packet. Data that does not belong here then arrives as such, and not as an error of the pipe.
    private val result = ByteArray(maxOf(pipes.packetSize, 64))
    private var tag = System.nanoTime().toInt()
    private var signature: Int? = null
    private var countsWrong = false
    private var isLost = false

    /** Bytes of the last command that went through the pipe. */
    var moved = 0
        private set

    /** Bytes of the last command that the device has worked on, as it says itself. */
    var handled = 0
        private set

    /** Number of the last unit: 0 for a stick, more for card readers. */
    fun lastUnit(): Int {
        val answer = ByteArray(1)
        // Devices with one unit may refuse the question. The number has four bits.
        return if (pipes.request(ASK_INTERFACE, GET_LAST_UNIT, 0, answer, CONTROL_TIME) == 1 && answer.u8(0) < 16) answer.u8(0) else 0
    }

    /**
     * Runs one command.
     * @param isInput True when the device sends the data.
     * @param timeout Milliseconds for each of the three steps.
     */
    fun run(unit: Int, command: ByteArray, isInput: Boolean, data: ByteArray, offset: Int, count: Int, timeout: Int): CommandEnd {
        if (isLost) throw lost()
        moved = 0
        handled = 0
        tag++
        wrapper.fill(0)
        wrapper.putI32le(0, WRAPPER_SIGNATURE)
        wrapper.putI32le(4, tag)
        wrapper.putI32le(8, count)
        if (isInput && count > 0) wrapper[12] = 0x80.toByte()
        wrapper[13] = unit.toByte()
        wrapper[14] = command.size.toByte()
        command.copyInto(wrapper, 15)
        if (pipes.send(wrapper, 0, WRAPPER_SIZE, timeout) != WRAPPER_SIZE) return interrupted()
        if (count > 0) {
            val bytes = if (isInput) pipes.receive(data, offset, count, timeout) else pipes.send(data, offset, count, timeout)
            if (bytes == UsbPipes.TIMED_OUT) return interrupted()
            // With a halted pipe the device says that it does not want or have more data. The result follows.
            if ((bytes < 0 || (!isInput && bytes < count)) && !pipes.clearHalt(isInput)) return interrupted()
            moved = maxOf(bytes, 0)
            // Some devices leave out the data of a command that has failed, and send the result in its place.
            if (isInput && moved == RESULT_SIZE && count > RESULT_SIZE && data.i32le(offset) == (signature ?: RESULT_SIGNATURE) && data.i32le(offset + 4) == tag) {
                data.copyInto(result, 0, offset, offset + RESULT_SIZE)
                moved = 0
                return evaluate(command.u8(0), count)
            }
        }
        return if (receiveResult(timeout)) evaluate(command.u8(0), count) else interrupted()
    }

    private fun receiveResult(timeout: Int): Boolean {
        var bytes = pipes.receive(result, 0, result.size, timeout)
        // Some devices end their data with an empty packet that does not belong there.
        if (bytes == 0) bytes = pipes.receive(result, 0, result.size, timeout)
        // A device that has sent less data than expected halts the pipe before the result. Such a transfer fails, or it ends without a byte.
        if ((bytes == UsbPipes.FAILED || bytes == 0) && pipes.clearHalt(isInput = true)) bytes = pipes.receive(result, 0, result.size, minOf(timeout, RESULT_TIME))
        // The virtual drives of QEMU send three bytes more than they should.
        if (bytes < RESULT_SIZE || result.i32le(4) != tag) return false
        // A few devices sign with other letters than "USBS", but always with the same.
        val letters = result.i32le(0)
        if (signature == null) signature = letters
        return signature == letters
    }

    private fun evaluate(code: Int, count: Int): CommandEnd {
        val state = result.u8(12)
        // 2 means that the device has expected other data than it got.
        if (state > 1) return interrupted()
        handled = moved
        val rest = result.u32le(8)
        if (rest > 0 && !countsWrong) {
            // These two answers always have the same length. A device that misses bytes here counts wrong with every command.
            val isFixed = (code == ScsiUnit.INQUIRY && count == ScsiUnit.INQUIRY_SIZE) || (code == ScsiUnit.READ_CAPACITY_10 && count == ScsiUnit.CAPACITY_SIZE)
            if (state == 0 && moved == count && isFixed) countsWrong = true else handled = minOf(moved.toLong(), maxOf(0, count - rest)).toInt()
        }
        return if (state == 0) CommandEnd.Done else CommandEnd.Refused
    }

    private fun interrupted(): CommandEnd {
        moved = 0
        handled = 0
        if (reset()) return CommandEnd.Interrupted
        isLost = true
        throw lost()
    }

    /** Puts the device and both pipes back to their start. False when the device does not react anymore. */
    private fun reset(): Boolean {
        for (wait in RESET_WAITS) {
            if (!pipes.isConnected) return false
            pause(wait)
            // Some devices do not know this request. For them it is enough to open the pipes.
            pipes.request(TELL_INTERFACE, RESET, 0, NOTHING, CONTROL_TIME)
            val isOpen = pipes.clearHalt(isInput = true) and pipes.clearHalt(isInput = false)
            // Both ends count packets. Without a halt before, the device starts over at this point, but the host does not.
            if (pipes.restart() || isOpen) return true
        }
        return false
    }

    /** The device is gone, or it does not react anymore. */
    fun lost() = UserException(t("The drive {0} cannot be reached anymore. Connect it again.", name))

    private companion object {
        const val WRAPPER_SIZE = 31
        const val RESULT_SIZE = 13
        const val WRAPPER_SIGNATURE = 0x43425355 // USBC
        const val RESULT_SIGNATURE = 0x53425355 // USBS
        const val TELL_INTERFACE = 0x21
        const val ASK_INTERFACE = 0xA1
        const val RESET = 0xFF
        const val GET_LAST_UNIT = 0xFE
        const val CONTROL_TIME = 5000
        /** After a halt the result is ready. Hosts that count the packets of a pipe on their own lose it, so a long wait would be for nothing. */
        const val RESULT_TIME = 3000
        val RESET_WAITS = longArrayOf(50, 500, 1000, 2000)
        val NOTHING = ByteArray(0)
    }
}
