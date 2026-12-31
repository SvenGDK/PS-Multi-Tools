package com.psmultitools.core.formats

import com.psmultitools.core.discs.CachedSource
import com.psmultitools.core.discs.DiscEntry
import com.psmultitools.core.discs.DiscImage
import com.psmultitools.core.discs.Iso9660Files
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.JsonText
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.hasAt
import com.psmultitools.core.io.i32be
import com.psmultitools.core.io.indexOf
import com.psmultitools.core.io.readAll
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.u16be
import com.psmultitools.core.io.u16le
import com.psmultitools.core.io.u32be
import com.psmultitools.core.io.u32le
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject

/** Recognizes files by their content first and by their name second. */
object FileInspector {
    private const val MAX_TABLE_SIZE = 1 shl 20

    /** Kind of a file or folder. Never throws: files that cannot be read are unknown. */
    fun identify(entry: StorageEntry): FileKind = try {
        when (entry) {
            is StorageFolder -> identifyFolder(entry)
            is StorageFile -> identifyFile(entry)
        }
    } catch (_: Exception) {
        FileKind.Unknown
    }

    /** Kinds of files that the user opens together. A sound track of a disc looks like any other BIN file. Only the CUE sheet next to it tells what it is. */
    fun identify(entries: List<StorageEntry>): List<Pair<StorageEntry, FileKind>> {
        val files = entries.map { it to identify(it) }
        if (files.none { it.second == FileKind.Cue }) return files
        return files.map { (entry, kind) -> entry to if (kind == FileKind.Payload && FileNames.extension(entry.name) in setOf(".bin", ".img")) FileKind.RawImage else kind }
    }

    private fun identifyFolder(folder: StorageFolder): FileKind {
        val content = folder.list()
        val system = content.folder("sce_sys")?.list().orEmpty()
        if (system.file("param.json") != null) return FileKind.Ps5Folder
        system.file("param.sfo")?.let { return if (contains(it, "PCS") && !contains(it, "CUSA")) FileKind.VitaFolder else FileKind.Ps4Folder }
        if (content.folder("PS3_GAME")?.list()?.file("PARAM.SFO") != null || (content.file("PARAM.SFO") != null && content.folder("USRDIR") != null)) return FileKind.Ps3Folder
        if (content.folder("PSP_GAME")?.list()?.file("PARAM.SFO") != null) return FileKind.PspFolder
        // The folder with the parts, or the copy of a complete disc.
        if (content.file("app.json")?.let { isPartList(it) } == true || (content.folder("app") != null && content.folder("bd")?.list()?.file("param.json") != null)) return FileKind.Ps5DiscBackup
        return FileKind.OtherFolder
    }

    private fun identifyFile(file: StorageFile): FileKind {
        val name = file.name.lowercase()
        when (name) {
            "param.json" -> return FileKind.ParamJson
            "manifest.json" -> return FileKind.ManifestJson
            "app.json" -> if (isPartList(file)) return FileKind.Ps5DiscBackup
        }
        return file.open().use { identifyContent(it, name) }
    }

    private fun identifyContent(data: RandomSource, name: String): FileKind {
        val head = data.readUpTo(0, 0x800)
        if (head.size < 4) return byExtension(name)
        when (head.i32be(0)) {
            0x7F434E54 -> return identifyCnt(head)
            0x7F464948 -> return FileKind.Ps5Package
            0x7F504B47 -> return identifyNpPackage(data, head)
            0x00505346 -> return FileKind.ParamSfo
            0x00504250 -> return FileKind.Pbp
            0x00505246, 0x46525000 -> return FileKind.PspResource
            0x52434F46 -> return FileKind.Resource
            0x4349534F, 0x5A49534F -> return FileKind.CompressedIso
            0x7F454C46 -> return FileKind.Elf
            0x42505331 -> return FileKind.BpsPatch
            0x53434500 -> return FileKind.SignedElf
            0x53434555 -> return FileKind.Ps3Update
            0x4F153D1D -> return if (isUpdate(head, name)) FileKind.Ps4Update else FileKind.SignedElf
            0x5414F5EE -> return if (isUpdate(head, name)) FileKind.Ps5Update else FileKind.SignedElf
            0x534C4232 -> return if (head.indexOf("PS5UPDATE".toByteArray()) >= 0) FileKind.Ps5Update else FileKind.Ps4Update
            0x52494646 -> return identifyRiff(head)
        }
        return when {
            head.hasAt(0, "PATCH") -> FileKind.IpsPatch
            head.hasAt(0, "Sony PS2 Memory Card Format") -> FileKind.MemoryCard
            head.hasAt(0x400, "kHn ") -> FileKind.PopsImage
            head.size >= 16 && head.hasAt(0, DiscImage.SYNC) -> FileKind.RawImage
            data.size > 0x8006 && data.readUpTo(0x8001, 5).hasAt(0, "CD001") -> identifyIso(data)
            head.size > 0x106 && head.hasAt(0x101, "ustar") -> FileKind.Tar
            else -> byExtension(name)
        }
    }

    /** Programs and updates share their header. Byte 8 is 1 for programs and 4 for updates. */
    private fun isUpdate(head: ByteArray, name: String): Boolean = (head.size > 8 && head[8] == 4.toByte()) || name.endsWith(".pup") || name.endsWith(".pup.dec")

