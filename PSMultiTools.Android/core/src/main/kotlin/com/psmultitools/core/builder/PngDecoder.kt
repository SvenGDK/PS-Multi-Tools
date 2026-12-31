// Based on LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.builder

import com.psmultitools.core.imaging.Picture
import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.i32be
import com.psmultitools.core.io.u8
import com.psmultitools.core.io.u16be
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import java.io.ByteArrayInputStream
import java.io.EOFException
import java.io.InputStream
import java.io.SequenceInputStream
import java.util.Collections
import java.util.zip.InflaterInputStream
import kotlin.math.abs

/**
 * Reads PNG pictures for the DDS versions of icon0.png, pic0.png, pic1.png and pic2.png. All color types, bit depths and filters work, also transparency and
 * interlaced pictures. The result has the exact colors of the file, which the decoder of the system does not give for transparent pixels.
 */
internal class PngDecoder private constructor(private val file: ByteArray) {
    private var width = 0
    private var height = 0
    private var bitDepth = 0
    private var colorType = -1
    private var interlace = 0
    private var palette: ByteArray? = null
    private var paletteAlpha: ByteArray? = null
    private var transparentColor: ByteArray? = null

    /** Samples of a pixel. */
    private var channels = 0

    private fun decode(): Picture {
        if (file.size < SIGNATURE.size || SIGNATURE.indices.any { file[it] != SIGNATURE[it] }) throw FormatException(t(mark("LibProsperoPkg", "This is not a PNG picture.")))
        val data = readChunks()
        if (width <= 0 || height <= 0) throw FormatException(t(mark("LibProsperoPkg", "The PNG picture has no pixels.")))
        if (colorType == INDEXED && palette == null) throw FormatException(t(mark("LibProsperoPkg", "The PNG picture has no palette.")))
        checkBitDepth()
        channels = when (colorType) {
            COLOR -> 3
            GRAY_ALPHA -> 2
            COLOR_ALPHA -> 4
            else -> 1
        }
        if (data.sumOf { it.size.toLong() } < 2) throw FormatException(t(mark("LibProsperoPkg", "The PNG picture has no data.")))
        // The console has no larger pictures than 3840 x 2160, and one that fills the memory of the app cannot be used either. A pixel needs 4 bytes.
        if (width.toLong() * height > minOf(Runtime.getRuntime().maxMemory() / 3, Int.MAX_VALUE.toLong()) / 4) {
            throw FormatException(t(mark("LibProsperoPkg", "The PNG picture is too large.")))
        }

        val pixels = IntArray(width * height)
        val streams = data.map { ByteArrayInputStream(file, it.start, it.size) }
        InflaterInputStream(SequenceInputStream(Collections.enumeration(streams))).buffered(1 shl 16).use { input ->
            when (interlace) {
                0 -> decodePass(input, width, height, 0, 0, 1, 1, pixels)
                1 -> for (i in 0 until 7) {
                    val passWidth = (width - PASS_LEFT[i] + PASS_STEP_X[i] - 1) / PASS_STEP_X[i]
                    val passHeight = (height - PASS_TOP[i] + PASS_STEP_Y[i] - 1) / PASS_STEP_Y[i]
                    if (passWidth > 0 && passHeight > 0) decodePass(input, passWidth, passHeight, PASS_LEFT[i], PASS_TOP[i], PASS_STEP_X[i], PASS_STEP_Y[i], pixels)
                }
                else -> throw FormatException(t(mark("LibProsperoPkg", "The PNG picture has an unknown order of its lines.")))
            }
            readToEnd(input)
        }
        return Picture(width, height, pixels)
    }

    private class Part(val start: Int, val size: Int)

