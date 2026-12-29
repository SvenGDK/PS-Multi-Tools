// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
// The library names LibOrbisPkg as the source of this part, Copyright (c) 2018-2020 Maxton. License: LGPL-3.0
package com.psmultitools.core.builder

import com.psmultitools.core.extract.PackageKeys
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomTarget
import com.psmultitools.core.io.TargetStream
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.aesCbc
import com.psmultitools.core.io.putI32be
import com.psmultitools.core.io.putI64be
import com.psmultitools.core.io.putU16be
import com.psmultitools.core.io.readFully
import com.psmultitools.core.io.writeZeros
import com.psmultitools.core.packages.Crc32C
import com.psmultitools.core.packages.Sha3
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import java.io.EOFException

/**
 * What is built.
 * @property contentId The content ID with 36 characters.
 * @property passcode The passcode with 32 characters.
 * @property isPacked Packs the files. Without it the build is faster and the package is larger.
 * @property entitlementKey The 16 bytes of an add-on that its application can ask for, null when it has none.
 */
internal class PackageSettings(val contentId: String, val passcode: String, val isAddOn: Boolean, val isPacked: Boolean, val entitlementKey: ByteArray? = null)

/**
 * A file for the container.
 * @property id Number of the entry.
 * @property name Path below sce_sys.
 */
internal class ContainerFile(val id: Int, val name: String, val source: SourceFile) {
    companion object {
        const val DIGESTS = 0x0001
        const val ENTRY_KEYS = 0x0010
        const val IMAGE_KEY = 0x0020
        const val GENERAL_DIGESTS = 0x0080
        const val ENTRIES = 0x0100
        const val ENTRY_NAMES = 0x0200
        const val LICENSE_DAT = 0x0400
        const val LICENSE_INFO = 0x0401
        const val NPTITLE_DAT = 0x0402
        const val NPBIND_DAT = 0x0403
        const val IMAGE_DIGESTS = 0x040A
        const val PLAYGO_CHUNKS = 0x1001
        const val PARAM_JSON = 0x2000
        const val PLAYGO_HASHES = 0x2010
        const val PLAYGO_FILES = 0x2011
        const val ACTIVITIES_NPBIND = 0x2020
        const val TROPHIES_NPBIND = 0x2021
    }
}

/**
 * The digests of a package by the number of their bit in the container. All of them are SHA3-256.
 *
 *     content        0x40 to 0x78 of the container header, the game digest and 32 zeros
 *     game, target   the superblock of the outer image. The first block of the package has it three times
 *     header         0x00 to 0x40 and 0x400 to 0x480 of the container header
 *     system         the digests of the pictures and sounds, one after the other
 *     param          param.json
 *     playgo         the digests of the three PlayGo files, one after the other
 *     trophy         the digests of the trophy and activity files, one after the other
 */
internal object PackageDigest {
    const val CONTENT = 1
    const val GAME = 2
    const val HEADER = 3
    const val SYSTEM = 4
    const val PARAM = 6
    const val PLAYGO = 7
    const val TROPHY = 8
    const val TARGET = 12
    const val COUNT = 14
}

/** A finished container. */
internal class Container(
    /** The place in the package. */
    val start: Long,
    val size: Long,
    /** The files in front of this place are installed first. */
    val mandatorySize: Long,
    val bodyDigest: ByteArray,
    /** The digests by their number in [PackageDigest], null for the ones that are not used. */
    val digests: List<ByteArray?>,
    /** The seal of the header. */
    val packageDigest: ByteArray,
    /** The digest of the first block of the package. */
    val firstBlockDigest: ByteArray,
    /** All files in the order of their data. */
    val files: List<Entry>,
    /** CRC-32C of every 64 KB. */
    val checksums: IntList,
) {
    class Entry(val name: String, val offset: Int, val size: Int)

    companion object {
        const val BODY = 0x2000
        const val VERSION_DATE = 0x20200722
        const val VERSION_HASH = 0x01FE52E9
    }
}

/**
 * Writes the container of a package: param.json, pictures, PlayGo data and other system files, the hashes of the image, the keys and the hashes of everything.
 *
 * Layout (big-endian):
 *
 *     0x0000  header, its seal at 0x0FE0, the signature at 0x1000
 *     0x2000  keys, key of the image, digests, table of the entries, hashes of the entries, names
 *             param.json, licenses and network files, hashes of the image, all other files by their number
 *
 * The table of the entries, their hashes and the names are sorted by the numbers of the entries.
 * @param target The package. The container is behind the image.
 * @param encrypt Encrypts the keys and the digest of the header. The result is different every time.
 */