    private fun byExtension(name: String): FileKind = when (name.substringAfterLast('.', "")) {
        "cue" -> FileKind.Cue
        "bin", "img" -> FileKind.Payload
        "iso" -> FileKind.OtherIso
        "jar", "lua" -> FileKind.Payload
        "js" -> FileKind.JavaScript
        "gp4" -> FileKind.PkgProject4
        "gp5" -> FileKind.PkgProject5
        "pup" -> FileKind.Ps5Update
        "dec" -> FileKind.Ps4Update
        "pnach" -> FileKind.Pnach
        "raw", "cht" -> FileKind.RawCheats
        "pak" -> FileKind.PakArchive
        "star" -> FileKind.StarArchive
        "tar" -> FileKind.Tar
        "vm2", "mc2", "mcd" -> FileKind.MemoryCard
        "zip", "7z", "rar" -> FileKind.Archive
        else -> FileKind.Unknown
    }

    /** PS4 packages and the metadata packages of the PS5 share one container. The content type tells them apart: 0x1A to 0x1E on the PS4, 0x20 and more on the PS5. */
    private fun identifyCnt(head: ByteArray): FileKind = if (head.size >= 0x78 && head.u32be(0x74) >= 0x20) FileKind.Ps5Package else FileKind.Ps4Package

    /** PS3, PSP and PS Vita packages share one header. The content type in the metadata tells the console. */
    private fun identifyNpPackage(data: RandomSource, head: ByteArray): FileKind {
        if (head.size < 0x14) return FileKind.Unknown
        if (head.u16be(6) == 1) return FileKind.Ps3Package
        var offset = head.u32be(8)
        for (i in 0 until minOf(head.u32be(12), 64)) {
            val entry = data.readUpTo(offset, 12)
            if (entry.size < 12) break
            if (entry.u32be(0) == 2L) return if (entry.u32be(8) in 0x15..0x1F) FileKind.VitaPackage else FileKind.PspPackage
            offset += 8 + entry.u32be(4)
        }
        return FileKind.PspPackage
    }

    private fun identifyRiff(head: ByteArray): FileKind {
        if (head.size < 0x30) return FileKind.Unknown
        val format = head.u16le(0x14)
        if (format == 0x0270) return FileKind.Atrac3
        if (format != 0xFFFE || head.size < 0x3C) return FileKind.Wave
        return when (head.u32le(0x2C)) {
            0x47E142D2L -> FileKind.Atrac9
            0xE923AABFL -> FileKind.Atrac3
            else -> FileKind.Wave
        }
    }

    /** Looks at the files on the disc to tell PS1, PS2, PS3 and PSP images apart. */
    private fun identifyIso(data: RandomSource): FileKind = try {
        val source = CachedSource(data)
        val files = Iso9660Files.read(source)?.list("").orEmpty()
        fun entry(name: String, isFolder: Boolean): DiscEntry? = files.firstOrNull { it.isFolder == isFolder && it.name.equals(name, ignoreCase = true) }
        val system = entry("SYSTEM.CNF", isFolder = false)
        when {
            entry("PS3_DISC.SFB", isFolder = false) != null || entry("PS3_GAME", isFolder = true) != null -> FileKind.Ps3Iso
            entry("PSP_GAME", isFolder = true) != null || entry("UMD_DATA.BIN", isFolder = false) != null -> FileKind.PspIso
            system == null -> FileKind.OtherIso
            String(system.readFrom(source, minOf(system.size, MAX_TABLE_SIZE.toLong()).toInt()), Charsets.ISO_8859_1).contains("BOOT2", ignoreCase = true) -> FileKind.Ps2Iso
            else -> FileKind.Ps1Iso
        }
    } catch (_: Exception) {
        FileKind.OtherIso // The start of the file has the mark of a disc image, so it is one, only damaged.
    }

    private fun contains(file: StorageFile, text: String): Boolean = file.size < MAX_TABLE_SIZE && file.open().use { it.readAll() }.indexOf(text.toByteArray()) >= 0

    /** True for the file "app.json" of a PS5 disc. It lists the parts of the game package. */
    private fun isPartList(file: StorageFile): Boolean {
        val pieces = try {
            if (file.size > MAX_TABLE_SIZE) null else JsonText.objectOf(String(file.open().use { it.readAll(MAX_TABLE_SIZE) }))?.get("pieces")
        } catch (_: Exception) {
            null
        } catch (_: StackOverflowError) {
            null // Thousands of lists inside of each other.
        }
        return pieces is JsonArray && pieces.any { it is JsonObject }
    }

    private fun List<StorageEntry>.file(name: String): StorageFile? = named(name).firstNotNullOfOrNull { it as? StorageFile }

    private fun List<StorageEntry>.folder(name: String): StorageFolder? = named(name).firstNotNullOfOrNull { it as? StorageFolder }

    /** The console tells upper and lower case apart, its drives do not. */
    private fun List<StorageEntry>.named(name: String): List<StorageEntry> = filter { it.name.equals(name, ignoreCase = true) }.sortedByDescending { it.name == name }
}
