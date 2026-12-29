package com.psmultitools.core.packages

import com.psmultitools.core.formats.SfoFile
import com.psmultitools.core.io.AesEcb
import com.psmultitools.core.io.parseHex
import com.psmultitools.core.io.putI32be
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.io.putI64be
import com.psmultitools.core.io.u8
import java.io.ByteArrayOutputStream
import java.util.Base64
import java.util.zip.Deflater
import javax.crypto.Cipher
import javax.crypto.spec.IvParameterSpec
import javax.crypto.spec.SecretKeySpec

/**
 * Small packages for the PS Vita with noise as content. pkg2zip 2.6 extracted all of them to the same files as the class here,
 * and the checksums in the test keep them as they were then.
 */
internal object VitaSamples {
    const val GAME = "EP0001-PCSB00001_00-SAMPLEGAME000001"
    const val ADDON = "EP0001-PCSB00001_00-ADDCONT000000001"
    const val THEME = "EP0001-PCSB00009_00-SAMPLETHEME00001"
    const val MOBILE = "EP0001-NPOA00001_00-0000000000000000"
    const val PSP = "EP0001-ULES00001_00-SAMPLEDISC000001"
    const val PS1 = "EP0001-NPEE00001_00-SAMPLEPS1GAME001"

    /** The content of a disc: text, repeats and noise, so all forms of compressed blocks are in it. */
    val disc: ByteArray by lazy {
        val out = ByteArrayOutputStream()
        out.write(ByteArray(0x8000))
        out.write("CD001 This is not a game. ".repeat(2000).toByteArray())
        out.write(TestData.noise(3, 70_000))
        val words = "a walk along the river bank with seven small dogs and one large cat".split(' ')
        var seed = 11
        while (out.size() < 300_000) {
            seed = seed * 1664525 + 1013904223
            out.write((words[(seed ushr 24) % words.size] + if (seed and 0x10000 == 0) " " else "\n").toByteArray())
        }
        for (i in 0 until 40_000) out.write(i / 300)
        out.toByteArray().let { it.copyOf((it.size + 2047) / 2048 * 2048) }
    }

    val app: ByteArray by lazy { vita(0x15, 2, GAME, "gd") }
    val update: ByteArray by lazy { vita(0x15, 3, GAME, "gp") }
    val addOn: ByteArray by lazy { vita(0x16, 3, ADDON, "ac") }
    val theme: ByteArray by lazy { vita(0x1F, 4, THEME, "th") }

    val mobile: ByteArray by lazy {
        NpBuilder(0x18, 2, MOBILE).apply {
            folder("contents")
            folder("contents/Application")
            file("contents/Application/app.exe", TestData.noise(21, 5000))
            file("contents/Application/app.info", TestData.noise(22, 77))
            folder("contents/runtime")
            file("contents/runtime/keystone.bin", TestData.noise(23, 96))
        }.build(null)
    }

    val pspGame: ByteArray by lazy {
        NpBuilder(0x07, 1, PSP).apply {
            file("PARAM.SFO", sfo("CATEGORY" to "PP", "TITLE" to "Sample: a disc?"))
            file("ICON0.PNG", TestData.noise(24, 900))
            folder("USRDIR")
            folder("USRDIR/CONTENT")
            file("USRDIR/CONTENT/EBOOT.PBP", program(PspBuilder.discImage(disc, 16, PSP), "ULES-00001"), isPspData = true)
            file("USRDIR/CONTENT/DOCUMENT.DAT", TestData.noise(25, 500), isPspData = true)
            file("USRDIR/CONTENT/PSP-KEY.EDAT", PspBuilder.edat(TestData.noise(26, 16)), isPspData = true)
            file("USRDIR/CONTENT/DLC/level.edat", PspBuilder.edat(TestData.noise(27, 1234)), isPspData = true)
            file("USRDIR/CONTENT/DLC/plain.bin", TestData.noise(28, 321), isPspData = true)
        }.build(null)
    }

    /** An update has its program under another name, and no disc. */
    val pspUpdate: ByteArray by lazy {
        NpBuilder(0x07, 1, PSP).apply {
            file("PARAM.SFO", sfo("CATEGORY" to "PG", "TITLE" to "Sample update"))
            file("USRDIR/CONTENT/PBOOT.PBP", program(TestData.noise(29, 700), "ULES00001"), isPspData = true)
        }.build(null)
    }

