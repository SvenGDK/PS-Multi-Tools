// Based on LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GPL-3.0
package com.psmultitools.core.extract

import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.JsonText
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.asText
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.i64be
import com.psmultitools.core.io.i64le
import com.psmultitools.core.io.obj
import com.psmultitools.core.io.quietly
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.text
import com.psmultitools.core.io.u32be
import com.psmultitools.core.io.u8
import com.psmultitools.core.io.zeroTerminated
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import java.io.Closeable
import java.io.EOFException

/** What a PS5 package file is. */
internal enum class Ps5Type {
    /** Metadata only, for example the last part "_sc.pkg" of a split package. */
    Metadata,

    /** Complete image for consoles in debug mode. */
    Debug,

    /** Complete image of the store. Its files are encrypted. */
    Retail,
}

/**
 * The places of the parts of a PS5 package, and its container with the metadata: param.json, pictures, trophies and licenses.
 * @property file The file that has the container. It is another one when only the first part of a split package was opened.
 * @property fileName Name of that file.
 * @property image The first block with the place of the image. Files with metadata only have none.
 * @property isNeighbour True when the container is not in the package that was opened.
 */
internal class Ps5Container private constructor(val type: Ps5Type, val file: RandomSource, val fileName: String, val image: FirstBlock?, val isNeighbour: Boolean, private val start: Long) : Closeable {
    /** The first block of a complete package. */
    class FirstBlock(head: ByteArray) {
        val offset: Long = head.i64le(0x10)
        val size: Long = head.i64le(0x18)

        /** Place of the superblock of the image. */
        val superblock: Long = head.i64le(0x20)
        val container: Long = head.i64le(0x58)
    }

    private val head = file.readAt(start, HEADER_SIZE)
    val contentId: String = head.zeroTerminated(0x40, 0x24, Charsets.US_ASCII)
    val entries: List<PackageEntry>

    init {
        val count = head.u32be(0x10)
        val table = head.u32be(0x18)
        if (count > MOST_ENTRIES) throw DamagedImageException(t(mark("LibProsperoPkg", "The container of the package is damaged. It has too many entries.")))
        if (start + table + count * PackageEntry.ROW_SIZE > file.size) throw EOFException()
        entries = PackageEntry.readTable(file, start, table, count.toInt(), isPs4 = false)
    }

    fun find(id: Long): PackageEntry? = entries.firstOrNull { it.id == id }

    /** The title in param.json, else the title ID. */
    val title: String by lazy {
        val entry = entries.firstOrNull { it.name.equals("param.json", ignoreCase = true) }
        val param = entry?.takeIf { !it.isEncrypted && it.size <= MOST_PARAM_BYTES && it.fitsInto(file) }?.let { JsonText.objectOf(String(it.read(file))) }
        val languages = param?.obj("localizedParameters")
        val order = if (languages == null) emptyList() else listOf(languages.text("defaultLanguage"), "en-US", "en-GB", "ja-JP", "ko-KR", "zh-Hant", "zh-Hans", "ar-AE") + languages.keys
        val title = order.firstNotNullOfOrNull { language -> languages?.obj(language)?.get("titleName").asText()?.trim()?.ifEmpty { null } }
        title ?: titleIdOf(contentId).ifEmpty { param?.text("titleId").orEmpty() }.ifEmpty { titleIdOf(param?.text("contentId").orEmpty()) }
    }

    /**
     * Checks the passcode. The image of a fake-signed package can be read without it, so a wrong one would only be noticed in the content of the
     * encrypted files. The container has a check value for each of its seven keys.
     */
    fun isPasscode(passcode: String): Boolean {
        if (passcode.length != PackageKeys.PASSCODE_LENGTH || contentId.length != PackageKeys.CONTENT_ID_LENGTH) return false
        val at = (PackageKeys.METADATA + 1) * CHECK_VALUE_SIZE
        val table = find(PackageEntry.KEYS)?.takeIf { it.size >= at + CHECK_VALUE_SIZE } ?: return false
        val key = PackageKeys.fromPasscode(contentId, passcode, PackageKeys.METADATA, PackageKeys.SHA3)
        return PackageKeys.checkValue(key, PackageKeys.SHA3).contentEquals(file.readAt(table.offset + at, CHECK_VALUE_SIZE))
    }

    /** The key for an encrypted entry. */
    fun keyOf(entry: PackageEntry, passcode: String): ByteArray = PackageKeys.fromPasscode(contentId, passcode, entry.keyIndex, PackageKeys.SHA3)

