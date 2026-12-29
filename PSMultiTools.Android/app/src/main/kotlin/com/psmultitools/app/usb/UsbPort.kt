package com.psmultitools.app.usb

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbDeviceConnection
import android.hardware.usb.UsbManager
import androidx.core.content.ContextCompat
import com.psmultitools.app.AppHost
import kotlinx.coroutines.CompletableDeferred
import java.io.Closeable

/** The USB port of this device and the devices at it. Everybody may read their names, everything else needs the permission of the user. */
object UsbPort {
    private const val ANSWER = "com.psmultitools.USB_ANSWER"

    private val context: Context get() = AppHost.context
    private val manager: UsbManager? by lazy { if (context.packageManager.hasSystemFeature(PackageManager.FEATURE_USB_HOST)) context.getSystemService(UsbManager::class.java) else null }
    private var question: CompletableDeferred<Unit>? = null

    /** False when the port only works with a computer or a charger. */
    val isSupported: Boolean get() = manager != null

    val devices: List<UsbDevice> get() = manager?.deviceList?.values?.sortedBy { it.deviceName }.orEmpty()

    /** False as soon as the user unplugs the device. When it comes back, it counts as another device. */
    fun isConnected(device: UsbDevice): Boolean = manager?.deviceList?.containsKey(device.deviceName) == true

    /** Hands over the connected devices, at once and whenever the user plugs one in or pulls one out. Runs on the main thread. */
    fun watch(onChange: (List<UsbDevice>) -> Unit): Closeable {
        val receiver = listen(UsbManager.ACTION_USB_DEVICE_ATTACHED, UsbManager.ACTION_USB_DEVICE_DETACHED) { onChange(devices) }
        onChange(devices)
        return receiver
    }

    /** Asks the user whether the app may use a device. The answer counts as long as the device stays connected. Runs on the main thread. */
    suspend fun allow(device: UsbDevice): Boolean {
        if (isAllowed(device)) return true
        // Only the latest question counts, so a lost answer blocks nothing.
        question?.complete(Unit)
        val answer = CompletableDeferred<Unit>().also { question = it }
        listen(ANSWER, UsbManager.ACTION_USB_DEVICE_DETACHED) { action -> if (action == ANSWER || !isConnected(device)) answer.complete(Unit) }.use {
            // Nobody can change the intent on its way. The app asks the system for the answer afterwards.
            val intent = Intent(ANSWER).setPackage(context.packageName)
            manager?.requestPermission(device, PendingIntent.getBroadcast(context, 0, intent, PendingIntent.FLAG_IMMUTABLE)) ?: return false
            answer.await()
        }
        return isAllowed(device)
    }

    private fun isAllowed(device: UsbDevice) = isConnected(device) && manager?.hasPermission(device) == true

    /** Opens a device that the user has allowed. Null when it is gone or does not react. */
    fun open(device: UsbDevice): UsbDeviceConnection? = manager?.openDevice(device)

    private fun listen(vararg actions: String, onReceive: (String?) -> Unit): Closeable {
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) = onReceive(intent.action)
        }
        val filter = IntentFilter()
        actions.forEach(filter::addAction)
        // Only the system and the app itself can send something to it.
        ContextCompat.registerReceiver(context, receiver, filter, ContextCompat.RECEIVER_NOT_EXPORTED)
        return Closeable { context.unregisterReceiver(receiver) }
    }
}