    /** Reads everything in front of the pixels and returns the places of the packed ones. */
    private fun readChunks(): List<Part> {
        val data = ArrayList<Part>()
        var hasHeader = false
        var position = SIGNATURE.size
        while (position + 8 <= file.size) {
            val size = file.i32be(position)
            val type = String(file, position + 4, 4, Charsets.ISO_8859_1)
            val start = position + 8
            if (size < 0 || start.toLong() + size + 4 > file.size) throw FormatException(t(mark("LibProsperoPkg", "The PNG picture is not complete.")))
            when (type) {
                "IHDR" -> {
                    if (size < 13) throw FormatException(t(mark("LibProsperoPkg", "The header of the PNG picture is damaged.")))
                    width = file.i32be(start)
                    height = file.i32be(start + 4)
                    bitDepth = file.u8(start + 8)
                    colorType = file.u8(start + 9)
                    if (file.u8(start + 10) != 0) throw FormatException(t(mark("LibProsperoPkg", "The PNG picture has an unknown compression.")))
                    if (file.u8(start + 11) != 0) throw FormatException(t(mark("LibProsperoPkg", "The PNG picture has an unknown filter.")))
                    interlace = file.u8(start + 12)
                    hasHeader = true
                }
                "PLTE" -> palette = file.copyOfRange(start, start + size)
                "tRNS" -> if (colorType == INDEXED) paletteAlpha = file.copyOfRange(start, start + size) else transparentColor = file.copyOfRange(start, start + size)
                "IDAT" -> data += Part(start, size)
                "IEND" -> break
            }
            // The checksum behind the data is not used.
            position = start + size + 4
        }
        if (!hasHeader) throw FormatException(t(mark("LibProsperoPkg", "The PNG picture has no header.")))
        return data
    }

    private fun checkBitDepth() {
        val isPossible = when (colorType) {
            GRAY -> bitDepth == 1 || bitDepth == 2 || bitDepth == 4 || bitDepth == 8 || bitDepth == 16
            INDEXED -> bitDepth == 1 || bitDepth == 2 || bitDepth == 4 || bitDepth == 8
            COLOR, GRAY_ALPHA, COLOR_ALPHA -> bitDepth == 8 || bitDepth == 16
            else -> false
        }
        if (!isPossible) {
            throw FormatException(t(mark("LibProsperoPkg", "The PNG picture has {0} bits, which is not possible for the color type {1}."), bitDepth, colorType))
        }
    }

    /** Reads the complete picture or one of the seven passes of an interlaced one. */
    private fun decodePass(input: InputStream, passWidth: Int, passHeight: Int, left: Int, top: Int, stepX: Int, stepY: Int, pixels: IntArray) {
        val bits = bitDepth * channels
        val bytes = maxOf(1, bits / 8)
        val rowSize = ((passWidth.toLong() * bits + 7) / 8).toInt()
        var above = ByteArray(rowSize)
        var row = ByteArray(rowSize)
        for (y in 0 until passHeight) {
            val filter = input.read()
            if (filter < 0) throw FormatException(t(mark("LibProsperoPkg", "The PNG picture is not complete.")))
            var done = 0
            while (done < rowSize) {
                val read = input.read(row, done, rowSize - done)
                if (read <= 0) throw FormatException(t(mark("LibProsperoPkg", "The PNG picture is not complete.")))
                done += read
            }
            undoFilter(filter, row, above, bytes)
            writeRow(row, passWidth, (top + y * stepY) * width + left, stepX, pixels)
            row = above.also { above = row }
        }
    }

    /** The checksum at the end of the packed data shows whether it is damaged. A picture without its end has all of its pixels, so it can be used. */
    private fun readToEnd(input: InputStream) {
        val rest = ByteArray(1 shl 16)
        var size = 0L
        while (true) {
            val read = try {
                input.read(rest)
            } catch (_: EOFException) {
                break
            }
            if (read < 0) break
            size += read
            if (size > Int.MAX_VALUE) throw FormatException(t(mark("LibProsperoPkg", "The PNG picture is too large.")))
        }
    }

    private fun undoFilter(filter: Int, row: ByteArray, above: ByteArray, bytes: Int) {
        when (filter) {
            0 -> {}
            1 -> for (i in bytes until row.size) row[i] = (row[i] + row[i - bytes]).toByte()
            2 -> for (i in row.indices) row[i] = (row[i] + above[i]).toByte()
            3 -> {
                for (i in 0 until minOf(bytes, row.size)) row[i] = (row[i] + (above.u8(i) shr 1)).toByte()
                for (i in bytes until row.size) row[i] = (row[i] + ((row.u8(i - bytes) + above.u8(i)) shr 1)).toByte()
            }
            4 -> {
                for (i in 0 until minOf(bytes, row.size)) row[i] = (row[i] + above[i]).toByte()
                for (i in bytes until row.size) row[i] = (row[i] + predict(row.u8(i - bytes), above.u8(i), above.u8(i - bytes))).toByte()
            }
            else -> throw FormatException(t(mark("LibProsperoPkg", "The PNG picture has the unknown filter {0}."), filter))
        }
    }

