package com.psmultitools.core.packages

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.formats.SfoFile
import com.psmultitools.core.formats.SfoKeys
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.Counts
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.slice
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import java.io.EOFException
import java.net.URLEncoder

/** PKG of PS3, PSP and PS Vita. */
internal class NpPackageInfo(private val content: NpPackage, location: String) : PackageInfo(content.name, location) {
    /** Files that are only inside of the program of a PSP game. */
    private val programParts = HashMap<String, PbpSection>()

    init {
        console = when (content.platform) {
            NpPlatform.Ps3 -> ConsoleId.PS3
            NpPlatform.Psp -> ConsoleId.PSP
            NpPlatform.Vita -> ConsoleId.Vita
            NpPlatform.Unknown -> null
        }
        contentId = content.contentId
        titleId = content.titleId
        size = content.size
        filesProblem = content.filesProblem
        format = if (content.isDebug) t("Debug package") else t("Retail package")

        val files = content.entries.map { PackageFile(it.name, it.size, it.isFolder) }.toMutableList()
        // Packages of PSP games may have their pictures only inside of the program.
        if (content.find("ICON0.PNG") == null) {
            for (part in readProgramParts()) {
                if (part.name.startsWith("DATA") || content.find(part.name) != null) continue
                programParts[part.name] = part
                files += PackageFile(part.name, part.size)
            }
        }
        setFiles(files)
        val sfo = content.readSfo() ?: readFile("PARAM.SFO")?.let { SfoFile.tryParse(it) }
        kind = t(kindOf(sfo?.text("CATEGORY").orEmpty()))
        describe(sfo)
        describeSize(content.expectedSize)
        describeValues(content.systemVersion)
        if (content.contentType == 6L) add(t("PS1 disc ID"), content.data(6)?.toString(Charsets.US_ASCII)?.trimEnd('\u0000'))
        add(
            t("License"),
            when (content.drmType) {
                0L -> ""
                1L -> t("Online license")
                2L -> t("License for this console")
                3L -> t("None needed")
                0x0DL -> t("Free license")
                else -> t("Type {0}", content.drmType)
            },
        )
        add(t("Content type"), hexByte(content.contentType))
        if (content.entries.isNotEmpty()) add(t("Files"), Texts.listOf(listOf(Counts.files(content.entries.count { !it.isFolder }), Counts.folders(content.entries.count { it.isFolder }))))
    }

    override val coverUrl: String?
        get() = if (console == ConsoleId.Vita && titleId.isNotEmpty()) COVERS + "PSVita/" + URLEncoder.encode(titleId, "UTF-8").replace("+", "%20") + ".png" else null

    override val canVerify: Boolean get() = true

    override fun verify(operation: Operation): Boolean? = content.verify(operation)

    override fun openFile(file: PackageFile): RandomSource {
        val part = programParts[file.name]
        val source = content.openFile(if (part == null) file.name else PROGRAM) ?: throw missing(file)
        return if (part == null) source else source.slice(part.offset, part.size)
    }

    override fun close() = content.close()

    private fun readProgramParts(): List<PbpSection> = try {
        content.openFile(PROGRAM)?.let { PbpFile.partsOf(it) }.orEmpty()
    } catch (_: EOFException) {
        emptyList()
    }

    /** The names that PSN_get_pkg_info gave these numbers. English and good for t(variable). */
    private fun kindOf(category: String): String = when (content.contentType) {
        0x04L, 0x0BL -> if (content.isUpdate || content.data(0x0B) != null) mark("Update") else mark("Add-on")
        0x05L, 0x13L, 0x14L -> if (content.isUpdate) mark("Update") else mark("Game")
        0x01L, 0x06L -> mark("PS1 classic")
        0x07L, 0x0EL, 0x0FL, 0x10L -> when (category) {
            "PG" -> mark("Update")
            "MG" -> mark("Add-on")
            else -> if (content.contentType == 0x0FL) mark("PSP mini") else if (content.contentType == 0x10L) mark("NEOGEO game") else mark("Game")
        }
        0x09L, 0x1FL -> mark("Theme")
        0x0DL -> mark("Avatar")
        0x12L -> mark("PS2 classic")
        0x15L -> if (category.startsWith("gp")) mark("Update") else mark("Game")
        0x16L -> mark("Add-on")
        0x17L -> mark("LiveArea")
        0x18L, 0x1DL -> mark("PlayStation Mobile game")
        else -> mark("Other")
    }

