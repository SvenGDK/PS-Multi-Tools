package com.psmultitools.core.imaging

/** Reads a JPEG XR stream bit by bit, the highest bit of a byte first. The fast loops keep [bits] and [count] in local variables and write them back. */
internal class JpegXrBitReader(private val data: ByteArray) {
    private var place = 0

    /** The next bits, the first one is the highest. */
    @JvmField var bits = 0L

    /** Number of usable bits in [bits], at least 32 after [refill]. */
    @JvmField var count = 0

    /** The next whole byte that was not used yet. */
    val position: Int get() = place - (count shr 3)

    /** More bits were used than the file has. The reader itself goes on with zeros. */
    val isPastEnd: Boolean get() = position > data.size

    val remaining: Int get() = maxOf(0, data.size - position)

    /** Goes to a place in the file, false when it is outside. */
    fun tryStart(offset: Int): Boolean {
        if (offset !in 0..data.size) return false
        place = offset
        bits = 0
        count = 0
        return true
    }

    fun refill() {
        if (count > 32) return
        val at = place
        val next = if (at > data.size - 4) lastBytes(at)
        else (data[at].toInt() shl 24) or ((data[at + 1].toInt() and 255) shl 16) or ((data[at + 2].toInt() and 255) shl 8) or (data[at + 3].toInt() and 255)
        bits = bits or ((next.toLong() and 0xFFFFFFFFL) shl (32 - count))
        place = at + 4
        count += 32
    }

    /** Reads up to 32 bits. */
    fun read(count: Int): Int {
        if (this.count < count) refill()
        // Two shifts, because a shift by 64 does nothing.
        val value = (bits ushr 1 ushr (63 - count)).toInt()
        bits = bits shl count
        this.count -= count
        return value
    }

    fun readFlag(): Boolean = read(1) != 0

    /** Goes on with the next whole byte. */
    fun align() {
        read(count and 7)
    }

    private fun lastBytes(at: Int): Int {
        var value = 0
        for (i in at until at + 4) value = (value shl 8) or (if (i in data.indices) data[i].toInt() and 255 else 0)
        return value
    }
}
