package com.psmultitools.core.extract

import com.psmultitools.core.io.AesXts
import com.psmultitools.core.io.DiskFile
import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.RandomTarget
import com.psmultitools.core.io.PendingFile
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.i32le
import com.psmultitools.core.io.i64be
import com.psmultitools.core.io.i64le
import com.psmultitools.core.io.putI64le
import com.psmultitools.core.io.sha256
import com.psmultitools.core.io.toHex
import com.psmultitools.core.io.zeroTerminated
import java.io.File
import java.util.zip.GZIPInputStream

/**
 * Packages that the C# program built with LibOrbisPkg and LibProsperoPkg. The resources have them without encryption and without the random bytes
 * in some of their files, so they are small. The checksum shows that the package is the same one again.
 */
internal object TestPackages {
    /** The passcode of all packages that do not use zeros. */
    const val PASSCODE = "abcdefghijklmnopqrstuvwxyz012345"
    const val ZEROS = "00000000000000000000000000000000"
    const val PS4_APP_ID = "UP0000-CUSA00001_00-TESTPACKAGE00001"
    const val PS4_ADDON_ID = "EP0000-CUSA00002_00-ADDON00000000001"
    const val PS5_APP_ID = "UP9000-PPSA00000_00-PROSPERO00000000"
    const val PS5_KEY_ID = "EP1000-PPSA00001_00-ENCRYPTED0000001"
    private const val IMAGE_START = 0x10000

    val ps4App: ByteArray by lazy { ps4("ps4-app", ZEROS, random(330_001)) }
    val ps4Addon: ByteArray by lazy { ps4("ps4-addon", PASSCODE, random(66_000, 1L shl 20)) }

    /** A package that needs no key. */
    val ps5App: ByteArray by lazy { check("ps5-app", Stored("ps5-app", random(330_001)).data) }

    /** An encrypted package. */
    val ps5Key: ByteArray by lazy {
        val stored = Stored("ps5-key", ps5Noise())
        val data = stored.data
        val superblock = (data.i64le(0x20) - IMAGE_START).toInt()
        val cipher = cipherOf(data, IMAGE_START + superblock, isNew = true)
        for (block in 0 until (data.i64le(0x18) / IMAGE_START).toInt()) {
            val sector = if (block in stored.inner) block.toLong() else block.toLong() or 0x800000000000
            if (block != superblock / IMAGE_START) cipher.process(sector, data, IMAGE_START * (block + 1), IMAGE_START)
        }
        check("ps5-key", data)
    }

    /** Packages as older programs build them: the superblock is in front of the files. The names tell the form of the inner image. */
    val ps5Plain: ByteArray by lazy { old("ps5-plain", isEncrypted = false) }
    val ps5Zlib: ByteArray by lazy { old("ps5-zlib", isEncrypted = false) }
    val ps5Kraken: ByteArray by lazy { old("ps5-kraken", isEncrypted = true) }
    val ps5Direct: ByteArray by lazy { old("ps5-direct", isEncrypted = true) }

    /** Its block table has the form that LibProsperoPkg wrote up to version 2.6.0. Two files cannot be read any more. */
    val ps5Old: ByteArray by lazy { old("ps5-old", isEncrypted = false, random(532_248, 1L shl 20)) }

    /** The inner image is encrypted, too, with the way to make keys that the first programs used. */
    val ps5Inner: ByteArray by lazy {
        val data = ps5Plain.copyOf()
        encrypt(data, 0x70000, 0x180000, random(16, 99 * 8), isNew = false)
        encrypt(data, IMAGE_START, data.i64le(0x18).toInt(), random(16, 55 * 8), isNew = true)
        check(hash(data) == "5584a0e3a87bca10259b382ccf449df9749875d73a1cd798fcea10bf0a506bcd") { "The package with two encrypted images is not the one of the C# program." }
        data
    }

    /** Data in containers of version 2 and 3 for files that are compressed on their own. */
    fun container(version: Int): ByteArray = check("container-$version", Stored("container-$version", random(262_144, 1L shl 21)).data)

    /** What the C# program extracted: checksum, size and path of each file, and the empty folders. */
    fun list(name: String): List<String> = text(name).drop(1)

    /** The same list for a folder. */
    fun listOf(folder: File): List<String> {
        val entries = folder.walk().drop(1).map { it.relativeTo(folder).path.replace('\\', '/') to it }.sortedBy { it.first }.toList()
        val files = entries.filter { it.second.isFile }.map { (path, file) -> "${hash(file.readBytes())} ${file.length()} $path" }
        return files + entries.filter { it.second.isDirectory && it.second.list()!!.isEmpty() }.map { "empty 0 ${it.first}/" }
    }

    fun hash(data: ByteArray): String = sha256(data).toHex().lowercase()

    /** Random bytes. Every place has its own value, so the resources can leave them out. */
    fun random(count: Int, place: Long = 0): ByteArray {
        val data = ByteArray((count + 15) / 8 * 8)
        for (i in data.indices step 8) {
            var z = (place / 8 + i / 8 + 1) * -0x61c8864680b583ebL
            z = (z xor (z ushr 30)) * -0x40a7b892e31b1a47L
            z = (z xor (z ushr 27)) * -0x6b2fb644ecceee15L
            data.putI64le(i, z xor (z ushr 31))
        }
        return data.copyOf(count)
    }

    fun resource(name: String): ByteArray = javaClass.getResourceAsStream("/extract/$name")!!.use { it.readBytes() }

    private fun text(name: String): List<String> = String(resource("$name.txt")).lines().filter { it.isNotEmpty() }

