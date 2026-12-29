package com.psmultitools.core.io

import java.security.MessageDigest
import java.util.zip.CRC32

/** CRC-32, MD5, SHA-1 and SHA-256 of a file. */
data class FileChecksums(val crc32: Long, val md5: String, val sha1: String, val sha256: String) {
    val crc32Text: String get() = crc32.toString(16).uppercase().padStart(8, '0')

    companion object {
        /** Calculates all four values in one pass. */
        fun of(source: RandomSource, operation: Operation): FileChecksums {
            val crc = CRC32()
            val digests = listOf("MD5", "SHA-1", "SHA-256").map { MessageDigest.getInstance(it) }
            val buffer = ByteArray(1 shl 20)
            var done = 0L
            while (done < source.size) {
                val read = source.read(done, buffer)
                if (read <= 0) break
                crc.update(buffer, 0, read)
                digests.forEach { it.update(buffer, 0, read) }
                done += read
                operation.report(done, source.size)
            }
            val (md5, sha1, sha256) = digests.map { it.digest().toHex() }
            return FileChecksums(crc.value, md5, sha1, sha256)
        }
    }
}

fun crc32(data: ByteArray, offset: Int = 0, count: Int = data.size - offset): Long = CRC32().run {
    update(data, offset, count)
    value
}

fun sha256(vararg parts: ByteArray): ByteArray = MessageDigest.getInstance("SHA-256").run {
    parts.forEach { update(it) }
    digest()
}
