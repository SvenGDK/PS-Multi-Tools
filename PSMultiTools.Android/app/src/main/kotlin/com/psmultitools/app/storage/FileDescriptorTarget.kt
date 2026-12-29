package com.psmultitools.app.storage

import android.os.ParcelFileDescriptor
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import com.psmultitools.core.io.RandomTarget
import com.psmultitools.core.text.t
import java.io.IOException

/** A file that another app or the system has opened. Reading and writing at a position does not move a shared pointer, so several threads can work at the same time. */
internal class FileDescriptorTarget(private val file: ParcelFileDescriptor, private val onClose: () -> Unit = {}) : RandomTarget {
    @Volatile private var length = Os.fstat(file.fileDescriptor).st_size

    override val size: Long get() = length

    override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
        if (count == 0) return 0
        if (position >= length) return -1
        val read = translate { Os.pread(file.fileDescriptor, buffer, offset, count, position) }
        return if (read == 0) -1 else read
    }

    override fun write(position: Long, buffer: ByteArray, offset: Int, count: Int) {
        var done = 0
        while (done < count) done += translate { Os.pwrite(file.fileDescriptor, buffer, offset + done, count - done, position + done) }
        synchronized(this) { length = maxOf(length, position + count) }
    }

    override fun truncate(size: Long) {
        translate { Os.ftruncate(file.fileDescriptor, size) }
        synchronized(this) { length = size }
    }

    override fun close() {
        try {
            file.close()
        } finally {
            onClose()
        }
    }

    private inline fun <R> translate(block: () -> R): R = try {
        block()
    } catch (error: ErrnoException) {
        throw if (error.errno == OsConstants.ENOSPC) IOException(t("The drive is full."), error) else IOException(error.message, error)
    }

    companion object {
        /** False for pipes: some apps only give the content of a file from start to end. */
        fun canSeek(file: ParcelFileDescriptor): Boolean = try {
            Os.lseek(file.fileDescriptor, 0, OsConstants.SEEK_CUR)
            OsConstants.S_ISREG(Os.fstat(file.fileDescriptor).st_mode)
        } catch (_: ErrnoException) {
            false
        }
    }
}
