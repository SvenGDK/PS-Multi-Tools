package com.psmultitools.core.usb

import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.putI64le
import com.psmultitools.core.io.putU16le

/** First bytes of file systems and tables of partitions. */
internal object TestVolumes {
    private fun head(name: String) = ByteArray(2048).also {
        name.toByteArray().copyInto(it, 3)
        it.putU16le(510, 0xAA55)
    }

    fun exFat(id: Int): ByteArray = head("EXFAT   ").also { it.putI32le(100, id) }

    fun ntfs(id: Long): ByteArray = head("NTFS    ").also { it.putI64le(72, id) }

    fun fat32(id: Int): ByteArray = fat(id, 67)

    fun fat16(id: Int): ByteArray = fat(id, 39).also { it.putU16le(22, 200) }

    private fun fat(id: Int, offset: Int) = head("MSDOS5.0").also {
        it.putU16le(11, 512)
        it[13] = 8
        it.putU16le(14, 32)
        it[16] = 2
        it[21] = 0xF8.toByte()
        it.putI32le(offset, id)
    }

    fun ext4(id: ByteArray): ByteArray = ByteArray(2048).also {
        it.putU16le(1024 + 56, 0xEF53)
        id.copyInto(it, 1024 + 104)
    }

    /** A sector with up to four partitions: type and first block. */
    fun table(vararg entries: Pair<Int, Int>): ByteArray = ByteArray(512).also { sector ->
        entries.forEachIndexed { i, (type, start) ->
            sector[446 + i * 16 + 4] = type.toByte()
            sector.putI32le(446 + i * 16 + 8, start)
            sector.putI32le(446 + i * 16 + 12, 1000)
        }
        sector.putU16le(510, 0xAA55)
    }

    /** Header and entries of a GPT, starting at block 1. */
    fun gpt(blockSize: Int, vararg starts: Long): ByteArray = ByteArray(blockSize + starts.size * 128).also { data ->
        "EFI PART".toByteArray().copyInto(data)
        data.putI64le(72, 2)
        data.putI32le(80, starts.size)
        data.putI32le(84, 128)
        starts.forEachIndexed { i, start ->
            if (start != 0L) data[blockSize + i * 128] = 1
            data.putI64le(blockSize + i * 128 + 32, start)
        }
    }
}
