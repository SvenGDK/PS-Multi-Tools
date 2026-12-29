package com.psmultitools.core.formats

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.i32le
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.putU16le
import com.psmultitools.core.io.readAll
import com.psmultitools.core.io.u16le
import com.psmultitools.core.io.u32le
import com.psmultitools.core.io.u8
import com.psmultitools.core.io.zeroTerminated
import com.psmultitools.core.text.t
import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException

/** How a value is stored. The numbers are the format codes of the file. */
enum class SfoType(val code: Int) {
    /** Text or data without a zero byte at the end. Save data uses it. */
    TextUnterminated(0x0004),

    /** UTF-8 text with a zero byte at the end. */
    Text(0x0204),

    /** 32-bit number. */
    Number(0x0404),
}

/** One parameter of a PARAM.SFO. Entries never change, [SfoFile.set] replaces them. */
class SfoEntry internal constructor(val key: String, val type: SfoType, internal val bytes: ByteArray, val length: Int) {
    /** Size of the field in bytes, including the zero byte of a text. */
    val maxLength: Int get() = bytes.size

    val isNumber: Boolean get() = type == SfoType.Number

    /** The used bytes as they are in the file, including the zero byte of a text. */
    val data: ByteArray get() = bytes.copyOf(length)

    /** True for values that are no text, for example the PARAMS block of save data. */
    val isData: Boolean get() = !isNumber && type != SfoType.Text && isBinary(trimmed())

    /** The value as text. Numbers are decimal. */
    val text: String
        get() = when (type) {
            SfoType.Number -> number.toString()
            SfoType.Text -> bytes.zeroTerminated(0, length)
            SfoType.TextUnterminated -> trimmed().toString(Charsets.UTF_8)
        }

    /** The value of a number, 0 for texts. */
    val number: Long get() = if (isNumber) bytes.u32le(0) else 0

    override fun toString(): String = "$key = $text"

    private fun trimmed(): ByteArray {
        var end = length
        while (end > 0 && bytes[end - 1] == 0.toByte()) end--
        return bytes.copyOf(end)
    }

    /** Control characters other than tabs and line breaks, or bytes that are no UTF-8, show that a value is no text. */
    private fun isBinary(data: ByteArray): Boolean {
        if (data.indices.any { i -> data.u8(i) < 32 && data.u8(i) !in setOf(9, 10, 13) }) return true
        return try {
            Charsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(data))
            false
        } catch (_: CharacterCodingException) {
            true
        }
    }
}

/**
 * PARAM.SFO of PS3, PS4, PSP and PS Vita. Unknown parameters, their order and the field sizes stay as they are,
 * so an unchanged file is written back byte for byte.
 */
class SfoFile private constructor(private val version: Int, private val list: MutableList<SfoEntry>) {
    constructor() : this(CURRENT_VERSION, mutableListOf())

    val entries: List<SfoEntry> get() = list

    /** The console the parameters belong to, or null when nothing tells it. */
    val console: ConsoleId? get() = SfoKeys.consoleOf(this)

    fun find(key: String): SfoEntry? = list.firstOrNull { it.key == key }

    /** The value as text, "" when the key is missing. */
    fun text(key: String): String = find(key)?.text.orEmpty()

    /** The value of a number, null when the key is missing or holds a text. */
    fun number(key: String): Long? = find(key)?.takeIf { it.isNumber }?.number

    /**
     * Sets a text. Existing keys keep their place, type and field size, new keys are sorted in. Fails when the text does not fit into the field.
     * @param maxLength Field size in bytes. Without it the present size counts, or the usual size of the key.
     */
    fun set(key: String, text: String, maxLength: Int? = null, type: SfoType? = null) {
        val kind = type ?: find(key)?.takeIf { !it.isNumber }?.type ?: SfoType.Text
        require(kind != SfoType.Number) { "Numbers are set with the other method." }
        val bytes = text.toByteArray()
        setData(key, if (kind == SfoType.Text) bytes + 0 else bytes, maxLength, kind)
    }

    /** Sets a 32-bit number. Negative numbers are stored as their unsigned value. */
    fun set(key: String, number: Long) {
        if (number !in Int.MIN_VALUE.toLong()..0xFFFFFFFFL) throw UserException(t("{0}: {1} is not a 32-bit number.", key, number))
        put(SfoEntry(key, SfoType.Number, ByteArray(4).also { it.putI32le(0, number.toInt()) }, 4))
    }

    /** Sets the bytes of a value, for data that is no text. */
    fun setData(key: String, data: ByteArray, maxLength: Int? = null, type: SfoType = SfoType.TextUnterminated) {
        val size = maxLength ?: find(key)?.takeIf { !it.isNumber }?.maxLength ?: maxOf(SfoKeys.usualLength(key, console) ?: 0, aligned(data.size))
        if (data.size > size) {
            val zero = if (type == SfoType.Text) 1 else 0
            throw UserException(t("{0} is too long: {1} bytes, but the field holds only {2}. Letters outside of A to Z need more than one byte.", key, data.size - zero, size - zero))
        }
        put(SfoEntry(key, type, data.copyOf(size), data.size))
    }

