package com.psmultitools.core.imaging

/**
 * The picture with sides of at most [maxSide] pixels, made smaller by a whole number. Android refuses to draw very large pictures.
 * Colors count as much as they can be seen, so transparent parts leave no dark edges.
 */
fun Picture.smaller(maxSide: Int): Picture {
    val step = (maxOf(width, height) + maxSide - 1) / maxSide
    if (step <= 1) return this
    val newWidth = maxOf(1, width / step)
    val newHeight = maxOf(1, height / step)
    val pixels = IntArray(newWidth * newHeight)
    for (y in 0 until newHeight) {
        for (x in 0 until newWidth) {
            var alpha = 0L
            var red = 0L
            var green = 0L
            var blue = 0L
            var count = 0
            for (row in y * step until minOf(y * step + step, height)) {
                for (i in row * width + x * step until row * width + minOf(x * step + step, width)) {
                    val pixel = argb[i]
                    val part = pixel ushr 24
                    alpha += part
                    red += (pixel ushr 16 and 255) * part
                    green += (pixel ushr 8 and 255) * part
                    blue += (pixel and 255) * part
                    count++
                }
            }
            if (alpha == 0L) continue
            fun mean(sum: Long) = ((sum + alpha / 2) / alpha).toInt()
            pixels[y * newWidth + x] = (((alpha + count / 2) / count).toInt() shl 24) or (mean(red) shl 16) or (mean(green) shl 8) or mean(blue)
        }
    }
    return Picture(newWidth, newHeight, pixels)
}