    private companion object {
        const val PROGRAM = "USRDIR/CONTENT/EBOOT.PBP"
        const val COVERS = "https://raw.githubusercontent.com/SvenGDK/PSMT-Covers/main/"
    }
}

/** PKG of the PS4. */
internal class Ps4PackageInfo(private val content: Ps4Package, location: String) : PackageInfo(content.name, location) {
    init {
        console = ConsoleId.PS4
        contentId = content.contentId
        titleId = content.titleId
        size = content.size
        format = if (content.isFake) t("Fake package") else t("Retail package")
        kind = content.kind.label
        setFiles(content.entries.filter { !it.name.startsWith('.') }.map { PackageFile(it.name, it.size, isEncrypted = it.isEncrypted) })
        filesProblem = t("Only the details of the package are listed. The program files are in an encrypted image.")
        describe(content.readSfo())
        describeSize(content.expectedSize)
        describeValues()
        if (details.none { it.label == t("Build date") }) add(t("Tool date"), content.toolDate?.toString())
        sfo?.number("PUBTOOLVER")?.let { add(t("Tool version"), SfoKeys.versionText(it)) }
        add(t("Content type"), hexByte(content.contentType) + if (content.isDeltaPatch) " (${t("differences only")})" else "")
        add(t("Program image"), ByteSize.format(content.imageSize))
    }

    override fun openFile(file: PackageFile): RandomSource = content.openFile(content.find(file.name) ?: throw missing(file))

    override fun close() = content.close()
}

/** PKG of the PS5: complete images and metadata packages. */
internal class Ps5PackageInfo(private val content: Ps5Package, location: String) : PackageInfo(content.name, location) {
    init {
        console = ConsoleId.PS5
        contentId = content.contentId
        titleId = content.titleId
        size = content.size
        region = t(content.region)
        kind = t(content.kind)
        json = content.paramJson
        format = when (content.type) {
            Ps5PackageType.Metadata -> t("Metadata package (_sc.pkg)")
            Ps5PackageType.Debug -> if (content.isFakeSigned) t("Fake-signed package") else t("Debug package")
            Ps5PackageType.Retail -> t("Retail package")
        }
        setFiles(content.entries.filter { !it.name.startsWith('.') }.map { PackageFile(it.name, it.size, isEncrypted = it.isEncrypted) })
        filesProblem = if (content.isImage) t("Only the details of the package are listed. The program files are in an encrypted image.") else null
        warning = content.paramError
        title = oneLine(content.title)
        describe(null)
        describeSize(0)
        content.param?.let { Ps5Details.add(it, ::add) }
        add(t("Content type"), hexByte(content.contentType))
        if (content.isImage) add(t("Program image"), ByteSize.format(content.imageSize))
        if (content.metadataName != content.name) add(t("Details from"), content.metadataName)
    }

    override fun readIcon(): ByteArray? = content.readIcon()

    override fun readBackground(): ByteArray? = content.readBackground()

    override fun openFile(file: PackageFile): RandomSource = content.openFile(content.find(file.name) ?: throw missing(file))

    override fun close() = content.close()
}

/** EBOOT.PBP of the PSP. */
internal class PbpInfo(private val source: RandomSource, name: String, location: String) : PackageInfo(name, location) {
    private val parts = PbpFile.partsOf(source).associateBy { it.name }

    init {
        if (parts.isEmpty()) throw UserException(t("{0} is a damaged PBP file.", name))
        console = ConsoleId.PSP
        size = source.size
        format = t("PBP file")
        setFiles(parts.values.map { PackageFile(it.name, it.size) })
        describe(readFile("PARAM.SFO")?.let { SfoFile.tryParse(it) })
        describeSize(0)
        describeValues()
    }

    override fun openFile(file: PackageFile): RandomSource = (parts[file.name] ?: throw missing(file)).let { source.slice(it.offset, it.size) }

    override fun close() = source.close()
}

private fun hexByte(value: Long): String = "0x" + value.toString(16).uppercase().padStart(2, '0')

internal fun missing(file: PackageFile) = UserException(t("The file {0} is missing.", file.name))
