package com.psmultitools.core.net

import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.Operation
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t

/** Speed and remaining time of a transfer, measured twice per second. */
class TransferSpeed(private val total: Long, private var lastTime: Long = System.nanoTime() / 1_000_000) {
    private var window = 0L
    private var speed = 0.0

    var done = 0L

    /** Counts bytes that need no transfer. They do not change the speed. */
    fun skip(bytes: Long) {
        done += bytes
    }

    /**
     * Counts finished bytes.
     * @param now The time in milliseconds.
     * @return A new text such as "1.20 GB of 4.35 GB, 38.1 MB/s, 1 min 24 s left", or null when it is not time for one yet.
     */
    fun add(bytes: Long, now: Long = System.nanoTime() / 1_000_000): String? {
        done += bytes
        window += bytes
        if (now - lastTime < 500) return null
        val current = window * 1000.0 / (now - lastTime)
        speed = if (speed <= 0) current else speed * 0.7 + current * 0.3
        lastTime = now
        window = 0
        val left = if (total > done && speed > 1) t("{0} left", ByteSize.formatTime(((total - done) / speed).toLong())) else ""
        return Texts.listOf(listOf(t("{0} of {1}", ByteSize.format(minOf(done, total)), ByteSize.format(total)), ByteSize.formatSpeed(speed), left))
    }
}

/** Progress of one or several files that go from or to a console. */
class TransferStatus(val operation: Operation, private val total: Long) {
    private val speed = TransferSpeed(total)

    var done by speed::done

    /** Counts finished bytes of the file with the given label. */
    fun add(bytes: Long, label: String) {
        val amount = speed.add(bytes)
        operation.report(minOf(done, total), maxOf(1, total), if (amount != null) label else null, amount)
    }

    /** Counts a file that is complete already. */
    fun skip(bytes: Long) {
        speed.skip(bytes)
        operation.report(minOf(done, total), maxOf(1, total))
    }
}
