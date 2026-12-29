package com.psmultitools.core.library

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.quietly
import com.psmultitools.core.io.readAll
import com.psmultitools.core.io.sha256
import com.psmultitools.core.io.toHex
import com.psmultitools.core.io.write
import com.psmultitools.core.net.Web
import java.io.IOException
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Semaphore
import java.util.concurrent.TimeUnit

/** Runs a block when a place is free. Waiting ends when the job is cancelled. */
internal inline fun <T> Semaphore.hold(operation: Operation?, block: () -> T): T {
    while (!tryAcquire(200, TimeUnit.MILLISECONDS)) operation?.throwIfCancelled()
    try {
        return block()
    } finally {
        release()
    }
}

/**
 * Loads cover pictures from the internet once and keeps them.
 * @param folder A folder of the app for them. Its content can be deleted at any time.
 * @param read Loads a picture, null when it does not exist.
 */
class CoverCache(
    private val folder: StorageFolder,
    private val now: () -> Long = System::currentTimeMillis,
    private val read: (url: String, operation: Operation?) -> ByteArray? = { url, operation -> Web.bytes(url, operation, MAX_SIZE) },
) {
    private val slots = Semaphore(6)

    /** Two entries can have the same cover. The second one waits for the first. */
    private val places = Array(32) { Semaphore(1) }

    private val files: ConcurrentHashMap<String, StorageFile> by lazy { folder.list().filterIsInstance<StorageFile>().associateByTo(ConcurrentHashMap()) { it.name } }

    /** The first picture that exists, or null. Addresses that gave nothing are not asked again for two weeks. */
    fun find(addresses: List<String>, operation: Operation? = null): ByteArray? = addresses.firstNotNullOfOrNull { address ->
        val name = sha256(address.toByteArray()).toHex().take(NAME_LENGTH)
        places[name.hashCode() and (places.size - 1)].hold(operation) { load(address, name, operation) }
    }

    private fun load(address: String, name: String, operation: Operation?): ByteArray? {
        files[name]?.let { known ->
            try {
                val data = known.open().use { it.readAll(MAX_SIZE) }
                if (data.isNotEmpty()) return data
                if (now() - known.modified in 0 until RETRY_MISSING) return null
            } catch (_: IOException) {
                files -= name // The system has deleted it.
            }
        }
        return try {
            val data = slots.hold(operation) { read(address, operation) }
            // It can be shown even when the storage is full.
            quietly { files[name] = folder.write(name, data ?: ByteArray(0)) }
            data?.takeIf { it.isNotEmpty() }
        } catch (_: IOException) {
            operation?.throwIfCancelled()
            null
        } catch (_: UserException) {
            null
        }
    }

    private companion object {
        const val MAX_SIZE = 16 shl 20
        const val NAME_LENGTH = 32
        const val RETRY_MISSING = 14L * 24 * 60 * 60 * 1000
    }
}
