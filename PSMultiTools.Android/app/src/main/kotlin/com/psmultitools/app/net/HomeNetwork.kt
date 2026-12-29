package com.psmultitools.app.net

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.os.Build
import com.psmultitools.core.io.UserException
import com.psmultitools.core.net.Connections
import com.psmultitools.core.text.t
import java.net.DatagramSocket
import java.net.InetAddress
import java.net.Socket
import java.util.concurrent.ConcurrentHashMap

/** The app may not talk to devices in the local network yet. */
class LocalNetworkPermissionException : UserException(t("Android has to allow the app to talk to devices in your local network. Try again and choose \"Allow\"."))

/**
 * Binds connections to the WLAN or cable network that a console belongs to. Without it, Android sends them over the mobile network
 * as soon as the WLAN has no internet, and the console is never reached.
 */
class HomeNetwork(private val context: Context) : Connections.Binder {
    private val connectivity = context.getSystemService(ConnectivityManager::class.java)
    private val networks = ConcurrentHashMap<Network, LinkProperties>()

    init {
        val request = NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
            .addTransportType(NetworkCapabilities.TRANSPORT_ETHERNET)
            // Networks without internet and the ones of a VPN are welcome, too.
            .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .removeCapability(NetworkCapabilities.NET_CAPABILITY_TRUSTED)
            .removeCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
            .build()
        connectivity.registerNetworkCallback(
            request,
            object : ConnectivityManager.NetworkCallback() {
                override fun onLinkPropertiesChanged(network: Network, linkProperties: LinkProperties) {
                    networks[network] = linkProperties
                }

                override fun onLost(network: Network) {
                    networks.remove(network)
                }
            },
        )
    }

    val isConnected: Boolean get() = networks.isNotEmpty()

    override fun bind(socket: Socket, address: InetAddress) {
        networkOf(address)?.bindSocket(socket)
    }

    override fun bind(socket: DatagramSocket, address: InetAddress) {
        networkOf(address)?.bindSocket(socket)
    }

    override fun requirePermission() {
        if (!isAllowed(context)) throw LocalNetworkPermissionException()
    }

    /** Every manufacturer has other names, for example "rmnet0" or "ccmni1". */
    override fun mobileInterfaces(): Set<String> {
        @Suppress("DEPRECATION")
        val mobile = connectivity.allNetworks.filter { connectivity.getNetworkCapabilities(it)?.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) == true }
        return mobile.mapNotNullTo(HashSet()) { connectivity.getLinkProperties(it)?.interfaceName }
    }

    /** The network whose own address range contains the address. Null for the hotspot of the device and for the internet: the system finds the way itself. */
    private fun networkOf(address: InetAddress): Network? = networks.entries.firstOrNull { (_, properties) ->
        properties.linkAddresses.any { link -> link.address.address.size == address.address.size && hasSamePrefix(link.address.address, address.address, link.prefixLength) }
    }?.key

    private fun hasSamePrefix(a: ByteArray, b: ByteArray, bits: Int): Boolean {
        for (i in 0 until bits) if ((a[i / 8].toInt() xor b[i / 8].toInt()) and (0x80 shr (i % 8)) != 0) return false
        return true
    }

    companion object {
        /** From Android 17 on, the user has to allow connections to devices in the local network. */
        val permission: String? = if (Build.VERSION.SDK_INT >= 37) Manifest.permission.ACCESS_LOCAL_NETWORK else null

        fun isAllowed(context: Context): Boolean = permission == null || context.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED
    }
}