    private fun check(name: String, data: ByteArray): ByteArray {
        check("${hash(data)} ${data.size}" == text(name).first()) { "The package $name is not the one of the C# program." }
        return data
    }

    private fun ps5Noise() = random(262_244, 1L shl 20)

    private fun ps4(name: String, passcode: String, noise: ByteArray): ByteArray {
        val stored = Stored(name, noise)
        val data = stored.data
        val start = data.i64be(0x410).toInt()
        val key = PackageKeys.fromPasscode(data.zeroTerminated(0x40, 0x30), passcode, PackageKeys.IMAGE, PackageKeys.SHA256)
        val (dataKey, tweakKey) = PackageKeys.ofImage(key, data.copyOfRange(start + 0x370, start + 0x380), isNew = false)
        val cipher = AesXts(dataKey, tweakKey, decrypt = false)
        for (sector in 16 until (data.i64be(0x418) / 0x1000).toInt()) if (sector !in stored.open) cipher.process(sector.toLong(), data, start + sector * 0x1000, 0x1000)
        return check(name, data)
    }

    private fun old(name: String, isEncrypted: Boolean, noise: ByteArray = ps5Noise()): ByteArray {
        // These packages have the container of the encrypted one.
        val container = ps5Key.i64le(0x58).toInt()
        val end = container + (ps5Key.i64be(container + 0x20) + ps5Key.i64be(container + 0x28)).toInt()
        val data = Stored(name, noise).data
        if (isEncrypted) encryptSectors(data, IMAGE_START, data.size - IMAGE_START, isNew = true)
        return check(name, data + ps5Key.copyOfRange(container, end))
    }

    /** Encrypts an image with its superblock in front. */
    private fun encrypt(data: ByteArray, start: Int, size: Int, seed: ByteArray, isNew: Boolean) {
        data[start + 0x1C] = (data[start + 0x1C].toInt() or 4).toByte()
        seed.copyInto(data, start + 0x370)
        encryptSectors(data, start, size, isNew)
    }

    private fun encryptSectors(data: ByteArray, start: Int, size: Int, isNew: Boolean) {
        val cipher = cipherOf(data, start, isNew)
        for (sector in 16 until size / 0x1000) cipher.process(sector.toLong(), data, start + sector * 0x1000, 0x1000)
    }

    private fun cipherOf(data: ByteArray, superblock: Int, isNew: Boolean): AesXts {
        val key = PackageKeys.fromPasscode(PS5_KEY_ID, PASSCODE, PackageKeys.IMAGE, PackageKeys.SHA3)
        val (dataKey, tweakKey) = PackageKeys.ofImage(key, data.copyOfRange(superblock + 0x370, superblock + 0x380), isNew)
        return AesXts(dataKey, tweakKey, decrypt = false)
    }

    private class Stored(name: String, noise: ByteArray) {
        /** Sectors that are not encrypted. */
        val open: Set<Int>

        /** The blocks of the inner image. */
        val inner: IntRange
        val data: ByteArray

        init {
            val bytes = GZIPInputStream(resource("$name.gz").inputStream()).use { it.readBytes() }
            var at = 0
            fun number() = bytes.i32le(at).also { at += 4 }
            fun place() = bytes.i64le(at).toInt().also { at += 8 }
            open = List(number()) { number() }.toSet()
            inner = number() until number()
            val parts = List(number()) { Triple(place(), place(), number()) }
            data = bytes.copyOfRange(at, bytes.size)
            for ((place, from, count) in parts) System.arraycopy(noise, from, data, place, count)
        }
    }
}

/** A file in memory with a name. */
internal class MemoryFile(override val name: String, private val data: ByteArray) : StorageFile {
    /** The first error that a read throws from a place on. */
    var failFrom = Long.MAX_VALUE
    var failure: () -> Throwable = { java.io.IOException("The cable is out.") }
    var isOpen = false
        private set

    override val modified: Long get() = 0
    override val location: String get() = name
    override val size: Long get() = data.size.toLong()

    override fun open(): RandomSource {
        isOpen = true
        val memory = MemorySource(data)
        return object : RandomSource {
            override val size: Long get() = data.size.toLong()

            override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
                if (position + count > failFrom) throw failure()
                return memory.read(position, buffer, offset, count)
            }

            override fun close() {
                isOpen = false
            }
        }
    }

    override fun edit(): RandomTarget = throw UnsupportedOperationException()
    override fun replace(data: ByteArray) = throw UnsupportedOperationException()
    override fun rename(name: String) = throw UnsupportedOperationException()
    override fun delete() = throw UnsupportedOperationException()
}

internal fun File.asStorage(): StorageFile = DiskFile(this)

/** A folder that forgets everything. */
internal object NoFolder : StorageFolder {
    override val name: String get() = "none"
    override val modified: Long get() = 0
    override val location: String get() = name
    override val free: Long? get() = null
    override fun list(): List<StorageEntry> = emptyList()
    override fun folder(name: String): StorageFolder = this
    override fun rename(name: String) = throw UnsupportedOperationException()
    override fun delete() = throw UnsupportedOperationException()
    override fun create(name: String): PendingFile = object : PendingFile {
        override val target = object : RandomTarget {
            override val size: Long get() = 0
            override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int = -1
            override fun write(position: Long, buffer: ByteArray, offset: Int, count: Int) {}
            override fun truncate(size: Long) {}
            override fun close() {}
        }

        override fun commit(): StorageFile = MemoryFile(name, ByteArray(0))
        override fun close() {}
    }
}
