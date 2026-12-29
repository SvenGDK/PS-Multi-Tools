package com.psmultitools.app.jobs

import android.os.Handler
import android.os.Looper

/** The thread of the user interface. */
object Main {
    private val handler = Handler(Looper.getMainLooper())

    val isCurrent: Boolean get() = Looper.myLooper() == Looper.getMainLooper()

    fun post(block: () -> Unit) {
        handler.post(block)
    }

    fun post(delay: Long, block: () -> Unit) {
        handler.postDelayed(block, delay)
    }
}