    /** Changes the name of a parameter and keeps its value. */
    fun rename(key: String, newKey: String) {
        val entry = find(key) ?: return
        if (key == newKey) return
        checkKey(newKey)
        if (find(newKey) != null) throw UserException(t("{0} already exists.", newKey))
        list.remove(entry)
        put(SfoEntry(newKey, entry.type, entry.bytes, entry.length))
    }

    fun remove(key: String): Boolean = list.removeAll { it.key == key }

    fun toBytes(): ByteArray {
        val keyTable = HEADER_SIZE + list.size * INDEX_SIZE
        val valueTable = aligned(keyTable + list.sumOf { it.key.toByteArray().size + 1 })
        val data = ByteArray(valueTable + list.sumOf { aligned(it.maxLength) })
        data.putI32le(0, MAGIC)
        data.putI32le(4, version)
        data.putI32le(8, keyTable)
        data.putI32le(12, valueTable)
        data.putI32le(16, list.size)
        var key = 0
        var value = 0
        list.forEachIndexed { i, entry ->
            val index = HEADER_SIZE + i * INDEX_SIZE
            data.putU16le(index, key)
            data.putU16le(index + 2, entry.type.code)
            data.putI32le(index + 4, entry.length)
            data.putI32le(index + 8, entry.maxLength)
            data.putI32le(index + 12, value)
            val name = entry.key.toByteArray()
            name.copyInto(data, keyTable + key)
            key += name.size + 1
            entry.bytes.copyInto(data, valueTable + value)
            value += aligned(entry.maxLength)
        }
        return data
    }

    /** A copy that can be changed without touching this file. */
    fun copy(): SfoFile = SfoFile(version, list.toMutableList())

    private fun put(entry: SfoEntry) {
        checkKey(entry.key)
        val index = list.indexOfFirst { it.key == entry.key }
        if (index >= 0) {
            list[index] = entry
            return
        }
        // The consoles expect the keys in alphabetical order.
        val next = list.indexOfFirst { it.key > entry.key }
        list.add(if (next < 0) list.size else next, entry)
    }

    companion object {
        private const val MAGIC = 0x46535000
        private const val CURRENT_VERSION = 0x0101
        private const val HEADER_SIZE = 20
        private const val INDEX_SIZE = 16
        private const val MAX_FILE_SIZE = 4 shl 20

        fun load(file: StorageFile): SfoFile {
            if (file.size > MAX_FILE_SIZE) throw UserException(t("{0} is too large for a PARAM.SFO file.", file.name))
            return file.open().use { parse(it.readAll()) }
        }

        fun parse(data: ByteArray): SfoFile {
            if (data.size < HEADER_SIZE || data.i32le(0) != MAGIC) throw FormatException(t("This is not a PARAM.SFO file."))
            val keys = data.u32le(8)
            val values = data.u32le(12)
            val count = data.u32le(16)
            if (HEADER_SIZE + count * INDEX_SIZE > data.size || keys > data.size || values > data.size) throw damaged()

            val entries = mutableListOf<SfoEntry>()
            for (i in 0 until count.toInt()) {
                val index = HEADER_SIZE + i * INDEX_SIZE
                val keyOffset = keys + data.u16le(index)
                val code = data.u16le(index + 2)
                val used = data.u32le(index + 4)
                var size = data.u32le(index + 8)
                val offset = values + data.u32le(index + 12)
                val type = SfoType.entries.firstOrNull { it.code == code } ?: SfoType.TextUnterminated
                if (type == SfoType.Number) size = maxOf(size, 4)
                if (keyOffset >= data.size || used > size || size > MAX_FILE_SIZE || offset + used > data.size || (type == SfoType.Number && offset + 4 > data.size)) throw damaged()
                val field = ByteArray(size.toInt())
                data.copyInto(field, 0, minOf(offset, data.size.toLong()).toInt(), minOf(offset + size, data.size.toLong()).toInt())
                entries += SfoEntry(data.zeroTerminated(keyOffset.toInt(), data.size), type, field, used.toInt())
            }
            return SfoFile(data.i32le(4), entries)
        }

        /** Like [parse], but null for data that is no PARAM.SFO. */
        fun tryParse(data: ByteArray): SfoFile? = try {
            parse(data)
        } catch (_: UserException) {
            null
        }

        private fun checkKey(key: String) {
            if (key.length !in 1..255 || !key.all { it in 'A'..'Z' || it in 'a'..'z' || it in '0'..'9' || it in "_-." }) {
                throw UserException(t("\"{0}\" is not a valid parameter name. Use capital letters, digits and _.", key))
            }
        }

        private fun aligned(size: Int): Int = (size + 3) and 3.inv()

        private fun damaged() = FormatException(t("The PARAM.SFO file is damaged."))
    }
}