    val pspTheme: ByteArray by lazy {
        val theme = ("\u0000PTF".toByteArray(Charsets.ISO_8859_1) + ByteArray(4) + "Sample theme".toByteArray()).copyOf(600)
        NpBuilder(0x09, 1, PSP).apply { file("SAMPLE.PTF", PspBuilder.edat(theme), isPspData = true) }.build(null)
    }

    val ps1Game: ByteArray by lazy {
        NpBuilder(0x06, 1, PS1).apply {
            file("PARAM.SFO", sfo("CATEGORY" to "1P", "TITLE" to "Sample PS1"))
            file("USRDIR/CONTENT/DOCUMENT.DAT", TestData.noise(31, 2000), isPspData = true)
            file("USRDIR/CONTENT/EBOOT.PBP", program(PspBuilder.ps1Disc("PSISOIMG0000", 0x400), "SLES00001"), isPspData = true)
            file("USRDIR/CONTENT/texture.enc", TestData.noise(32, 640), isPspData = true)
            file("USRDIR/ISO.BIN.EDAT", TestData.noise(33, 100))
        }.build(null)
    }

    /** A license for a game, as text. */
    fun license(contentId: String, size: Int = 512, dictionary: ByteArray? = null): String = pack(licenseData(contentId, size), dictionary)

    /** Content of a license. Real ones have many zeros, too. */
    fun licenseData(contentId: String, size: Int = 512): ByteArray {
        val data = TestData.noise(41, 300).copyOf(size)
        contentId.toByteArray().copyOf(0x30).copyInto(data, if (size == 512) 0x10 else 0x50)
        return data
    }

    fun pack(data: ByteArray, dictionary: ByteArray? = null): String {
        val deflater = Deflater(9)
        dictionary?.let { deflater.setDictionary(it) }
        deflater.setInput(data)
        deflater.finish()
        val packed = ByteArray(4096)
        return Base64.getEncoder().encodeToString(packed.copyOf(deflater.deflate(packed)))
    }

    fun sfo(vararg values: Pair<String, String>): ByteArray = SfoFile().apply { for ((key, value) in values) set(key, value) }.toBytes()

    private fun vita(type: Int, key: Int, contentId: String, category: String): ByteArray {
        val sfo = sfo("APP_VER" to "01.00", "CATEGORY" to category, "CONTENT_ID" to contentId, "TITLE" to "Sample: Vita / game", "TITLE_ID" to contentId.substring(7, 16))
        return NpBuilder(type, key, contentId).apply {
            folder("sce_sys")
            folder("sce_sys/package")
            file("sce_sys/package/digs.bin", TestData.noise(5, 1000))
            file("sce_sys/param.sfo", sfo)
            file("sce_sys/icon0.png", TestData.noise(6, 3001))
            folder("data")
            folder("data/empty")
            file("data/\u6E2C\u8A66 file.bin", TestData.noise(7, 70_001))
            file("data/nothing.bin", ByteArray(0))
            file("eboot.bin", TestData.noise(8, 40_000))
        }.build(sfo)
    }

    fun program(disc: ByteArray, discId: String): ByteArray {
        val parts = listOf(sfo("DISC_ID" to discId, "TITLE" to "Program"), TestData.noise(51, 333), ByteArray(0), ByteArray(0), TestData.noise(52, 50), ByteArray(0), TestData.noise(53, 1000), disc)
        val out = ByteArrayOutputStream()
        val head = ByteArray(0x28)
        head.putI32be(0, 0x00504250)
        head.putI32le(4, 0x10000)
        var place = 0x28
        val padded = parts.mapIndexed { i, part ->
            // The disc starts at a multiple of 16.
            head.putI32le(8 + i * 4, place)
            val end = if (i == 6) (place + part.size + 15) / 16 * 16 else place + part.size
            part.copyOf(end - place).also { place = end }
        }
        out.write(head)
        padded.forEach { out.write(it) }
        return out.toByteArray()
    }
}

/** Builds a PKG for PS Vita, PSP or PS1. */
internal class NpBuilder(private val contentType: Int, private val key: Int, private val contentId: String) {
    private class Item(val name: String, val data: ByteArray?, val isPspData: Boolean)

    private val items = mutableListOf<Item>()

    fun folder(name: String) {
        items += Item(name, null, false)
    }

    fun file(name: String, data: ByteArray, isPspData: Boolean = false) {
        items += Item(name, data, isPspData)
    }

