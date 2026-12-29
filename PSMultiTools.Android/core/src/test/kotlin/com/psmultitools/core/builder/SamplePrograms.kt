package com.psmultitools.core.builder

import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.i64le
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.putI64be
import com.psmultitools.core.io.putI64le
import com.psmultitools.core.io.putU16le
import com.psmultitools.core.io.readAll
import com.psmultitools.core.io.u16le
import com.psmultitools.core.io.u32le
import java.io.ByteArrayOutputStream

/**
 * Programs with generated content: ELF files, and signed ones in the forms of several tools. The C# program that made the expected values has the same function.
 */
internal object SamplePrograms {
    private const val LOAD = 1L
    private const val DYNAMIC = 2L
    private const val MODULE_DATA = 0x61000000L
    private const val RELRO = 0x61000010L
    private const val COMMENT = 0x6FFFFF00L
    private const val VERSION = 0x6FFFFF01L

    /** @param spec "elf:kind:size" or "self:kind of the ELF file:form:size". */
    fun make(spec: String, seed: Int): ByteArray {
        val parts = spec.split(':')
        return if (parts[0] == "elf") elf(parts[1], parts[2].toInt(), seed) else self(elf(parts[1], parts[3].toInt(), seed), parts[2], seed)
    }

    private fun elf(kind: String, size: Int, seed: Int): ByteArray {
        // Type, system, ABI version and processor.
        val (type, system, abi, machine) = when (kind) {
            "prx" -> listOf(0xFE18, 9, 2, 0x3E)
            "stub" -> listOf(0xFE0C, 9, 3, 0x3E)
            "homebrew" -> listOf(3, 0, 0, 0x3E)
            "plain" -> listOf(0, 3, 1, 0)
            "gpu" -> listOf(2, 0x64, 0, 0xE0)
            "arm" -> listOf(2, 0, 0, 0xB7)
            "object" -> listOf(1, 0, 0, 0x3E)
            else -> listOf(0xFE10, 9, 2, 0x3E)
        }
        val isSimple = kind == "homebrew" || kind == "plain"
        val segments = ArrayList<Pair<Long, ByteArray>>()
        if (kind == "many") {
            for (i in 0 until 700) segments += LOAD to Samples.random(16, i * 16L)
        } else {
            segments += LOAD to Samples.text(size * 5 / 8, seed)
            segments += RELRO to Samples.records(size / 16, seed)
            segments += DYNAMIC to Samples.random(0x200, 800)
            segments += LOAD to Samples.records(size / 4, seed + 1)
            if (!isSimple) segments += MODULE_DATA to Samples.random(0x101, 1600)
            segments += LOAD to ByteArray(0)
            if (!isSimple && kind != "noversion") {
                segments += COMMENT to Samples.text(0x33, 4)
                segments += VERSION to record("libSceSample", 0x0500000000000000 + seed) + record("libc", 0x0403000000000000)
            }
        }
        val table = ByteArray(64 + segments.size * 56)
        "\u007FELF".toByteArray(Charsets.US_ASCII).copyInto(table)
        table[4] = if (kind == "bits") 1 else 2
        table[5] = if (kind == "big") 2 else 1
        table[6] = 1
        table[7] = system.toByte()
        table[8] = abi.toByte()
        table.putU16le(0x10, type)
        table.putU16le(0x12, machine)
        table.putI32le(0x14, 1)
        table.putI64le(0x18, 0x1230)
        table.putI64le(0x20, if (kind == "place") 0x80 else 0x40)
        table.putU16le(0x34, 64)
        table.putU16le(0x36, if (kind == "headers") 0x20 else 0x38)
        table.putU16le(0x38, if (kind == "count") 0xFFFF else segments.size)
        val file = ByteArrayOutputStream()
        file.write(table)
        var versionStart = 0
        segments.forEachIndexed { i, (segment, data) ->
            // Large segments start at a page. The small ones at the end follow directly.
            if (data.size >= 0x1000 && kind != "many") while (file.size() % 0x1000 != 0) file.write(0)
            val row = 64 + i * 56
            table.putI32le(row, segment.toInt())
            table.putI32le(row + 4, if (segment == LOAD) 5 else 4)
            for (place in intArrayOf(0x08, 0x10, 0x18)) table.putI64le(row + place, file.size().toLong())
            table.putI64le(row + 0x20, if (kind == "none") 0 else data.size.toLong())
            table.putI64le(row + 0x28, data.size + 0x100L)
            table.putI64le(row + 0x30, 0x4000)
            if (segment == VERSION) versionStart = file.size()
            file.write(data)
        }
        if (kind == "homebrew") file.write(Samples.text(100, 9))
        val result = file.toByteArray()
        table.copyInto(result)
        return when (kind) {
            "cut" -> result.copyOf(result.size * 3 / 5)
            "cutversion" -> result.copyOf(versionStart + 5)
            "short" -> result.copyOf(100)
            else -> result
        }
    }

