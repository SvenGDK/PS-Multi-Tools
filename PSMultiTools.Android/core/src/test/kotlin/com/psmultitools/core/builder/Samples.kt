package com.psmultitools.core.builder

import com.psmultitools.core.extract.TestPackages
import com.psmultitools.core.io.parseHex
import com.psmultitools.core.io.putI32be
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.putU16le
import com.psmultitools.core.io.sha1

/** Files with generated content. The C# program that made the expected values has the same functions. */
internal object Samples {
    private val words = listOf("block", "image", "folder", "table", "key", "number", "package", "sector", "console", "entry", "place", "size", "file", "name", "value", "list")

    /** Bytes that cannot be packed. */
    fun random(count: Int, place: Long = 0): ByteArray = TestPackages.random(count, place)

    fun text(count: Int, seed: Int): ByteArray {
        val text = StringBuilder(count + 100)
        var i = 0
        while (text.length < count) {
            val n = i % 400
            text.append(words[(n * n + n / 9 + seed) % 16])
            text.append(if (n % 97 == 96) " ${i * 31 + seed}.\n" else if (n % 13 == 12) " ${(n * 31 + seed) % 499}.\n" else if (n % 5 == 0) ", " else " ")
            i++
        }
        return text.substring(0, count).toByteArray(Charsets.US_ASCII)
    }

    /** Runs, repeated parts, numbers, words and noise one after the other. */
    fun mixed(count: Int, seed: Int): ByteArray {
        var state = seed.toLong()
        fun next(limit: Int): Int {
            state += -0x61c8864680b583ebL
            var z = state
            z = (z xor (z ushr 30)) * -0x40a7b892e31b1a47L
            z = (z xor (z ushr 27)) * -0x6b2fb644ecceee15L
            return ((z xor (z ushr 31)) ushr 33).toInt() % limit
        }
        val words = "the quick brown fox jumps over a lazy dog and "
        val data = ByteArray(count)
        val symbols = intArrayOf(2, 20, 100, 256)[next(4)]
        var at = 0
        while (at < count) {
            val length = minOf(count - at, 1 + next(if (next(2) == 0) 400 else 20000))
            val kind = next(6)
            val first = next(256)
            val step = 1 + next(8)
            val distance = 1 + next(at + 1)
            for (i in 0 until length) {
                data[at + i] = when {
                    kind == 0 -> first % symbols
                    kind == 1 && distance <= at -> data[at + i - distance].toInt()
                    kind == 2 -> first + i / step * (i % step)
                    kind == 3 -> minOf(next(symbols), next(symbols)) / 2
                    kind == 4 -> words[(i + next(20) / 19) % words.length].code
                    else -> next(symbols)
                }.toByte()
            }
            at += length
        }
        return data
    }

    /** Records of 16 bytes with fields of different kinds. */
    fun records(count: Int, seed: Int): ByteArray {
        val data = ByteArray(count + 16)
        for (i in 0 until count step 16) {
            val n = i / 16 % 211 + i / 40_000 * 50
            data.putI32le(i, (n / 8 + seed * 0.5f).toRawBits())
            data.putI32le(i + 4, if (n % 61 == 0) n else seed)
            data.putU16le(i + 8, n % 50)
            data.putU16le(i + 10, n shr 6)
            data.putI32le(i + 12, n / 3 * 8 + seed)
        }
        return data.copyOf(count)
    }

    /** A sound file with the header of ATRAC9 and any content. With the size 0 it is a WAV file. */
    fun sound(size: Int, seed: Int): ByteArray {
        val file = ByteArray(100 + size)
        "RIFF".toByteArray().copyInto(file)
        file.putI32le(4, file.size - 8)
        "WAVEfmt ".toByteArray().copyInto(file, 8)
        file[16] = 52
        file.putU16le(20, if (size == 0) 1 else 0xFFFE)
        file[22] = 2
        file.putI32le(24, 48000)
        file.putI32le(28, 24000)
        file[33] = 2
        file[36] = 34
        file.putU16le(38, 1024)
        file[40] = 3
        parseHex("D242E147BA368D4D88FC61654F8C836C")!!.copyInto(file, 44)
        file[60] = 1
        parseHex("FE80C04F")!!.copyInto(file, 64)
        "fact".toByteArray().copyInto(file, 72)
        file[76] = 12
        file.putI32le(80, 90000)
        "data".toByteArray().copyInto(file, 92)
        file.putI32le(96, size)
        random(size, seed * 8L).copyInto(file, 100)
        return file
    }

    /** A generated file or empty folder. */
    class Sample(val kind: String, val path: String, val data: ByteArray)

    /** The files of an application. */
    class Case(val name: String, val options: List<String>, val files: List<Sample>)

    /**
     * Reads lists of files. A line has the kind, details such as the size, the seed, the number of files and the path. With several files the number of the file
     * takes the place of "#", and the number of its folder the one of "~". For the kind "is" the content is behind the path.
     */
    fun read(lines: List<String>): List<Case> {
        val cases = ArrayList<Case>()
        var files = ArrayList<Sample>()
        for (line in lines) {
            if (line.isEmpty() || line.startsWith('#')) continue
            if (line.startsWith('[')) {
                val head = line.trim('[', ']').split(' ')
                files = ArrayList()
                cases += Case(head[0], head.drop(1), files)
                continue
            }
            val (kind, spec, seed, countText, path) = line.split(' ', limit = 5)
            if (kind == "is") {
                files += Sample(kind, path.substringBefore('='), path.substringAfter('=').toByteArray())
                continue
            }
            val count = countText.toInt()
            for (i in 0 until count) {
                files += Sample(kind, path.replace("#", "$i").replace("~", if (count == 1) "~" else "${i / 40}"), make(kind, spec, seed.toLong(), count, i))
            }
        }
        return cases
    }

    private fun make(kind: String, spec: String, seed: Long, count: Int, i: Int): ByteArray {
        if (kind == "png") return SamplePng.make(spec, seed.toInt() + i)
        if (kind == "elf" || kind == "self") return SamplePrograms.make("$kind:$spec", seed.toInt() + i)
        val size = spec.substringBefore(':').toInt()
        val length = if (size == 0 || count == 1) size else size + i * 37 % 500
        return when (kind) {
            "text" -> text(length, seed.toInt() + i)
            "records" -> records(length, seed.toInt() + i)
            "mixed" -> mixed(length, seed.toInt() + i)
            "zeros" -> ByteArray(length)
            "folder" -> ByteArray(0)
            "nptitle" -> random(160, seed * 8).also {
                "NPTD".toByteArray().copyInto(it)
                it.putI32be(4, size)
                it.fill(0, 8, 0x20)
                "PPSA00001_00".toByteArray().copyInto(it, 0x10)
            }
            "npbind" -> ByteArray(532).also {
                it.putI32be(0, 0xD294A018.toInt())
                it.putI32be(4, 1)
                it.putI32be(0x0C, 532)
                it.putI32be(0x80, if (size == 0) 0x0010000C else 0x00200008)
                "NPWR00001_00".toByteArray().copyInto(it, 0x84)
                random(20, seed * 8).copyInto(it, 0x200)
            }
            "ucp" -> random(length, seed * 8).also {
                it.putI32be(0, 0xB228C60A.toInt())
                if (spec.endsWith(":right")) {
                    it.fill(0, 0x1C, 0x30)
                    sha1(it).copyInto(it, 0x1C)
                }
            }
            else -> random(length, seed / 8 * 8 + i * 1024)
        }
    }
}