    fun build(sfo: ByteArray?): ByteArray {
        val tableSize = items.size * 32
        var place = tableSize
        val names = items.map { item -> place.also { place += aligned(item.name.toByteArray().size + 1) } }
        val namesEnd = place
        val places = items.map { item -> place.also { place += aligned(item.data?.size ?: 0) } }
        val data = ByteArray(place)
        val used = arrayOfNulls<ByteArray>(place / 16)
        val counter = TestData.noise(99, 16)
        val main = when (key) {
            1 -> PSP_KEY
            else -> AesEcb(VITA_KEYS[key - 2], decrypt = false).process(counter)
        }
        fun use(start: Int, size: Int, by: ByteArray) {
            for (block in start / 16 until (start + size + 15) / 16) used[block] = by
        }
        use(0, tableSize, main)
        items.forEachIndexed { i, item ->
            val row = i * 32
            val name = item.name.toByteArray()
            data.putI32be(row, names[i])
            data.putI32be(row + 4, name.size)
            data.putI64be(row + 8, places[i].toLong())
            data.putI64be(row + 16, (item.data?.size ?: 0).toLong())
            data[row + 24] = if (item.isPspData) 0x90.toByte() else 0x80.toByte()
            data[row + 27] = if (item.data == null) 4 else 3
            name.copyInto(data, names[i])
            item.data?.copyInto(data, places[i])
            // Every file of a package for the PSP can use the key of the PS3 or of the PSP.
            val itemKey = if (key == 1 && !item.isPspData) PS3_KEY else main
            use(names[i], name.size + 1, itemKey)
            use(places[i], item.data?.size ?: 0, itemKey)
        }
        for (by in listOf(main, PS3_KEY)) {
            val encrypted = Cipher.getInstance("AES/CTR/NoPadding").run {
                init(Cipher.ENCRYPT_MODE, SecretKeySpec(by, "AES"), IvParameterSpec(counter))
                doFinal(data)
            }
            for (block in used.indices) if ((used[block] ?: main) === by) encrypted.copyInto(data, block * 16, block * 16, block * 16 + 16)
        }

        val values = mutableListOf(1 to number(2), 2 to number(contentType), 3 to number(0), 0x0D to number(0) + number(namesEnd) + ByteArray(32))
        val valuesStart = 0x280
        val sfoStart = 0x400
        if (sfo != null) values += 0x0E to number(sfoStart) + number(sfo.size) + number(0) + number(0x03600000) + ByteArray(40)
        val dataStart = 0x1000
        val tail = TestData.noise(77, 0x1E0) + ByteArray(0x20)
        val head = ByteArray(dataStart)
        head.putI32be(0, 0x7F504B47)
        head.putI32be(4, 0x80000002.toInt())
        head.putI32be(8, valuesStart)
        head.putI32be(12, values.size)
        head.putI32be(16, 0xC0)
        head.putI32be(20, items.size)
        head.putI64be(0x18, (dataStart + data.size + tail.size).toLong())
        head.putI64be(0x20, dataStart.toLong())
        head.putI64be(0x28, data.size.toLong())
        contentId.toByteArray().copyInto(head, 0x30)
        TestData.noise(98, 16).copyInto(head, 0x60)
        counter.copyInto(head, 0x70)
        head.putI32be(0xC0, 0x7F657874)
        head.putI32be(0xE4, if (key == 1) 1 else 0xC0000000.toInt() or key)
        var at = valuesStart
        for ((id, value) in values) {
            head.putI32be(at, id)
            head.putI32be(at + 4, value.size)
            value.copyInto(head, at + 8)
            at += 8 + value.size
        }
        sfo?.copyInto(head, sfoStart)
        return head + data + tail
    }

    private fun aligned(size: Int) = (size + 15) / 16 * 16

    private fun number(value: Int) = ByteArray(4).also { it.putI32be(0, value) }

    private companion object {
        val PS3_KEY = parseHex("2E7B71D7C9C9A14EA3221F188828B8F8")!!
        val PSP_KEY = parseHex("07F2C68290B50D2C33818D709B60E62B")!!
        val VITA_KEYS = listOf("E31A70C9CE1DD72BF3C0622963F2ECCB", "423ACA3A2BD5649F9686ABAD6FD8801F", "AF07FD59652527BAF13389668B17D9EA").map { parseHex(it)!! }
    }
}

/** Builds the protected files of the PSP. It chooses the keys last, so everything in front of them can have any content. */
internal object PspBuilder {
    private val KEY_38 = parseHex("12468D7E1C42209BBA5426835EB03303")!!
    private val KEY_63 = parseHex("9C9B1372F8C640CF1C62F5D592DDB582")!!

