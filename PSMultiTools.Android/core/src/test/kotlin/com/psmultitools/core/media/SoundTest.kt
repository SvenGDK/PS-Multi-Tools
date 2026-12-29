package com.psmultitools.core.media

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.i32le
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.u16le
import com.psmultitools.core.sound.Atrac9File
import com.psmultitools.core.sound.PcmReader
import com.psmultitools.core.sound.SampleRange
import com.psmultitools.core.sound.SoundConverter
import com.psmultitools.core.sound.SoundInfo
import com.psmultitools.core.sound.WaveFormat
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.CancellationException

/** The expected values in sounds.txt come from the desktop version. The files have every way to store scale factors, band extensions and spectra. */
class SoundTest {
    private fun sound(name: String) = MemoryFile("$name.at9", resource("$name.at9"))

    private fun wave(file: MemoryFile, format: WaveFormat = WaveFormat.Pcm16): ByteArray = MemoryFolder().let { SoundConverter.toWave(file, it, Operation(), format).bytes() }

    /** The samples of a WAV file with 16 bits. */
    private fun samples(wave: ByteArray, start: Int): ShortArray = ShortArray((wave.size - start) / 2) { wave.u16le(start + it * 2).toShort() }

    private fun readAll(reader: PcmReader, step: Int): ShortArray {
        val values = ArrayList<Short>()
        val buffer = ShortArray(step)
        while (true) {
            val count = reader.read(buffer)
            if (count < 0) return values.toShortArray()
            for (i in 0 until count) values += buffer[i]
        }
    }

    @Test
    fun `decodes every kind of stream like the desktop version`() {
        val rows = table("sounds.txt")
        assertEquals(13, rows.size)
        for ((name, info, samples, pcm16, pcm24, float32) in rows) {
            val file = sound(name)
            assertEquals(name, info, SoundInfo.read(file).toString())
            assertEquals(name, samples.toLong(), SoundInfo.read(file).samples)
            assertEquals("$name 16-bit", pcm16, shortHash(wave(file, WaveFormat.Pcm16)))
            assertEquals("$name 24-bit", pcm24, shortHash(wave(file, WaveFormat.Pcm24)))
            assertEquals("$name float", float32, shortHash(wave(file, WaveFormat.Float32)))
        }
    }

    private operator fun List<String>.component6() = this[5]

    @Test
    fun `reads the same samples in pieces of any size`() {
        for (row in table("sounds.txt")) {
            val file = sound(row[0])
            val expected = wave(file).let { samples(it, if (SoundInfo.read(file).loop == null) 44 else 112) }
            for (step in intArrayOf(1000, 4099, 65536)) PcmReader.open(file).use { reader -> assertArrayEquals("${row[0]} $step", expected, readAll(reader, step)) }
        }
    }

    @Test
    fun `continues at any sample after a jump`() {
        // The random noise of a band extension depends on everything before it, so a sound without extension is needed.
        val file = sound("stereo")
        val expected = samples(wave(file), 44)
        PcmReader.open(file).use { reader ->
            assertEquals(2, reader.channels)
            val buffer = ShortArray(3000)
            for (start in longArrayOf(5000, 0, 767, 768, 769, 10, reader.length - 1500, 4096)) {
                reader.seek(start)
                assertEquals(3000, reader.read(buffer))
                assertArrayEquals("$start", expected.copyOfRange(start.toInt() * 2, start.toInt() * 2 + 3000), buffer)
                assertEquals(start + 1500, reader.position)
            }
            reader.seek(reader.length + 5)
            assertEquals(-1, reader.read(buffer))
            reader.seek(reader.length - 1)
            assertEquals(2, reader.read(buffer))
        }
    }

    @Test
    fun `repeats the loop of the file`() {
        val file = sound("mono")
        val info = SoundInfo.read(file)
        assertEquals(SampleRange(1000, 3999), info.loop)
        val expected = samples(wave(file), 112)
        PcmReader.open(file).use { reader ->
            reader.loop = reader.info.loop
            val buffer = ShortArray(20_000)
            assertEquals(20_000, reader.read(buffer))
            for (i in buffer.indices) assertEquals("$i", expected[if (i < 4000) i else 1000 + (i - 1000) % 3000], buffer[i])
            reader.loop = null
            assertTrue(readAll(reader, 512).size < expected.size)
            reader.loop = SampleRange(10, reader.length)
            assertNull(reader.loop)
        }
    }

