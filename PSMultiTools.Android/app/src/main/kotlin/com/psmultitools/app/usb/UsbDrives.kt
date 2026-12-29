package com.psmultitools.app.usb

import android.hardware.usb.UsbConstants
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbDeviceConnection
import android.hardware.usb.UsbEndpoint
import android.hardware.usb.UsbInterface
import android.hardware.usb.UsbRequest
import android.os.Build
import android.os.SystemClock
import com.psmultitools.app.AppLog
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.text.t
import com.psmultitools.core.usb.UsbDrive
import com.psmultitools.core.usb.UsbPipes
import com.psmultitools.core.usb.UsbPipes.Companion.FAILED
import com.psmultitools.core.usb.UsbPipes.Companion.TIMED_OUT
import com.psmultitools.core.usb.UsbStorage
import java.io.IOException
import java.nio.ByteBuffer
import java.util.Locale
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException

/** USB sticks and card readers at the port of this device. */
object UsbDrives {
    private const val SCSI = 6
    private const val BULK_ONLY = 0x50
    private const val SAVE_SECONDS = 120

    fun isDrive(device: UsbDevice): Boolean = settingsOf(device).any(::isStorage)

    /** Maker and model, for example "SanDisk Ultra". Empty when the device tells neither. */
    fun nameOf(device: UsbDevice): String = UsbDrive.nameOf(device.manufacturerName, device.productName)

    /** Opens a drive that the user has allowed. Android loses it at this moment and closes its file systems. It stays without the drive until [giveBack], or until the user connects the drive again. */
    fun open(device: UsbDevice, operation: Operation): UsbStorage {
        val settings = settingsOf(device)
        // Drives with the newer USB Attached SCSI offer the old way as another setting of the same interface.
        val setting = settings.find { isStorage(it) && it.interfaceSubclass == SCSI && it.interfaceProtocol == BULK_ONLY && pipeOf(it, isInput = true) != null && pipeOf(it, isInput = false) != null }
            ?: throw UserException(t("This tool cannot talk to the device \"{0}\". Use another USB drive.", titleOf(device)))
        val connection = UsbPort.open(device) ?: throw lost(device)
        try {
            val ids = "%04X:%04X".format(Locale.ROOT, device.vendorId, device.productId)
            AppLog.info("usb", "$ids ${nameOf(device)}, interface ${setting.id}, setting ${setting.alternateSetting}, packets of ${setting.getEndpoint(0).maxPacketSize} bytes")
            if (!connection.claimInterface(setting, false)) {
                // Android has the drive.
                saveFiles(operation)
                if (!connection.claimInterface(setting, true)) throw inUse()
            }
            if (settings.count { it.id == setting.id } > 1 && !connection.setInterface(setting)) throw lost(device)
            return UsbStorage(StoragePipes(device, connection, setting, operation::isCancelled), operation, nameOf(device), serialOf(device))
        } catch (error: Exception) {
            connection.close()
            throw error
        }
    }

    /** Android keeps copied files in memory for up to half a minute before it writes them. Without this, the drive would lose the ones that have not arrived yet. */
    private fun saveFiles(operation: Operation) {
        val process = try {
            ProcessBuilder("/system/bin/sync").start()
        } catch (_: IOException) {
            return
        }
        try {
            repeat(SAVE_SECONDS) {
                if (process.waitFor(1, TimeUnit.SECONDS)) return
                operation.begin(t("Waiting for the drive"))
            }
        } finally {
            process.destroy()
        }
        throw inUse()
    }

    private fun titleOf(device: UsbDevice): String = nameOf(device).ifEmpty { t("USB drive") }

    private fun lost(device: UsbDevice) = UserException(t("The drive {0} cannot be reached anymore. Connect it again.", titleOf(device)))

    private fun inUse() = UserException(t("Another program is using the drive. Close it and try again."))

    /** Hands a closed drive back to Android, which then opens its file systems again. Does nothing when Android has the drive already. */
    fun giveBack(device: UsbDevice) {
        val connection = UsbPort.open(device) ?: return
        val setting = settingsOf(device).first(::isStorage)
        if (connection.claimInterface(setting, false)) connection.releaseInterface(setting)
        connection.close()
    }

    /** Android reads the number once, when the user plugs the device in. So it is the same with every call. */
    private fun serialOf(device: UsbDevice): String = try {
        UsbDrive.clean(device.serialNumber)
    } catch (_: SecurityException) {
        ""
    }

    private fun isStorage(setting: UsbInterface) = setting.interfaceClass == UsbConstants.USB_CLASS_MASS_STORAGE

    private fun settingsOf(device: UsbDevice): List<UsbInterface> = List(device.interfaceCount, device::getInterface)

    internal fun pipeOf(setting: UsbInterface, isInput: Boolean): UsbEndpoint? {
        val direction = if (isInput) UsbConstants.USB_DIR_IN else UsbConstants.USB_DIR_OUT
        return List(setting.endpointCount, setting::getEndpoint).find { it.type == UsbConstants.USB_ENDPOINT_XFER_BULK && it.direction == direction }
    }
}

/**
 * The pipes of a drive, made with the USB host API of Android.
 * @param isCancelled After a cancel, a drive that does not answer gets only a few more seconds.
 */
private class StoragePipes(private val device: UsbDevice, private val connection: UsbDeviceConnection, private val setting: UsbInterface, private val isCancelled: () -> Boolean) : UsbPipes {
    private val input = UsbDrives.pipeOf(setting, isInput = true)!!
    private val output = UsbDrives.pipeOf(setting, isInput = false)!!
    private val requests = HashMap<UsbEndpoint, UsbRequest>()
    private var buffer = ByteBuffer.allocateDirect(SMALL)