internal class ContainerWriter(
    private val settings: PackageSettings,
    files: List<ContainerFile>,
    private val image: ImageResult,
    firstBlock: ByteArray,
    private val target: RandomTarget,
    private val encrypt: Encrypt,
    private val operation: Operation,
) {
    private class Entry(val id: Int, val name: String, val size: Int, val file: ContainerFile?) {
        var place = 0
        var namePlace = 0

        /** The hash of the bytes in the container. */
        lateinit var digest: ByteArray

        /** The hash of the file. It differs from the one above when the file is encrypted. */
        lateinit var plainDigest: ByteArray

        val keyIndex get() = keyIndexOf(id)

        /** The row in the table of the container. */
        fun toRow(): ByteArray {
            val row = ByteArray(ROW_SIZE)
            intArrayOf(id, namePlace, flagsOf(id), keyIndex shl 12, place, size).forEachIndexed { i, value -> row.putI32be(i * 4, value) }
            return row
        }
    }

    private val start = FirstBlock.SIZE + image.size
    private val firstBlockDigest = Sha3.hash(firstBlock)
    private val files = files.sortedWith(compareBy({ groupOf(it.id) }, { it.id })).map { Entry(it.id, if (it.id < FIRST_NAMED) "" else it.name, sizeOf(it), it) }
    private val names = ArrayList<String>()

    // The first entries are the tables of the container.
    private val entryKeys = Entry(ContainerFile.ENTRY_KEYS, "", Sha3.SIZE + PackageRsa.PACKAGE_KEYS * (Sha3.SIZE + PackageRsa.SIZE), null)
    private val imageKey = Entry(ContainerFile.IMAGE_KEY, "", IMAGE_KEY_SIZE, null)
    private val generalDigests = Entry(ContainerFile.GENERAL_DIGESTS, "", DIGESTS_HEADER + PackageDigest.COUNT * Sha3.SIZE, null)
    private val rows = Entry(ContainerFile.ENTRIES, "", (TABLES + files.size) * ROW_SIZE, null)
    private val digests = Entry(ContainerFile.DIGESTS, "", (TABLES + files.size) * Sha3.SIZE, null)
    private val nameList: Entry
    private val entries: List<Entry>
    private val sorted: List<Entry>
    private val size: Int

    init {
        // The list of names starts with an empty one.
        var namesSize = 1
        for (entry in this.files.sortedBy { it.id }) {
            if (entry.name.isEmpty()) continue
            entry.namePlace = namesSize
            names += entry.name
            namesSize += entry.name.length + 1
        }
        nameList = Entry(ContainerFile.ENTRY_NAMES, "", namesSize, null)
        entries = listOf(entryKeys, imageKey, generalDigests, rows, digests, nameList) + this.files
        sorted = entries.sortedBy { it.id }

        var place = Container.BODY.toLong()
        for (entry in entries) {
            entry.place = place.toInt()
            place = place + entry.size + 15 and 15L.inv()
            checkSize(place)
        }
        size = maxOf(SMALLEST_SIZE, (place + FileSystem.BLOCK_SIZE - 1) / FileSystem.BLOCK_SIZE * FileSystem.BLOCK_SIZE).also(::checkSize).toInt()
    }

    private val imageDigests = this.files.first { it.id == ContainerFile.IMAGE_DIGESTS }

    fun write(): Container {
        writeFiles()
        val header = createHeader()
        val digests = createDigests(header)
        val table = writeTables(header, digests)
        // The rest of the blocks is as it is in the package, so the hash of all entries is made from there.
        val checksums = IntArray(size / FileSystem.BLOCK_SIZE)
        val body = hashBody(checksums)
        body.copyInto(header, 0x160)
        table.copyInto(header, 0x140)

        val seal = Sha3.hash(header, 0, SEAL)
        seal.copyInto(header, SEAL)
        encrypt(PackageRsa.header, Sha3.hash(header, 0, SIGNATURE)).copyInto(header, SIGNATURE)
        target.write(start, header)
        checksums[0] = checksumOfFirstBlock()
        return Container(
            start, size.toLong(), imageDigests.place.toLong(), body, digests, seal, firstBlockDigest,
            files.map { Container.Entry(it.file!!.name, it.place, it.size) }, IntList().apply { checksums.forEach(::add) },
        )
    }

    // ---- Files ----

    /** Writes all files and the zeros between them. */
    private fun writeFiles() {
        val stream = TargetStream(target, start + files.first().place)
        for (entry in files) {
            stream.writeZeros(start + entry.place - stream.position)
            if (entry.keyIndex > 0) writeEncrypted(entry, stream) else writeFile(entry, stream)
        }
        stream.writeZeros(start + size - stream.position)
        stream.flush()
    }

    private fun writeFile(entry: Entry, stream: TargetStream) {
        val sha3 = Sha3()
        entry.file!!.source.open().use { source ->
            val buffer = ByteArray(minOf(entry.size, BUFFER_SIZE))
            var done = 0
            while (done < entry.size) {
                operation.throwIfCancelled()
                val count = minOf(buffer.size, entry.size - done)
                read(entry) { source.readFully(done.toLong(), buffer, 0, count) }
                sha3.update(buffer, 0, count)
                stream.write(buffer, 0, count)
                done += count
            }
        }
        entry.digest = sha3.digest()
        entry.plainDigest = entry.digest
    }

    /** Licenses and network files are encrypted with one of the keys of the package. Zeros fill them up to a multiple of 16 bytes. */
    private fun writeEncrypted(entry: Entry, stream: TargetStream) {
        val plain = ByteArray(entry.size)
        entry.file!!.source.open().use { source -> read(entry) { source.readFully(0, plain) } }
        val key = Sha3.hash(entry.toRow(), PackageKeys.fromPasscode(settings.contentId, settings.passcode, entry.keyIndex, PackageKeys.SHA3))
        val data = aesCbc(key.copyOfRange(16, 32), key.copyOf(16), plain.copyOf(plain.size + 15 and 15.inv()), decrypt = false)
        stream.write(data)
        entry.digest = Sha3.hash(data)
        entry.plainDigest = Sha3.hash(plain)
    }

    private inline fun read(entry: Entry, read: () -> Unit) = try {
        read()
    } catch (error: EOFException) {
        throw UserException(t(mark("LibProsperoPkg", "'{0}' got smaller during the build."), entry.file!!.source.path), error)
    }

    // ---- Tables ----

    /** Writes all tables and sets the hashes in the header that belong to them. Returns the hash of the table with the hashes. */
    private fun writeTables(header: ByteArray, packageDigests: List<ByteArray?>): ByteArray {
        val keys = createEntryKeys()
        val imageKeys = createImageKey()
        val general = createGeneralDigests(packageDigests)
        val table = ByteArray(rows.size)
        sorted.forEachIndexed { i, entry -> entry.toRow().copyInto(table, i * ROW_SIZE) }
        val list = ByteArray(nameList.size)
        var at = 1
        for (name in names) {
            name.toByteArray(Charsets.US_ASCII).copyInto(list, at)
            at += name.length + 1
        }
        entryKeys.digest = Sha3.hash(keys)
        imageKey.digest = Sha3.hash(imageKeys)
        generalDigests.digest = Sha3.hash(general)
        rows.digest = Sha3.hash(table)
        nameList.digest = Sha3.hash(list)
        // The table of the hashes has no hash of itself.
        digests.digest = ByteArray(Sha3.SIZE)
        val hashes = ByteArray(digests.size)
        sorted.forEachIndexed { i, entry -> entry.digest.copyInto(hashes, i * Sha3.SIZE) }

        val stream = TargetStream(target, start + Container.BODY)
        for ((entry, data) in listOf(entryKeys to keys, imageKey to imageKeys, generalDigests to general, rows to table, digests to hashes, nameList to list)) {
            stream.writeZeros(start + entry.place - stream.position)
            stream.write(data)
        }
        stream.writeZeros(start + files.first().place - stream.position)
        stream.flush()

        Sha3.hash(keys, imageKeys, general, table, hashes).copyInto(header, 0x100)
        Sha3.hash(keys, imageKeys, general, table.copyOf(TABLES * ROW_SIZE)).copyInto(header, 0x120)
        imageKey.digest.copyInto(header, 0x520)
        imageDigests.digest.copyInto(header, 0x540)
        return Sha3.hash(hashes)
    }

    /**
     * The seven keys of the package. They are made from the content ID and the passcode, and each one is encrypted with a public key of its own. The first one
     * is the passcode itself.
     */
    private fun createEntryKeys(): ByteArray {
        val data = ByteArray(entryKeys.size)
        Sha3.hash(settings.contentId.toByteArray(Charsets.US_ASCII).copyOf(ID_SIZE)).copyInto(data)
        for (i in 0 until PackageRsa.PACKAGE_KEYS) {
            val key = PackageKeys.fromPasscode(settings.contentId, settings.passcode, i, PackageKeys.SHA3)
            PackageKeys.checkValue(key, PackageKeys.SHA3).copyInto(data, (1 + i) * Sha3.SIZE)
            encrypt(PackageRsa.key(i), if (i == 0) settings.passcode.toByteArray(Charsets.US_ASCII) else key)
                .copyInto(data, (1 + PackageRsa.PACKAGE_KEYS) * Sha3.SIZE + i * PackageRsa.SIZE)
        }
        return data
    }

    /**
     * The encrypted key of the image. The entry has a fixed size, so the key is in it several times, and the last one is cut off. The image of a fake-signed
     * package needs no key.
     */
    private fun createImageKey(): ByteArray {
        val key = PackageKeys.fromPasscode(settings.contentId, settings.passcode, PackageKeys.IMAGE, PackageKeys.SHA3)
        val data = ByteArray(IMAGE_KEY_SIZE)
        for (at in 0 until IMAGE_KEY_SIZE step PackageRsa.SIZE) encrypt(PackageRsa.image, key).copyInto(data, at, 0, minOf(PackageRsa.SIZE, IMAGE_KEY_SIZE - at))
        return data
    }

    /** The table starts with 0xD256, the type 0x0102, 24 zeros and the bits of the digests that are used. */
    private fun createGeneralDigests(packageDigests: List<ByteArray?>): ByteArray {
        val data = ByteArray(generalDigests.size)
        data.putU16be(0, 0xD256)
        data.putU16be(2, 0x0102)
        var used = 0
        packageDigests.forEachIndexed { i, digest ->
            if (digest == null) return@forEachIndexed
            used = used or (1 shl i)
            digest.copyInto(data, DIGESTS_HEADER + (i - 1) * Sha3.SIZE)
        }
        data.putI32be(DIGESTS_HEADER - 4, used)
        return data
    }

    // ---- Header ----

    private fun createHeader(): ByteArray {
        val header = ByteArray(Container.BODY)
        val hasLicense = files.any { it.id == ContainerFile.LICENSE_DAT }
        val id = settings.contentId.toByteArray(Charsets.US_ASCII)
        header.putI32be(0x000, 0x7F434E54) // 0x7F and "CNT"
        // The console checks the signature of a header only when the first value has the bit 0x00020000 and the first byte of the second one is negative.
        header.putI32be(0x004, 0x00020001)
        header.putI32be(0x008, Int.MIN_VALUE)
        header.putI32be(0x00C, 0xC)
        header.putI32be(0x010, entries.size)
        header.putU16be(0x014, TABLES)
        header.putU16be(0x016, entries.size)
        header.putI32be(0x018, rows.place)
        header.putI32be(0x01C, entries.take(TABLES - 1).sumOf { it.size })
        header.putI64be(0x020, Container.BODY.toLong())
        header.putI64be(0x028, (size - Container.BODY).toLong())
        header.putI64be(0x030, imageDigests.place.toLong())
        id.copyInto(header, 0x040)
        header.putI32be(0x070, if (hasLicense) 0x10 else 0)
        header.putI32be(0x074, LicenseFiles.contentTypeOf(settings.isAddOn))
        header.putI32be(0x078, if (hasLicense) 0x0A020000 else 0x02020000)
        header.putI32be(0x07C, if (settings.isAddOn) 0 else size)
        // Fixed values of the format. The console refuses packages without them.
        header.putI32be(0x080, Container.VERSION_DATE)
        header.putI32be(0x084, Container.VERSION_HASH)
        header.putI32be(0x09C, if (hasLicense) 1 else 0)
        id.copyInto(header, 0x200)

        header.putI32be(0x400, 1)
        header.putI32be(0x404, 1) // number of images
        header.putI64be(0x408, 0xA00000000000030CuL.toLong())
        header.putI64be(0x410, FirstBlock.SIZE.toLong())
        header.putI64be(0x418, image.size)
        header.putI64be(0x428, start + size)
        header.putI64be(0x430, start + size)
        header.putI32be(0x438, FirstBlock.SIZE)
        image.digests.copyTo(image.superblock, header, 0x440)
        firstBlockDigest.copyInto(header, 0x460)
        OuterTables.PLAIN_IMAGE_SEED.toByteArray(Charsets.US_ASCII).copyInto(header, 0x4A0)
        header.putI64be(0x4B0, start)
        header.putI64be(0x4B8, size.toLong())
        header.putI32be(0x510, imageKey.place)
        header.putI32be(0x514, imageKey.size)
        header.putI32be(0x518, imageDigests.place)
        header.putI32be(0x51C, imageDigests.size)
        return header
    }

    private fun createDigests(header: ByteArray): List<ByteArray?> {
        val digests = arrayOfNulls<ByteArray>(PackageDigest.COUNT + 1)
        val game = image.digests[image.superblock]
        digests[PackageDigest.CONTENT] = Sha3.hash(header.copyOfRange(0x40, 0x78), game, ByteArray(Sha3.SIZE))
        digests[PackageDigest.GAME] = game
        digests[PackageDigest.TARGET] = game
        digests[PackageDigest.HEADER] = Sha3.hash(header.copyOf(0x40), header.copyOfRange(0x400, 0x480))
        digests[PackageDigest.PARAM] = files.first { it.id == ContainerFile.PARAM_JSON }.plainDigest
        digests[PackageDigest.SYSTEM] = digestOf { it in 0x1002 until 0x1480 || it in 0x2030 until 0x2100 }
        digests[PackageDigest.PLAYGO] = digestOf { it == ContainerFile.PLAYGO_CHUNKS || it == ContainerFile.PLAYGO_HASHES || it == ContainerFile.PLAYGO_FILES }
        digests[PackageDigest.TROPHY] = digestOf { it in 0x1480 until 0x14C0 }
        return digests.asList()
    }

    /** The digest of a group of files: the hash of their hashes, in the order of their numbers. */
    private fun digestOf(belongs: (Int) -> Boolean): ByteArray? {
        val group = files.filter { belongs(it.id) }.sortedBy { it.id }
        return if (group.isEmpty()) null else Sha3.hash(*Array(group.size) { group[it].plainDigest })
    }

    /** Reads everything behind the header. Returns its hash and sets the checksums of all blocks except the first one. */
    private fun hashBody(checksums: IntArray): ByteArray {
        val sha3 = Sha3()
        val buffer = ByteArray(FileSystem.BLOCK_SIZE)
        for (i in checksums.indices) {
            operation.throwIfCancelled()
            val from = if (i == 0) Container.BODY else 0
            target.readFully(start + i.toLong() * buffer.size + from, buffer, from, buffer.size - from)
            sha3.update(buffer, from)
            if (i > 0) checksums[i] = Crc32C.of(buffer)
        }
        return sha3.digest()
    }

    private fun checksumOfFirstBlock(): Int {
        val block = ByteArray(FileSystem.BLOCK_SIZE)
        target.readFully(start, block)
        return Crc32C.of(block)
    }

    private companion object {
        const val ROW_SIZE = 0x20
        const val ID_SIZE = 0x30
        const val SEAL = 0xFE0
        const val SIGNATURE = 0x1000
        const val IMAGE_KEY_SIZE = 0x800
        const val DIGESTS_HEADER = 0x20
        const val SMALLEST_SIZE = 2L * FileSystem.BLOCK_SIZE
        const val BUFFER_SIZE = 1 shl 20

        /** Number of tables in front of the files. */
        const val TABLES = 6

        /** Licenses and other entries in front of this number have no name in the container. */
        const val FIRST_NAMED = 0x1000

        fun sizeOf(file: ContainerFile): Int {
            checkSize(file.source.size)
            return file.source.size.toInt()
        }

        fun checkSize(size: Long) {
            if (size > Int.MAX_VALUE) throw UserException(t("The files in sce_sys are too large for a package."))
        }

        /** The console installs the first files before all others: param.json, licenses and network files, and the hashes of the image. */
        fun groupOf(id: Int) = when {
            id == ContainerFile.PARAM_JSON -> 0
            id < ContainerFile.IMAGE_DIGESTS || id == ContainerFile.ACTIVITIES_NPBIND || id == ContainerFile.TROPHIES_NPBIND -> 1
            id == ContainerFile.IMAGE_DIGESTS -> 2
            else -> 3
        }

        /** Licenses and network files are encrypted with one of the seven keys of the package. */
        fun keyIndexOf(id: Int) = when (id) {
            ContainerFile.LICENSE_INFO -> 2
            ContainerFile.LICENSE_DAT, ContainerFile.NPTITLE_DAT, ContainerFile.NPBIND_DAT, ContainerFile.ACTIVITIES_NPBIND, ContainerFile.TROPHIES_NPBIND -> 3
            else -> 0
        }

        fun flagsOf(id: Int) = when (id) {
            ContainerFile.DIGESTS, ContainerFile.ENTRY_NAMES -> 0x40000000
            ContainerFile.ENTRY_KEYS, ContainerFile.IMAGE_KEY, ContainerFile.GENERAL_DIGESTS, ContainerFile.ENTRIES -> 0x60000000
            ContainerFile.PARAM_JSON -> 0
            else -> if (keyIndexOf(id) > 0) Int.MIN_VALUE else 0x08000000
        }
    }
}
