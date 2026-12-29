package com.psmultitools.app.shell

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Looper
import com.psmultitools.app.jobs.Notifications
import com.psmultitools.app.net.HomeNetwork
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/** Asks the user for the permissions of the system at the moment when they are needed. */
class Permissions(private val context: Context) {
    private val queue = Mutex()
    private var waiting: CompletableDeferred<Boolean>? = null
    private var hasAskedForNotifications = false

    /** The visible activity sets this. */
    var launcher: ((String) -> Unit)? = null

    /** Called by the activity with the answer. */
    fun onAnswer(isAllowed: Boolean) {
        waiting?.complete(isAllowed)
    }

    /** True when the app may talk to consoles in the local network. */
    suspend fun localNetwork(): Boolean = HomeNetwork.permission == null || request(HomeNetwork.permission)

    /** Jobs also run without notifications, so the question comes once per start and the answer does not matter. */
    suspend fun notifications() {
        val permission = Notifications.permission ?: return
        if (hasAskedForNotifications || Notifications.isAllowed(context)) return
        hasAskedForNotifications = true
        request(permission)
    }

    /** True when the app may write into the folder Download. Only Android 10 and older versions have a permission for that. A job waits for the answer of the user. */
    fun downloadFolder(): Boolean {
        if (Build.VERSION.SDK_INT > Build.VERSION_CODES.Q || isAllowed(Manifest.permission.WRITE_EXTERNAL_STORAGE)) return true
        return Looper.myLooper() != Looper.getMainLooper() && runBlocking { request(Manifest.permission.WRITE_EXTERNAL_STORAGE) }
    }

    private fun isAllowed(permission: String) = context.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    suspend fun request(permission: String): Boolean = queue.withLock {
        if (isAllowed(permission)) return true
        val ask = launcher ?: return false
        val answer = CompletableDeferred<Boolean>()
        waiting = answer
        withContext(Dispatchers.Main.immediate) { ask(permission) }
        try {
            answer.await()
        } finally {
            waiting = null
        }
    }
}