    private fun record(name: String, version: Long): ByteArray {
        val data = ByteArray(5 + name.length + 1 + 16)
        data.putU16le(2, data.size - 4)
        data[4] = 8
        "$name:".toByteArray(Charsets.US_ASCII).copyInto(data, 5)
        data.putI64be(data.size - 16, version)
        data.putI64be(data.size - 8, version)
        return data
    }

    private fun self(elf: ByteArray, form: String, seed: Int): ByteArray {
        if (form == "right" || form == "older" || form == "type" || form == "ps4") {
            val signed = SignedProgram.sign(MemorySource(elf), null, Operation()).open(MemorySource(elf)).readAll()
            if (form == "older") byteArrayOf(0x4F, 0x15, 0x3D, 0x1D).copyInto(signed)
            if (form == "type") signed[0x0B] = 0
            if (form == "ps4") signed[0x20 + signed.u16le(0x18) * 0x20 + 8] = 0
            return signed
        }

        // The form of another tool: less metadata, and places at multiples of 16 KB.
        val headers = 64 + elf.u16le(0x38) * 56
        val segments = ArrayList<Pair<Int, ByteArray>>()
        var version = ByteArray(0)
        for (i in 0 until elf.u16le(0x38)) {
            val row = 64 + i * 56
            val place = elf.i64le(row + 0x08).toInt()
            val data = elf.copyOfRange(place, place + elf.i64le(row + 0x20).toInt())
            if (data.isEmpty()) continue
            when (elf.u32le(row)) {
                VERSION -> version = data
                LOAD, MODULE_DATA, RELRO, COMMENT -> segments += i to data
            }
        }
        val entries = segments.size * 2
        val elfStart = 0x20 + entries * 0x20
        val extended = elfStart + headers + 15 and 15.inv()
        val headerSize = extended + 0x40 + 0x30
        val metaSize = entries * 0x50 + 0x200
        val start = ByteArray(headerSize + metaSize)
        byteArrayOf(0x4F, 0x15, 0x3D, 0x1D, 0, 1, 1, 0x12, 1, 1, 0, 0).copyInto(start)
        start.putU16le(0x0C, if (form == "header") 0xFFFF else headerSize)
        start.putU16le(0x0E, metaSize)
        start.putU16le(0x18, if (form == "table") 0xFFFF else entries)
        start.putU16le(0x1A, 0x22)
        val file = ByteArrayOutputStream()
        file.write(start)
        fun addEntry(number: Int, flags: Long, size: Int) {
            val row = 0x20 + number * 0x20
            start.putI64le(row, flags)
            start.putI64le(row + 8, file.size().toLong())
            start.putI64le(row + 16, size.toLong())
            start.putI64le(row + 24, size.toLong())
        }
        segments.forEachIndexed { i, (number, data) ->
            while (file.size() % 0x4000 != 0) file.write(0)
            addEntry(i * 2, (i * 2L + 1 shl 20) or 0x10004, 0x20)
            file.write(Samples.random(0x20, 240))
            addEntry(i * 2 + 1, (number.toLong() shl 20) or 0x2804 or (if (form == "encrypted") 2 else if (form == "packed") 8 else 0), data.size)
            file.write(data)
        }
        start.putI64le(0x10, file.size().toLong())
        if (form == "aligned") while (file.size() % 16 != 0) file.write(0)
        if (form != "noversion") file.write(version)
        if (form == "garbage") file.write(ByteArray(7))
        elf.copyInto(start, elfStart, 0, headers)
        val authority = when (form) {
            "rights" -> 0x4800000000000010
            "zero" -> 0
            "library" -> 0x3100000000000002
            else -> 0x3100000000000001
        }
        start.putI64le(extended, authority)
        start.putI64le(extended + 8, if (form == "retail") 8 else 1)
        start.putI64le(extended + 0x10, 0x0100000000000000)
        start.putI64le(extended + 0x18, 0x0403000000000000 + seed)
        Samples.random(0x20, 320).copyInto(start, extended + 0x20)
        if (form == "rights") {
            val rights = headerSize + (entries + 1) * 0x50
            start.putI64le(rights, 0x88)
            Samples.random(0x88, 4000).copyInto(start, rights + 8)
        }
        val result = file.toByteArray()
        start.copyInto(result)
        if (form == "noelf") result[elfStart] = 0
        return if (form == "cut") result.copyOf(result.size * 3 / 5) else result
    }
}
