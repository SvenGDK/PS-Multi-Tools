// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.builder

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomTarget
import com.psmultitools.core.io.TargetStream
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.putU16le
import java.io.OutputStream
import java.util.zip.CRC32

/**
 * Writes the installation data at the end of a debug package: a ZIP archive without compression. Its files:
 *
 *     common/etc/naps_meta_18.dat, 300, 301, 302, 308   see [NapsData]
 *     common/etc/pfsimage.xml                           see [ImageDescription]
 *     common/etc/playgo-chunk.dat                       the same file as in the container
 *     config/<content id>/playgo-chunk.crc              CRC-32C of every 64 KB in front of the archive
 *
 * The console depends on the exact values: "version made by" is 0, there are no extra fields, and the time is always the same.
 * @param start Place of the archive in [target].
 */
internal class InstallationArchive(private val target: RandomTarget, private val start: Long, private val operation: Operation) {
    private class Member(val path: ByteArray, val offset: Long, val size: Long, val checksum: Int)

    /** Counts and hashes what is written. */
    private inner class MemberOutput(private val stream: OutputStream) : OutputStream() {
        val checksum = CRC32()
        var size = 0L

        override fun write(value: Int) = write(byteArrayOf(value.toByte()))

        override fun write(data: ByteArray, offset: Int, count: Int) {
            operation.throwIfCancelled()
            stream.write(data, offset, count)
            checksum.update(data, offset, count)
            size += count
        }
    }

    private val stream = TargetStream(target, start)
    private val members = ArrayList<Member>()

    fun add(path: String, content: ByteArray) = add(path) { it.write(content) }

    /** Adds a file. Its header is written after the content, when size and checksum are known. */
    fun add(path: String, write: (OutputStream) -> Unit) {
        val name = path.toByteArray(Charsets.US_ASCII)
        val offset = stream.position - start
        stream.write(ByteArray(HEADER_SIZE + name.size))
        val output = MemberOutput(stream)
        write(output)
        val member = Member(name, offset, output.size, output.checksum.value.toInt())
        members += member

        val header = ByteArray(HEADER_SIZE + name.size)
        header.putI32le(0, 0x04034B50)
        writeCommon(header, 4, member)
        name.copyInto(header, HEADER_SIZE)
        val end = stream.position
        stream.seek(start + offset)
        stream.write(header)
        stream.seek(end)
    }

    /** Writes the list of all files. */
    fun finish() {
        val list = stream.position - start
        for (member in members) {
            val row = ByteArray(ROW_SIZE + member.path.size)
            row.putI32le(0, 0x02014B50)
            writeCommon(row, 6, member)
            row.putI32le(42, member.offset.toInt())
            member.path.copyInto(row, ROW_SIZE)
            stream.write(row)
        }
        val end = ByteArray(22)
        end.putI32le(0, 0x06054B50)
        end.putU16le(8, members.size)
        end.putU16le(10, members.size)
        end.putI32le(12, (stream.position - start - list).toInt())
        end.putI32le(16, list.toInt())
        stream.write(end)
        stream.flush()
        target.truncate(stream.position)
    }

    /** The part that the header of a file and its row in the list have in common. All files are stored as they are. */
    private fun writeCommon(header: ByteArray, at: Int, member: Member) {
        header.putU16le(at, 20) // needed version: 2.0
        header.putI32le(at + 6, 0x00210000) // 1980-01-01 00:00
        header.putI32le(at + 10, member.checksum)
        header.putI32le(at + 14, member.size.toInt())
        header.putI32le(at + 18, member.size.toInt())
        header.putU16le(at + 22, member.path.size)
    }

    private companion object {
        const val HEADER_SIZE = 30
        const val ROW_SIZE = 46
    }
}
