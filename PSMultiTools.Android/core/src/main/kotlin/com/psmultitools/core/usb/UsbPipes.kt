package com.psmultitools.core.usb

import java.io.Closeable

/**
 * Connection to a USB mass storage device: one pipe in each direction and the control requests.
 * The app makes it with the USB host API of Android, the tests with a simulated drive. The functions block and belong to one thread.
 */
interface UsbPipes : Closeable {
    /** Size of a full packet: 64 bytes at full speed, 512 at high speed (USB 2), 1024 at SuperSpeed (USB 3). */
    val packetSize: Int

    /** False when the device is gone. */
    val isConnected: Boolean

    /** Sends bytes to the device. Returns how many of them it has taken, or [FAILED] or [TIMED_OUT]. The time limit is in milliseconds. */
    fun send(data: ByteArray, offset: Int, count: Int, timeout: Int): Int

    /** Receives up to [count] bytes. A packet that is not full ends the transfer earlier. Returns the number of bytes, or [FAILED] or [TIMED_OUT]. */
    fun receive(data: ByteArray, offset: Int, count: Int, timeout: Int): Int

    /** Sends a control request to the interface of the device. Bit 7 of [type] tells that the device fills [data]. Returns the number of bytes in [data], or [FAILED]. */
    fun request(type: Int, request: Int, value: Int, data: ByteArray, timeout: Int): Int

    /** Asks the device to go on with a pipe that it has halted. */
    fun clearHalt(isInput: Boolean): Boolean

    /** Selects the setting of the interface again, so both ends count the packets of both pipes from the start. */
    fun restart(): Boolean

    companion object {
        /** The device has halted the pipe, the transfer broke off, or the device is gone. Android does not tell which one it was. */
        const val FAILED = -1

        /** The device did not answer in time. */
        const val TIMED_OUT = -2
    }
}