    /** Android 8 takes 16 KB at once, later versions as much as the USB controller can handle. */
    private var largest = if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) SMALL else Int.MAX_VALUE
    private var isStuck = false

    override val packetSize: Int get() = input.maxPacketSize

    override val isConnected: Boolean get() = UsbPort.isConnected(device)

    override fun send(data: ByteArray, offset: Int, count: Int, timeout: Int): Int = transfer(output, data, offset, count, timeout)

    override fun receive(data: ByteArray, offset: Int, count: Int, timeout: Int): Int = transfer(input, data, offset, count, timeout)

    private fun transfer(pipe: UsbEndpoint, data: ByteArray, offset: Int, count: Int, timeout: Int): Int {
        if (count <= pipe.maxPacketSize) return transferPacket(pipe, data, offset, count, timeout)
        var done = 0
        while (done < count) {
            val wanted = minOf(count - done, largest)
            val bytes = transferPart(pipe, data, offset + done, wanted, timeout)
            if (bytes == NOT_STARTED && wanted > SMALL && isConnected) {
                // Not every USB controller takes long transfers, and Android does not always find the memory for them in one piece.
                AppLog.info("usb", "A transfer of $wanted bytes did not start. The next ones have $SMALL bytes.")
                largest = SMALL
                continue
            }
            if (bytes == TIMED_OUT) return TIMED_OUT
            if (bytes < 0) return if (done == 0) FAILED else done
            done += bytes
            if (bytes < wanted) break
        }
        return done
    }

    /** A single packet arrives completely or not at all. So the wait can have several parts, and the app notices a cancel. */
    private fun transferPacket(pipe: UsbEndpoint, data: ByteArray, offset: Int, count: Int, timeout: Int): Int {
        val limit = Limit(timeout)
        while (true) {
            val start = SystemClock.elapsedRealtime()
            val wait = limit.rest.coerceIn(1, PART_OF_WAIT)
            val bytes = connection.bulkTransfer(pipe, data, offset, count, wait.toInt())
            if (bytes >= 0) return bytes
            // Android only says that it did not work. The time tells whether something went wrong or nothing has happened.
            if (SystemClock.elapsedRealtime() - start < wait - TOLERANCE) return FAILED
            if (limit.rest <= 0) return TIMED_OUT
        }
    }

    /** Long transfers go through a request, because only this way tells how many bytes have arrived when one breaks off. */
    private fun transferPart(pipe: UsbEndpoint, data: ByteArray, offset: Int, count: Int, timeout: Int): Int {
        if (isStuck) return FAILED
        val request = requests.getOrPut(pipe) { UsbRequest().apply { check(initialize(connection, pipe)) } }
        if (buffer.capacity() < count) buffer = ByteBuffer.allocateDirect(count)
        buffer.clear()
        if (pipe === output) buffer.put(data, offset, count).flip() else buffer.limit(count)
        if (!request.queue(buffer)) return NOT_STARTED
        val isInTime = waitForEnd(timeout)
        if (!isInTime) {
            request.cancel()
            // The request stays with the system until the app collects it.
            isStuck = !collect()
            return if (isConnected) TIMED_OUT else FAILED
        }
        val bytes = buffer.position()
        if (pipe === input) buffer.flip().let { buffer.get(data, offset, bytes) }
        return bytes
    }

    private fun waitForEnd(timeout: Int): Boolean {
        val limit = Limit(timeout)
        while (limit.rest > 0) {
            try {
                if (connection.requestWait(limit.rest.coerceIn(1, PART_OF_WAIT)) != null) return true
            } catch (_: TimeoutException) {
                continue
            }
            // An error of the connection. It lasts when the drive is gone.
            if (!isConnected) return false
            SystemClock.sleep(SHORT_REST)
        }
        return false
    }

    /** Takes a canceled request back. This also works when the drive is gone already. */
    private fun collect(): Boolean {
        repeat(COLLECT_ATTEMPTS) {
            try {
                if (connection.requestWait(0) != null) return true
            } catch (_: TimeoutException) {
                // Not ready yet.
            }
            SystemClock.sleep(SHORT_REST)
        }
        return false
    }

    override fun request(type: Int, request: Int, value: Int, data: ByteArray, timeout: Int): Int =
        maxOf(connection.controlTransfer(type, request, value, setting.id, data, data.size, timeout), FAILED)

    override fun clearHalt(isInput: Boolean): Boolean {
        val pipe = if (isInput) input else output
        return connection.controlTransfer(TO_ENDPOINT, CLEAR_FEATURE, HALT, pipe.address, null, 0, CONTROL_TIME) >= 0
    }

    override fun restart(): Boolean = connection.setInterface(setting)

    override fun close() {
        // Without releaseInterface, because Android would get the drive then, repair its file system and change the written data.
        requests.values.forEach { it.close() }
        connection.close()
    }

    private inner class Limit(private val timeout: Int) {
        private val start = SystemClock.elapsedRealtime()

        /** Remaining milliseconds. */
        val rest: Long get() = start + (if (isCancelled()) minOf(timeout, TIME_AFTER_CANCEL) else timeout) - SystemClock.elapsedRealtime()
    }

    private companion object {
        const val SMALL = 16384
        const val NOT_STARTED = -3
        const val PART_OF_WAIT = 500L
        const val TOLERANCE = 50L
        const val SHORT_REST = 10L
        const val COLLECT_ATTEMPTS = 200
        const val TIME_AFTER_CANCEL = 5000
        const val CONTROL_TIME = 5000
        const val TO_ENDPOINT = 0x02
        const val CLEAR_FEATURE = 1
        const val HALT = 0
    }
}
