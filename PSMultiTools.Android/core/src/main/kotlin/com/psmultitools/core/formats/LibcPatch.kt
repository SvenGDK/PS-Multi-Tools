package com.psmultitools.core.formats

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.RandomTarget
import com.psmultitools.core.io.TargetStream
import com.psmultitools.core.io.copyTo
import com.psmultitools.core.io.indexOf
import com.psmultitools.core.io.readUpTo

/**
 * Lets libc.prx of newer games start on firmware 6.xx: the import of one function that the firmware does not have is replaced by another one.
 * Imports are stored as text with the hashed name of the function.
 */
object LibcPatch {
    private val missing = "4h6F1LLbTiw#A#B".toByteArray()
    private val replacement = "IWIBBdTHit4#A#B".toByteArray()
    private const val BLOCK = 1 shl 18

    fun isApplied(library: RandomSource, operation: Operation = Operation()): Boolean = find(library, missing, operation).isEmpty() && find(library, replacement, operation).isNotEmpty()

    /** Writes the changed library and returns the number of changed places. */
    fun apply(library: RandomSource, target: RandomTarget, operation: Operation): Int {
        val places = find(library, missing, operation)
        TargetStream(target).use { library.copyTo(it, operation) }
        for (place in places) target.write(place, replacement)
        return places.size
    }

    private fun find(library: RandomSource, text: ByteArray, operation: Operation): List<Long> {
        val places = ArrayList<Long>()
        var position = 0L
        while (position + text.size <= library.size) {
            operation.throwIfCancelled()
            val block = library.readUpTo(position, BLOCK)
            val at = block.indexOf(text, 0, block.size)
            // The text can begin in one block and end in the next one.
            if (at >= 0) places += position + at
            position += if (at >= 0) at + text.size else maxOf(1, block.size - text.size + 1)
        }
        return places
    }
}
