package com.psmultitools.core.extract

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.RandomTarget
import com.psmultitools.core.io.i32le
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.readFully
import com.psmultitools.core.io.u16le
import com.psmultitools.core.io.u32le
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import java.io.EOFException
import java.util.zip.DataFormatException
import java.util.zip.Inflater

/** The tables for the installer of a PS5 package. They are in a ZIP archive behind the container. */
internal class InstallationData private constructor(private val archive: RandomSource, val files: List<Member>) {
    /** A file of the archive. */
    class Member(val path: String, val size: Long, val packedSize: Long, val method: Int, val header: Long)

    fun copyTo(target: RandomTarget, member: Member, operation: Operation) {
        try {
            val head = archive.readAt(member.header, LOCAL_HEADER_SIZE)
            if (head.i32le(0) != LOCAL_HEADER) throw EOFException()
            val start = member.header + LOCAL_HEADER_SIZE + head.u16le(26) + head.u16le(28)
            when (member.method) {
                STORED -> copyStored(target, start, member.size, operation)
                DEFLATED -> inflate(target, start, member, operation)
                else -> throw EOFException()
            }
        } catch (error: EOFException) {
            throw damaged(error)
        } catch (error: DataFormatException) {
            throw damaged(error)
        }
    }

    private fun copyStored(target: RandomTarget, start: Long, size: Long, operation: Operation) {
        val buffer = ByteArray(minOf(size, BUFFER_SIZE).toInt())
        var done = 0L
        while (done < size) {
            operation.throwIfCancelled()
            val count = minOf(buffer.size.toLong(), size - done).toInt()
            archive.readFully(start + done, buffer, 0, count)
            target.write(done, buffer, 0, count)
            done += count
        }
    }

    private fun inflate(target: RandomTarget, start: Long, member: Member, operation: Operation) {
        val inflater = Inflater(true)
        try {
            val input = ByteArray(minOf(member.packedSize, BUFFER_SIZE).toInt() + 1)
            val output = ByteArray(BUFFER_SIZE.toInt())
            var taken = 0L
            var done = 0L
            while (done < member.size) {
                operation.throwIfCancelled()
                val count = inflater.inflate(output)
                target.write(done, output, 0, minOf(count.toLong(), member.size - done).toInt())
                done += count
                if (count > 0) continue
                // The inflater wants one byte behind the data.
                if (inflater.finished() || taken > member.packedSize) throw EOFException()
                val part = minOf(input.size - 1L, member.packedSize - taken).toInt()
                archive.readFully(start + taken, input, 0, part)
                input[part] = 0
                taken += maxOf(part, 1)
                inflater.setInput(input, 0, if (part == 0) 1 else part)
            }
        } finally {
            inflater.end()
        }
    }

    private fun damaged(cause: Exception) = DamagedImageException(t(mark("LibProsperoPkg", "The data behind the container is damaged or not complete.")), cause)

    companion object {
        private const val LOCAL_HEADER = 0x04034B50
        private const val LOCAL_HEADER_SIZE = 30
        private const val ENTRY = 0x02014B50
        private const val ENTRY_SIZE = 46
        private const val END = 0x06054B50
        private const val END_SIZE = 22
        private const val STORED = 0
        private const val DEFLATED = 8
        private const val BUFFER_SIZE = 1L shl 18
        private const val MOST_TABLE_BYTES = 64L shl 20

        /** Reads the list of the archive between [start] and the end of the file. Null when there is no archive. */
        fun read(file: RandomSource, start: Long): InstallationData? {
            if (start <= 0 || start > file.size - END_SIZE) return null
            val archive = ImageRange(file, start, file.size - start)
            // A comment can follow the last record.
            val tail = archive.readAt(maxOf(0, archive.size - END_SIZE - 0xFFFF), minOf(archive.size, END_SIZE + 0xFFFFL).toInt())
            val end = (tail.size - END_SIZE downTo 0).firstOrNull { tail.i32le(it) == END } ?: return null
            val tableSize = tail.u32le(end + 12)
            val tableStart = tail.u32le(end + 16)
            if (tableSize > MOST_TABLE_BYTES || tableStart + tableSize > archive.size) return null
            val table = archive.readAt(tableStart, tableSize.toInt())
            val files = ArrayList<Member>()
            var at = 0
            repeat(tail.u16le(end + 10)) {
                if (at + ENTRY_SIZE > table.size || table.i32le(at) != ENTRY) return null
                val nameSize = table.u16le(at + 28)
                val next = at + ENTRY_SIZE + nameSize + table.u16le(at + 30) + table.u16le(at + 32)
                if (next > table.size) return null
                val name = String(table, at + ENTRY_SIZE, nameSize).replace('\\', '/')
                // Folders have an entry, too.
                if (!name.endsWith("/") && name.isNotEmpty()) files.add(Member(name, table.u32le(at + 24), table.u32le(at + 20), table.u16le(at + 10), table.u32le(at + 42)))
                at = next
            }
            return InstallationData(archive, files)
        }
    }
}