    /** The one of three neighbors that is nearest to the value that they suggest. */
    private fun predict(left: Int, above: Int, corner: Int): Int {
        val a = abs(above - corner)
        val b = abs(left - corner)
        val c = abs(left + above - 2 * corner)
        return if (a <= b && a <= c) left else if (b <= c) above else corner
    }

    private fun writeRow(row: ByteArray, count: Int, start: Int, step: Int, pixels: IntArray) {
        if (bitDepth == 8 && colorType == COLOR_ALPHA) {
            for (x in 0 until count) pixels[start + x * step] = colorOf(row.u8(x * 4 + 3), row.u8(x * 4), row.u8(x * 4 + 1), row.u8(x * 4 + 2))
        } else if (bitDepth == 8 && colorType == COLOR && transparentColor == null) {
            for (x in 0 until count) pixels[start + x * step] = colorOf(255, row.u8(x * 3), row.u8(x * 3 + 1), row.u8(x * 3 + 2))
        } else {
            for (x in 0 until count) pixels[start + x * step] = readPixel(row, x)
        }
    }

    private fun readPixel(row: ByteArray, x: Int): Int {
        val first = sample(row, x * channels)
        return when (colorType) {
            GRAY -> {
                val gray = toByte(first)
                val isTransparent = transparentColor?.let { it.size >= 2 && it.u16be(0) == first } ?: false
                colorOf(if (isTransparent) 0 else 255, gray, gray, gray)
            }
            INDEXED -> {
                val colors = palette!!
                val alpha = paletteAlpha?.let { if (first < it.size) it.u8(first) else 255 } ?: 255
                if (first * 3 + 2 < colors.size) colorOf(alpha, colors.u8(first * 3), colors.u8(first * 3 + 1), colors.u8(first * 3 + 2)) else colorOf(alpha, 0, 0, 0)
            }
            GRAY_ALPHA -> {
                val gray = toByte(first)
                colorOf(toByte(sample(row, x * 2 + 1)), gray, gray, gray)
            }
            COLOR -> {
                val green = sample(row, x * 3 + 1)
                val blue = sample(row, x * 3 + 2)
                val isTransparent = transparentColor?.let { it.size >= 6 && it.u16be(0) == first && it.u16be(2) == green && it.u16be(4) == blue } ?: false
                colorOf(if (isTransparent) 0 else 255, toByte(first), toByte(green), toByte(blue))
            }
            else -> colorOf(toByte(sample(row, x * 4 + 3)), toByte(first), toByte(sample(row, x * 4 + 1)), toByte(sample(row, x * 4 + 2)))
        }
    }

    /** Samples with less than 8 bits start with the highest bits of a byte. */
    private fun sample(row: ByteArray, index: Int): Int = when (bitDepth) {
        8 -> row.u8(index)
        16 -> row.u16be(index * 2)
        else -> {
            val bit = index * bitDepth
            (row.u8(bit shr 3) shr (8 - bitDepth - (bit and 7))) and ((1 shl bitDepth) - 1)
        }
    }

    /** A sample in the range from 0 to 255. */
    private fun toByte(value: Int): Int = when (bitDepth) {
        16 -> value shr 8
        4 -> value * 0x11
        2 -> value * 0x55
        1 -> value * 0xFF
        else -> value
    }

    private fun colorOf(alpha: Int, red: Int, green: Int, blue: Int) = (alpha shl 24) or (red shl 16) or (green shl 8) or blue

    companion object {
        private val SIGNATURE = byteArrayOf(0x89.toByte(), 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A)

        // Color types.
        private const val GRAY = 0
        private const val COLOR = 2
        private const val INDEXED = 3
        private const val GRAY_ALPHA = 4
        private const val COLOR_ALPHA = 6

        // The first column and row of each pass of an interlaced picture, and the distance to the next ones.
        private val PASS_LEFT = intArrayOf(0, 4, 0, 2, 0, 1, 0)
        private val PASS_TOP = intArrayOf(0, 0, 4, 0, 2, 0, 1)
        private val PASS_STEP_X = intArrayOf(8, 8, 4, 4, 2, 2, 1)
        private val PASS_STEP_Y = intArrayOf(8, 8, 8, 4, 4, 2, 2)

        /** Fails with a [FormatException] or an error of the decompression when the picture is damaged. */
        fun decode(file: ByteArray): Picture = PngDecoder(file).decode()
    }
}
