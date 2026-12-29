package com.psmultitools.core.builder

import com.psmultitools.core.extract.KrakenDecoder
import com.psmultitools.core.extract.KrakenResult
import com.psmultitools.core.extract.TestPackages
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Test

/** Packs blocks with the same content as the C# library did. */
class KrakenEncoderTest {
    @Test
    fun `blocks are the same as those of the desktop program and can be read again`() {
        val decoder = KrakenDecoder()
        // The encoder writes into the buffer that the decoder reads.
        val encoder = KrakenEncoder(decoder.packed)
        for (line in BuildData.lines("blocks.txt")) {
            val parts = line.split(' ')
            val size = parts[0].toInt()
            val data = Samples.mixed(size, parts[1].toInt())
            data.copyInto(encoder.data)
            encoder.encode(size)
            val hash = TestPackages.hash(decoder.packed.copyOf(encoder.size)).take(16)
            assertEquals(line, "$size ${parts[1]} ${encoder.size} ${encoder.firstSize} ${encoder.flags} ${encoder.streamSizes.joinToString("+")} $hash")

            val again = ByteArray(size)
            assertEquals(line, KrakenResult.Success, decoder.decode(encoder.size, encoder.firstSize, encoder.flags, again, 0, size))
            assertArrayEquals(line, data, again)
        }
    }
}
