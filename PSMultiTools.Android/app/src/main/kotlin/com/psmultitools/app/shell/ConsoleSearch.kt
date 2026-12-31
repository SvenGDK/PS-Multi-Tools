package com.psmultitools.app.shell

import android.content.Context
import android.net.wifi.WifiManager
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.psmultitools.app.AppHost
import com.psmultitools.app.net.LocalNetworkPermissionException
import com.psmultitools.core.ConsoleId
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.describe
import com.psmultitools.core.net.Connections
import com.psmultitools.core.net.ConsoleFinder
import com.psmultitools.core.net.FoundConsole
import com.psmultitools.core.text.t
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Searches the home network for consoles and keeps what it has found. */
class FinderState {
    private var operation: Operation? = null

    var found by mutableStateOf<List<FoundConsole>>(emptyList())
        private set
    var isRunning by mutableStateOf(false)
        private set
    var hasRun by mutableStateOf(false)
        private set
    var error by mutableStateOf<String?>(null)
        private set

    /** Starts a search. It takes a few seconds and shows consoles as soon as they answer. */
    fun start() {
        if (isRunning) return
        isRunning = true
        error = null
        AppHost.scope.launch {
            try {
                search()
            } catch (failure: Exception) {
                error = describe(failure)
            } finally {
                operation = null
                isRunning = false
                hasRun = true
            }
        }
    }

    fun stop() {
        val running = operation ?: return
        AppHost.scope.launch(Dispatchers.IO) { running.cancel() }
    }

    private suspend fun search() {
        if (!AppHost.permissions.localNetwork()) throw LocalNetworkPermissionException()
        val current = Operation { }
        operation = current
        found = emptyList()
        // Android drops messages to all devices of a network without this lock, and consoles announce themselves with such messages.
        val lock = (AppHost.context.getSystemService(Context.WIFI_SERVICE) as WifiManager).createMulticastLock("PSMultiTools:finder")
        lock.acquire()
        try {
            val result = withContext(Dispatchers.IO) {
                val networks = Connections.localNetworks()
                if (networks.isEmpty()) return@withContext null
                ConsoleFinder(networks).find(current) { list -> AppHost.scope.launch { if (operation === current) found = list } }
            }
            if (current.isCancelled) return
            if (result == null) error = t("This device has no network connection. Connect it to the Wi-Fi network that the console uses.") else found = result
        } finally {
            lock.release()
        }
    }
}

/** The search as a window over a page. */
object ConsoleSearch {
    /** @property consoles The ones that the page works with. */
    class Request(val consoles: List<ConsoleId>) {
        internal val answer = CompletableDeferred<FoundConsole?>()

        /** Not every console says what it is, so the user can also choose an unknown device. */
        fun fits(item: FoundConsole): Boolean = item.console == null || item.console in consoles

        fun close(value: FoundConsole?) {
            answer.complete(value)
        }
    }

    val finder = FinderState()

    var request by mutableStateOf<Request?>(null)
        private set

    /**
     * Lets the user choose one of the consoles in the network. Null when they cancel.
     * @param consoles The ones that the page works with. Others are listed, too, but the user cannot choose them.
     */
    suspend fun choose(consoles: List<ConsoleId>): FoundConsole? {
        if (request != null) return null
        val next = Request(consoles)
        request = next
        finder.start()
        return try {
            next.answer.await()
        } finally {
            request = null
            finder.stop()
        }
    }
}