    /** The key behind the signed bytes that makes the stream start as if signature and key were zeros. */
    private fun keyFor(header: ByteArray, signed: Int, isImage: Boolean): ByteArray {
        val key = AesEcb(KEY_38, decrypt = false).process(PspProtection.macOf(header, signed))
        return if (isImage) AesEcb(KEY_63, decrypt = false).process(key) else key
    }

    private fun stream(seed: ByteArray) = PspProtection.streamOf(ByteArray(16), AesEcb(KEY_38, decrypt = false).process(ByteArray(16)), seed)

    fun edat(content: ByteArray): ByteArray {
        val start = TestData.noise(61, 0x90)
        start[0x0C] = 0x90.toByte()
        val header = TestData.noise(62, 0x90)
        "\u0000PGD".toByteArray(Charsets.ISO_8859_1).copyInto(header)
        header.putI32le(4, 1)
        header.putI32le(8, 1)
        header.putI32le(0x44, content.size)
        header.putI32le(0x48, 0x400)
        header.putI32le(0x4C, 0x90)
        val data = content.copyOf((content.size + 15) / 16 * 16)
        stream(header.copyOfRange(0x30, 0x40)).process(0, data, 0, data.size)
        stream(header.copyOfRange(0x10, 0x20)).process(0, header, 0x30, 0x30)
        keyFor(header, 0x70, isImage = false).copyInto(header, 0x70)
        return start + header + data + ByteArray(16)
    }

    fun ps1Disc(magic: String, place: Int): ByteArray {
        val data = TestData.noise(63, 0x2000)
        magic.toByteArray().copyOf(16).copyInto(data)
        "\u0000PGD".toByteArray(Charsets.ISO_8859_1).copyInto(data, place)
        data.putI32le(place + 4, 1)
        data.putI32le(place + 8, 1)
        return data
    }

    /** A disc image with compressed blocks, stored ones, ones stored inside of the compression, and one without encryption. */
    fun discImage(disc: ByteArray, sectorsPerBlock: Int, contentId: String): ByteArray {
        val blockSize = sectorsPerBlock * 2048
        val header = TestData.noise(64, 0x100)
        "NPUMDIMG".toByteArray().copyInto(header)
        header.putI32le(8, 0x01000001)
        header.putI32le(0x0C, sectorsPerBlock)
        contentId.toByteArray().copyOf(0x30).copyInto(header, 0x10)
        header.putI32le(0x54, 0)
        header.putI32le(0x64, disc.size / 2048 + 1)
        header.putI32le(0x6C, 0x100)
        val stream = stream(header.copyOfRange(0xA0, 0xB0))
        stream.process(0, header, 0x40, 0x60)
        keyFor(header, 0xC0, isImage = true).copyInto(header, 0xC0)

        val count = (disc.size + blockSize - 1) / blockSize
        val table = TestData.noise(65, count * 32)
        val blocks = ByteArrayOutputStream()
        for (i in 0 until count) {
            val plain = disc.copyOfRange(i * blockSize, minOf(disc.size, (i + 1) * blockSize)).copyOf(blockSize)
            var data = LzrcEncoder().encode(plain).let { it.copyOf((it.size + 15) / 16 * 16) }
            if (data.size >= blockSize) data = plain
            val place = 0x100 + table.size + blocks.size()
            val isPlain = i % 5 == 1
            if (!isPlain) stream.process(place / 16, data, 0, data.size)
            val row = IntArray(8) { table.copyOfRange(i * 32 + it * 4, i * 32 + it * 4 + 4).let { b -> b.u8(0) or (b.u8(1) shl 8) or (b.u8(2) shl 16) or (b.u8(3) shl 24) } }
            row[4] = place xor row[2] xor row[3]
            row[5] = data.size xor row[1] xor row[2]
            row[6] = (if (isPlain) 4 else 0) xor row[0] xor row[3]
            for (k in 0..7) table.putI32le(i * 32 + k * 4, row[k])
            blocks.write(data)
        }
        return header + table + blocks.toByteArray()
    }
}

