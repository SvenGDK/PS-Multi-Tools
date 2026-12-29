package com.psmultitools.core.discs

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.asInputStream
import com.psmultitools.core.io.toHex
import java.io.EOFException
import java.io.File
import java.security.MessageDigest
import java.util.concurrent.CopyOnWriteArrayList
import java.util.zip.GZIPInputStream

/** Test data. The lists with expected results come from the desktop program, which created its input in the same way. */
internal object Samples {
    fun noise(seed: Int, count: Int): ByteArray {
        var state = seed.toLong() * -0x61c8864680b583ebL + 1
        return ByteArray(count) {
            state = state * 6364136223846793005L + 1442695040888963407L
            (state ushr 56).toByte()
        }
    }

    /** Blocks of 2048 bytes: zeros, noise, a repeated text, noise with few values. */
    fun mixed(seed: Int, count: Int): ByteArray {
        val data = noise(seed, count)
        val text = "The quick brown fox $seed jumps over the lazy dog. ".toByteArray()
        for (i in 0 until count) {
            when ((i / 2048 + seed) % 4) {
                0 -> data[i] = 0
                2 -> data[i] = text[i % text.size]
                3 -> data[i] = (data[i].toInt() and 3).toByte()
            }
        }
        return data
    }

    /** Lines with numbers: every place is different, but the data can be compressed well. */
    fun numbers(first: Int, count: Int): ByteArray {
        val text = StringBuilder(count + 8)
        var i = first
        while (text.length < count) text.append((i++).toString().padStart(7, '0')).append('\n')
        return text.substring(0, count).toByteArray()
    }

    /** Complete sectors around blocks of 2048 bytes. */
    fun raw(iso: ByteArray, mode: Int, size: Int = 2352, firstSector: Int = 150): ByteArray {
        val count = iso.size / 2048
        val raw = ByteArray(count * size)
        for (i in 0 until count) {
            val start = i * size
            raw.fill(-1, start + 1, start + 11)
            Msf.writeBcd(raw, start + 12, (i + firstSector).toLong())
            raw[start + 15] = mode.toByte()
            if (mode == 2) {
                raw[start + 18] = 8
                raw[start + 22] = 8
            }
            System.arraycopy(iso, i * 2048, raw, start + if (mode == 2) 24 else 16, 2048)
        }
        return raw
    }

    /** A file of the test resources. Files that end with ".gz" are expanded. */
    fun resource(name: String): ByteArray {
        val stream = Samples::class.java.getResourceAsStream("/discs/$name") ?: error("$name is missing")
        return (if (name.endsWith(".gz")) GZIPInputStream(stream) else stream).use { it.readBytes() }
    }

    /** The lines of a text file. Git may have changed how they end. */
    fun lines(name: String): List<String> = String(resource(name)).trimEnd('\r', '\n').lines()

    /** Lines "key=value" with the results of the desktop program. */
    fun expected(name: String): Map<String, String> = lines(name).associate { line ->
        val cut = line.indexOf('=')
        line.substring(0, cut) to expand(line.substring(cut + 1))
    }

    private fun expand(text: String): String {
        val result = StringBuilder(text.length)
        var i = 0
        while (i < text.length) {
            val c = text[i++]
            result.append(if (c != '\\') c else when (val mark = text[i++]) { 'n' -> '\n'; 'r' -> '\r'; else -> mark })
        }
        return result.toString()
    }

    fun sha1(data: ByteArray): String = MessageDigest.getInstance("SHA-1").digest(data).toHex()

    fun sha1(source: RandomSource): String {
        val digest = MessageDigest.getInstance("SHA-1")
        val buffer = ByteArray(1 shl 16)
        source.use {
            val stream = it.asInputStream()
            while (true) digest.update(buffer, 0, stream.read(buffer).takeIf { read -> read > 0 } ?: break)
        }
        return digest.digest().toHex()
    }

    /** Name, size and SHA-1 of files. */
    fun describe(files: List<StorageFile>): String = files.joinToString("\n") { "${it.name} ${it.size} ${sha1(it.open())}" }

    /** The result of an action, or the message of its error. */
    fun attempt(action: () -> String): String = try {
        action()
    } catch (error: UserException) {
        "! " + error.message
    } catch (_: EOFException) {
        "! end"
    }

    fun text(file: StorageFile): String = String((file as com.psmultitools.core.io.DiskFile).file.readBytes())

    /** An operation that keeps the lines of its log. */
    fun logged(): Pair<Operation, MutableList<String>> = CopyOnWriteArrayList<String>().let { lines -> Operation { lines += it } to lines }

    fun File.with(name: String, data: ByteArray): File = File(this, name).also {
        it.absoluteFile.parentFile!!.mkdirs()
        it.writeBytes(data)
    }
}
