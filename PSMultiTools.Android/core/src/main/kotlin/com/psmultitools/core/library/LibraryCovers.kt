package com.psmultitools.core.library

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.imaging.Pictures
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import java.io.IOException

/**
 * Finds a picture for the entries of a library: the icon in the backup or a cover from the internet. It can be used from several threads.
 * @param usesInternet Asked every time, because the user can switch it off.
 */
class LibraryCovers(private val scanner: LibraryScanner, private val cache: CoverCache, private val ps5: Ps5Covers = Ps5Covers(), private val usesInternet: () -> Boolean) {
    /** The picture as PNG, JPG or WebP, null when there is none. */
    fun find(entry: LibraryEntry, operation: Operation? = null): ByteArray? {
        val isOnline = usesInternet()
        if (isOnline && entry.prefersOnlineCover) online(entry.covers, operation)?.let { return it }
        icon(entry)?.let { return it }
        if (!isOnline) return null
        if (!entry.prefersOnlineCover) online(entry.covers, operation)?.let { return it }
        return if (entry.console == ConsoleId.PS5) ps5.find(entry.id, operation)?.let { online(listOf(it), operation) } else null
    }

    private fun online(addresses: List<String>, operation: Operation?): ByteArray? = cache.find(addresses, operation)?.let(::displayable)

    private fun icon(entry: LibraryEntry): ByteArray? = try {
        scanner.readIcon(entry)?.let(::displayable)
    } catch (_: IOException) {
        null
    } catch (_: UserException) {
        null
    }

    private fun displayable(picture: ByteArray): ByteArray? = try {
        Pictures.toDisplayable(picture)
    } catch (_: UserException) {
        null // Some servers send a page instead of an error.
    }
}
