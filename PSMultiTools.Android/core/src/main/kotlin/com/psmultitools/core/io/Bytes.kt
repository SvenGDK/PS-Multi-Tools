package com.psmultitools.core.io

import java.nio.charset.Charset

fun ByteArray.u8(offset: Int): Int = this[offset].toInt() and 0xFF

fun ByteArray.u16le(offset: Int): Int = u8(offset) or (u8(offset + 1) shl 8)

fun ByteArray.u16be(offset: Int): Int = (u8(offset) shl 8) or u8(offset + 1)

fun ByteArray.i32le(offset: Int): Int = u16le(offset) or (u16le(offset + 2) shl 16)

fun ByteArray.i32be(offset: Int): Int = (u16be(offset) shl 16) or u16be(offset + 2)

fun ByteArray.u32le(offset: Int): Long = i32le(offset).toLong() and 0xFFFFFFFFL

fun ByteArray.u32be(offset: Int): Long = i32be(offset).toLong() and 0xFFFFFFFFL

fun ByteArray.i64le(offset: Int): Long = u32le(offset) or (u32le(offset + 4) shl 32)

fun ByteArray.i64be(offset: Int): Long = (u32be(offset) shl 32) or u32be(offset + 4)

fun ByteArray.putU16le(offset: Int, value: Int) {
    this[offset] = value.toByte()
    this[offset + 1] = (value ushr 8).toByte()
}

fun ByteArray.putU16be(offset: Int, value: Int) {
    this[offset] = (value ushr 8).toByte()
    this[offset + 1] = value.toByte()
}

fun ByteArray.putI32le(offset: Int, value: Int) {
    putU16le(offset, value)
    putU16le(offset + 2, value ushr 16)
}

fun ByteArray.putI32be(offset: Int, value: Int) {
    putU16be(offset, value ushr 16)
    putU16be(offset + 2, value)
}

fun ByteArray.putI64le(offset: Int, value: Long) {
    putI32le(offset, value.toInt())
    putI32le(offset + 4, (value ushr 32).toInt())
}

fun ByteArray.putI64be(offset: Int, value: Long) {
    putI32be(offset, (value ushr 32).toInt())
    putI32be(offset + 4, value.toInt())
}

/** Text up to the first zero byte. */
fun ByteArray.zeroTerminated(offset: Int, maxLength: Int, charset: Charset = Charsets.UTF_8): String {
    if (offset >= size) return ""
    val limit = minOf(size, offset + maxLength)
    var end = offset
    while (end < limit && this[end] != 0.toByte()) end++
    return String(this, offset, end - offset, charset)
}

/** True when the bytes stand at the position. */
fun ByteArray.hasAt(offset: Int, expected: ByteArray): Boolean {
    if (offset < 0 || offset + expected.size > size) return false
    return expected.indices.all { this[offset + it] == expected[it] }
}

fun ByteArray.hasAt(offset: Int, expected: String): Boolean = hasAt(offset, expected.toByteArray(Charsets.ISO_8859_1))

/** First position of the bytes, -1 when they do not occur. */
fun ByteArray.indexOf(expected: ByteArray, from: Int = 0, to: Int = size): Int {
    if (expected.isEmpty()) return from
    var i = from
    val last = to - expected.size
    while (i <= last) {
        if (this[i] == expected[0] && hasAt(i, expected)) return i
        i++
    }
    return -1
}

private const val HEX = "0123456789ABCDEF"

fun ByteArray.toHex(offset: Int = 0, count: Int = size - offset): String {
    val text = StringBuilder(count * 2)
    for (i in offset until offset + count) text.append(HEX[u8(i) ushr 4]).append(HEX[u8(i) and 15])
    return text.toString()
}

/** Bytes of a hex text. Null when it has other signs or an odd length. */
fun parseHex(text: String): ByteArray? {
    if (text.length % 2 != 0) return null
    return ByteArray(text.length / 2) { i ->
        val high = Character.digit(text[i * 2], 16)
        val low = Character.digit(text[i * 2 + 1], 16)
        if (high < 0 || low < 0) return null
        (high * 16 + low).toByte()
    }
}

/** 0x0102 becomes "0x00000102". */
fun hex32(value: Long): String = "0x" + (value and 0xFFFFFFFFL).toString(16).uppercase().padStart(8, '0')

fun hex32(value: Int): String = hex32(value.toLong())