    @Test
    fun `plays WAV files with all sample formats`() {
        val file = sound("stereo")
        val folder = MemoryFolder()
        val expected = samples(wave(file), 44)
        for (format in WaveFormat.entries) {
            val wave = Atrac9File.open(file).saveWave(folder, "$format.wav", format, Operation())
            val info = SoundInfo.read(wave)
            assertEquals(listOf("16-bit PCM", "24-bit PCM", "32-bit float")[format.ordinal], info.codec)
            assertEquals(expected.size / 2, info.samples.toInt())
            val actual = PcmReader.open(wave).use { readAll(it, 4096) }
            assertEquals(expected.size, actual.size)
            for (i in actual.indices) assertTrue("$format $i", Math.abs(expected[i] - actual[i]) <= if (format == WaveFormat.Pcm16) 0 else 1)
        }
        // Eight bits have no sign.
        val bytes = byteArrayOf(0, 127, -128, -1)
        val header = folder.file("Pcm16.wav").data.copyOf(44)
        header.putI32le(4, 40)
        header.putI32le(20, 0x00010001)
        header.putI32le(32, 0x00080001)
        header.putI32le(40, 4)
        assertArrayEquals(shortArrayOf(-32768, -256, 0, 32512), PcmReader.open(MemoryFile("a.wav", header + bytes)).use { readAll(it, 9) })
        header.putI32le(20, 0x00010006)
        assertEquals("Format 0006, 1 channel, 48000 Hz, 0:00", SoundInfo.read(MemoryFile("a.wav", header + bytes)).toString())
        assertEquals("a.wav could not be played.", errorOf { PcmReader.open(MemoryFile("a.wav", header + bytes)) })
    }

    @Test
    fun `describes the length in minutes`() {
        val info = SoundInfo("ATRAC9", 2, 48000, 0, 48000L * 84, SampleRange(48000L * 3, 48000L * 80 - 1))
        assertEquals("ATRAC9, 2 channels, 48000 Hz, 1:24, loop from 0:03 to 1:20", info.toString())
        assertEquals(84_000, info.duration)
        assertEquals("sound.wav", SoundConverter.waveName("sound.at9"))
    }

    @Test
    fun `refuses files without sound`() {
        assertEquals("a.at9 is not a WAV or AT9 file.", errorOf { Atrac9File.open(MemoryFile("a.at9", ByteArray(100))) })
        val wave = wave(sound("stereo"))
        assertEquals("a.wav is not an AT9 file.", errorOf { Atrac9File.open(MemoryFile("a.wav", wave)) })
        assertEquals("a.wav has no sound data.", errorOf { SoundInfo.read(MemoryFile("a.wav", wave.copyOf(36))) })
        // A stream that is cut off has only the superframes that are complete.
        val data = resource("stereo.at9")
        val start = data.size - data.i32le(120 - 4).coerceAtMost(data.size)
        assertTrue(start >= 0)
        val short = wave(MemoryFile("a.at9", data.copyOf(data.size / 2)))
        assertArrayEquals(wave.copyOfRange(44, short.size), short.copyOfRange(44, short.size))
        // Zeros after the header must not take long.
        assertEquals("a.wav has no sound data.", errorOf { SoundInfo.read(MemoryFile("a.wav", wave.copyOf(12) + ByteArray(1 shl 24))) })
    }

    @Test
    fun `answers damaged sounds with an error`() {
        for (name in listOf("mono", "stereo-extension", "surround-7")) {
            checkDamaged(resource("$name.at9"), 400) { data -> wave(MemoryFile("a.at9", data)) }
            checkDamaged(resource("$name.at9"), 100) { data -> PcmReader.open(MemoryFile("a.at9", data)).use { readAll(it, 5000) } }
        }
        val folder = MemoryFolder()
        val damaged = resource("stereo.at9").also { it.fill(-1, it.size / 2, it.size) }
        assertEquals("a.at9 is damaged and cannot be decoded.", errorOf { SoundConverter.toWave(MemoryFile("a.at9", damaged), folder, Operation()) })
        assertTrue(folder.entries.isEmpty())
    }

    @Test
    fun `stops when the job is cancelled`() {
        val folder = MemoryFolder()
        val operation = Operation()
        operation.cancel()
        assertThrows(CancellationException::class.java) { SoundConverter.toWave(sound("stereo"), folder, operation) }
        assertTrue(folder.entries.isEmpty())
    }
}