    /** The end of the container. Packages for debug mode have an archive with installation data there. */
    val end: Long get() = start + head.i64be(0x20) + head.i64be(0x28)

    override fun close() {
        if (isNeighbour) file.close()
    }

    companion object {
        private val METADATA_MAGIC = byteArrayOf(0x7F, 'C'.code.toByte(), 'N'.code.toByte(), 'T'.code.toByte())
        private val IMAGE_MAGIC = byteArrayOf(0x7F, 'F'.code.toByte(), 'I'.code.toByte(), 'H'.code.toByte())
        private val SPLIT_PART = Regex("^(.+)_\\d+\\.pkg$", RegexOption.IGNORE_CASE)
        private const val HEADER_SIZE = 0x5A0
        private const val MOST_ENTRIES = 0x10000L
        private const val MOST_PARAM_BYTES = 4L shl 20
        private const val CHECK_VALUE_SIZE = 32
        private const val PARAM_JSON = 0x2000L

        /** The third part of a content ID, for example "PPSA01234" of "UP9000-PPSA01234_00-NAMEOFTHEPACKAGE". */
        private fun titleIdOf(contentId: String): String = if (contentId.length >= 16 && contentId[6] == '-') contentId.substring(7, 16) else ""

        private fun typeOf(file: RandomSource): Ps5Type? {
            val head = file.readUpTo(0, 6)
            return when {
                head.size < 6 -> null
                head.hasAt(0, METADATA_MAGIC) -> Ps5Type.Metadata
                !head.hasAt(0, IMAGE_MAGIC) -> null
                head.u8(5) == 0x80 -> Ps5Type.Retail
                head.u8(5) == 0 -> Ps5Type.Debug
                else -> null
            }
        }

        /**
         * Reads the headers of a package.
         * @param name Name of the file for messages.
         * @param neighbours The folder of the file. The first part of a split package takes its details from the part "_sc.pkg" there.
         */
        fun open(file: RandomSource, name: String, neighbours: StorageFolder?): Ps5Container {
            val base = SPLIT_PART.matchEntire(name)?.groupValues?.get(1)
            val type = typeOf(file)
                ?: throw UserException(if (base != null) t("{0} is a middle part of a split package. Open {1}_sc.pkg.", name, base) else t("{0} is not a PS5 package.", name))
            var container: Ps5Container? = null
            try {
                val image = if (type == Ps5Type.Metadata) null else FirstBlock(file.readAt(0, 0x100))
                val start = image?.container ?: 0
                container = if (image == null || start in 1..file.size - HEADER_SIZE) Ps5Container(type, file, name, image, false, start) else openNeighbour(type, image, name, base, neighbours)
                if (container.find(PARAM_JSON) == null && container.find(PackageEntry.PARAM_SFO) != null) throw UserException(t("{0} is a PS4 package.", name))
                return container
            } catch (error: Exception) {
                quietly { container?.close() }
                if (!isDamage(error)) throw error
                val reason = if (error is DamagedImageException) error.message else t(mark("LibProsperoPkg", "The package is damaged or not complete."))
                throw UserException(Texts.sentences(t("{0} is damaged or incomplete.", name), reason), error)
            }
        }

        /** The last part of a split package starts with the container. */
        private fun openNeighbour(type: Ps5Type, image: FirstBlock, name: String, base: String?, neighbours: StorageFolder?): Ps5Container {
            // A package with only two files has no number in the name of the first one.
            val last = "${base ?: FileNames.stem(name)}_sc.pkg"
            val part = neighbours?.find(last) as? StorageFile ?: throw UserException(
                if (base == null) t("{0} is incomplete. Its details are in the missing end of the file.", name)
                else t("{0} is incomplete. Its details are in {1}, which is not in the same folder.", name, last),
            )
            val file = part.open()
            try {
                val lastType = typeOf(file) ?: throw DamagedImageException(t(mark("LibProsperoPkg", "This is not a PS5 package.")))
                val start = if (lastType == Ps5Type.Metadata) 0 else file.readAt(0, 0x100).i64le(0x58)
                if (lastType != Ps5Type.Metadata && start !in 1..file.size - HEADER_SIZE) throw UserException(t("{0} contains no package details.", last))
                return Ps5Container(type, file, part.name, image, true, start)
            } catch (error: Exception) {
                quietly { file.close() }
                throw error
            }
        }
    }
}
