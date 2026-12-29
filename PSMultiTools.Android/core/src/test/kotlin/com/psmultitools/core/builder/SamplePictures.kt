package com.psmultitools.core.builder

import com.psmultitools.core.imaging.Picture

/** Pictures with generated content. The C# program that made the expected values has the same function. */
internal object SamplePictures {
    /** The kinds with "+" at the end have transparent pixels. */
    fun make(kind: String, width: Int, height: Int, seed: Int): Picture {
        var state = seed.toUInt() * 2654435761u + 1u
        fun next(): UInt {
            state = state xor (state shl 13)
            state = state xor (state shr 17)
            state = state xor (state shl 5)
            return state
        }

        val pixels = IntArray(width * height)
        val steps = List(12) { next() shr 8 }
        val colors = MutableList(4) { 0u }
        val name = kind.trimEnd('+')
        for (y in 0 until height) {
            for (x in 0 until width) {
                // Red is in the lowest byte.
                var color = 0u
                when (name) {
                    "noise" -> color = next()
                    "soft", "smooth" -> for (k in 0 until 4) {
                        val wave = (x.toUInt() * (steps[k] % 700u) + y.toUInt() * (steps[k + 4] % 700u) + steps[k + 8]) shr 6 and 511u
                        var value = if (wave > 255u) 511u - wave else wave
                        if (name == "soft") value = minOf(255u, value + (next() shr 29))
                        color = color or (value shl 8 * k)
                    }
                    "colors" -> {
                        // Every block of 16 x 16 pixels has its own four colors.
                        if (x % 16 == 0) for (k in 0 until 4) colors[k] = steps[k] * (x / 16 + 1).toUInt() * 40503u + steps[k + 4] * (y / 16 + 1).toUInt() * 30011u
                        color = colors[((next() shr 28) % ((x / 16 % 3).toUInt() + 2u)).toInt()]
                    }
                    "lines" -> color = (if (((x * 3 + y * 5).toUInt() + (next() shr 31)) % 17u < 8u) steps[0] else steps[1]) * 257u
                    // Few colors with soft edges, like letters.
                    "text" -> color = (if ((x * 7 + y * 3) % 23 < 4) 255u else if ((x * 7 + y * 3) % 23 < 7) 128u else 16u) * 0x01010101u
                }
                val alpha = if (kind.endsWith('+')) color shr 24 else 255u
                pixels[y * width + x] = ((alpha shl 24) or (color and 255u shl 16) or (color and 0xFF00u) or (color shr 16 and 255u)).toInt()
            }
        }
        return Picture(width, height, pixels)
    }

    /** Red, green, blue and alpha of every pixel. */
    fun bytesOf(picture: Picture): ByteArray {
        val bytes = ByteArray(picture.argb.size * 4)
        picture.argb.forEachIndexed { i, color ->
            bytes[i * 4] = (color shr 16).toByte()
            bytes[i * 4 + 1] = (color shr 8).toByte()
            bytes[i * 4 + 2] = color.toByte()
            bytes[i * 4 + 3] = (color ushr 24).toByte()
        }
        return bytes
    }
}