/** Packs with LZRC. The tests need it, because nobody else has written a program that does it. */
internal class LzrcEncoder(private val shift: Int = 5) {
    private val out = ByteArrayOutputStream()
    private var low = 0L
    private var range = -1
    private var cache = -1
    private var waiting = 0
    private val literals = ByteArray(8 * 256) { HALF }
    private val matches = ByteArray(8 * 8) { HALF }
    private val lengths = ByteArray(8 * 31) { HALF }
    private val distanceBits = ByteArray(9 * 39) { HALF }
    private val distances = ByteArray(18 * 8) { HALF }

    /** A block without compression. */
    fun store(data: ByteArray): ByteArray = ByteArray(5).also {
        it[0] = 0x80.toByte()
        it.putI32be(1, data.size)
    } + data

    fun encode(data: ByteArray): ByteArray {
        out.write(shift)
        val latest = HashMap<Int, Int>()
        var state = 0
        var position = 0
        var last = 0
        fun keyAt(i: Int) = data.u8(i) or (data.u8(i + 1) shl 8)
        while (position < data.size) {
            // The last place with the same two bytes is good enough here.
            val place = if (position + 1 < data.size) latest.put(keyAt(position), position) else null
            var length = 0
            if (place != null) while (length < 255 && position + length < data.size && data[place + length] == data[position + length]) length++
            val distance = position - (place ?: 0)
            val isUseful = length >= 2 && distance < 1 shl 18 && (length > 3 || distance < 256)
            if (!isUseful) {
                bit(matches, state * 8, 0)
                if (state > 0) state--
                tree(literals, (last ushr shift and 7) * 256, 256 + data.u8(position), 8)
                last = data.u8(position++)
                continue
            }
            bit(matches, state * 8, 1)
            writeLength(length - 1, state, position)
            val lengthBits = bitsOf(length - 1)
            val bits = bitsOf(distance)
            if (length - 1 > 2) tree(distanceBits, lengthBits * 39 + 7, 44 + bits, bitsOf(44 + bits)) else tree(distanceBits, lengthBits * 39, 8 + bits, 3)
            if (bits > 0) number(distances, bits * 8, distance, bits)
            position += length
            last = data.u8(position - 1)
            state = 6 + (position + 1 and 1)
        }
        bit(matches, state * 8, 1)
        writeLength(255, state, position)
        repeat(5) { shift() }
        return out.toByteArray()
    }

    private fun writeLength(length: Int, state: Int, position: Int) {
        val bits = bitsOf(length)
        for (i in 0 until bits) bit(matches, state * 8 + 1 + i, 1)
        if (bits < 7) bit(matches, state * 8 + 1 + bits, 0)
        if (bits > 0) number(lengths, state * 31 + (bits - 1) * 4 + (position shl (bits - 1) and 3), length, bits)
    }

    private fun bitsOf(value: Int): Int = 31 - value.countLeadingZeroBits()

    private fun tree(model: ByteArray, start: Int, value: Int, bits: Int) {
        for (i in bits - 1 downTo 0) bit(model, start + (value ushr (i + 1)), value ushr i and 1)
    }

    private fun number(model: ByteArray, start: Int, value: Int, bits: Int) {
        var left = bits
        fun next() = value ushr --left and 1
        for (i in 0 until minOf(bits - 3, 2)) bit(model, start + 3, next())
        if (bits > 5) {
            refill()
            repeat(bits - 5) {
                range = range ushr 1
                if (next() == 0) low += range.toLong() and 0xFFFFFFFFL
            }
        }
        for (i in 0 until minOf(bits, 3)) bit(model, start + i, next())
    }

    private fun bit(model: ByteArray, index: Int, value: Int) {
        refill()
        val chance = model.u8(index)
        val bound = (range ushr 8) * chance
        if (value == 1) {
            range = bound
            model[index] = (chance - (chance shr 3) + 31).toByte()
        } else {
            low += bound.toLong() and 0xFFFFFFFFL
            range -= bound
            model[index] = (chance - (chance shr 3)).toByte()
        }
    }

    private fun refill() {
        if (range ushr 24 != 0) return
        shift()
        range = range shl 8
    }

    /** Writes the highest byte as soon as no carry can change it anymore. */
    private fun shift() {
        if (low < 0xFF000000L || low > 0xFFFFFFFFL) {
            val carry = (low ushr 32).toInt()
            if (cache >= 0) out.write(cache + carry)
            repeat(waiting) { out.write(0xFF + carry) }
            waiting = 0
            cache = (low ushr 24 and 0xFF).toInt()
        } else {
            waiting++
        }
        low = low and 0x00FFFFFFL shl 8
    }

    private companion object {
        const val HALF: Byte = -0x80
    }
}
