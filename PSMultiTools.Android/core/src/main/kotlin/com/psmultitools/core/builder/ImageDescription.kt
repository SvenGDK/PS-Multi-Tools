// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.builder

import java.io.OutputStream

/**
 * The description of a package in the installation data (common/etc/pfsimage.xml): the values of param.json, all digests and sizes, the files of the container,
 * the PlayGo chunk, and the outer and the inner file system with every file.
 */
internal class ImageDescription(
    private val settings: PackageSettings,
    private val layout: ImageLayout,
    private val image: ImageResult,
    private val container: Container,
    private val param: PackageParam,
    private val playGoSize: Int,
) {
    private val isApplication = !settings.isAddOn

    /** Number of the first block of every file, by the number of its node. */
    private val firstBlocks = IntArray(layout.nodes.size)

    init {
        for (i in layout.firstTable - 1 downTo 0) layout.blocks[i].file?.let { firstBlocks[it.number] = i }
    }

    fun write(target: OutputStream) {
        val xml = XmlOutput(target)
        xml.group("package-configuration", "version", "1.0", "type", "package-info") {
            describeConfig(xml)
            describeDigests(xml)
            describeParam(xml)
            describeContainer(xml)
            describeMountImage(xml)
            xml.group("entries", "nth-of-image", 1, "num", container.files.size) {
                for (file in container.files) xml.empty("entry", "offset", hex8(file.offset), "size", hex8(file.size), "name", file.name)
            }
            describeChunks(xml)
            describeOuterImage(xml)
            describeInnerImage(xml)
        }
        xml.finish()
    }

    private fun describeConfig(xml: XmlOutput) {
        val type = if (isApplication) "GD" else "AC"
        val version = if (isApplication) param.packedContentVersion else 0
        xml.group("config", "version", param.contentVersion, "metadata", 0, "primary", "yes") {
            xml.text("content-id", settings.contentId)
            xml.text("primary-id", settings.contentId)
            xml.text("longname", "${settings.contentId}-C${digits(version.toLong() and 0xFFFFFFFFL, 8)}-M${digits(0, 16)}-$type")
            xml.text("required-system-version", param.displaySystemVersion)
            xml.text("drm-type", "none")
            xml.text("content-type", "PS5$type")
            if (isApplication) xml.text("application-type", param.drmType)
            xml.text("num-of-images", 1)
            xml.text("package-size", container.start + container.size)
            xml.text("version-date", hex8(Container.VERSION_DATE))
            xml.text("version-hash", hex8(Container.VERSION_HASH))
        }
    }

    private fun describeDigests(xml: XmlOutput) = xml.group("digests", "version", "1.2", "major-param-version", 0) {
        val names = listOf(
            "content" to PackageDigest.CONTENT, "game" to PackageDigest.GAME, "header" to PackageDigest.HEADER, "system" to PackageDigest.SYSTEM, "param" to PackageDigest.PARAM,
            "trophy" to PackageDigest.TROPHY,
        )
        for ((name, number) in names) container.digests[number]?.let { digest(xml, "$name-digest", it) }
        digest(xml, "package-digest", container.packageDigest)
    }

    private fun describeParam(xml: XmlOutput) = xml.group("params") {
        if (isApplication) xml.text("applicationDrmType", param.drmType)
        xml.text("contentId", settings.contentId)
        xml.text("contentVersion", param.contentVersion)
        xml.text("masterVersion", param.masterVersion)
        xml.text("requiredSystemSoftwareVersion", param.requiredSystemVersion)
        if (param.sdkVersion.isNotEmpty()) xml.text("sdkVersion", param.sdkVersion)
        xml.text("titleName", param.titleName)
    }

    private fun describeContainer(xml: XmlOutput) = xml.group("container", "nth-of-image", 1) {
        xml.text("container-size", hex16(container.size))
        xml.text("mandatory-size", hex16(container.mandatorySize))
        xml.text("body-offset", hex16(Container.BODY.toLong()))
        xml.text("body-size", hex16(container.size - Container.BODY))
        digest(xml, "body-digest", container.bodyDigest)
        if (isApplication) xml.text("promote-size", hex8(container.size.toInt()))
    }

    private fun describeMountImage(xml: XmlOutput) = xml.group("mount-image", "nth-of-image", 1, "nested-image", "yes") {
        xml.text("pfs-offset-align", hex16(BLOCK_SIZE))
        xml.text("pfs-size-align", hex16(BLOCK_SIZE))
        xml.text("pfs-image-offset", hex16(BLOCK_SIZE))
        xml.text("pfs-image-size", hex16(image.size))
        xml.text("fixed-info-size", hex8(FirstBlock.SIZE))
        digest(xml, "pfs-image-seed", OuterTables.PLAIN_IMAGE_SEED.toByteArray(Charsets.US_ASCII))
        digest(xml, "sblock-digest", image.digests[image.superblock])
        digest(xml, "fixed-info-digest", container.firstBlockDigest)
        xml.text("mount-image-offset", hex16(0))
        xml.text("mount-image-size", hex16(container.start + container.size))
        xml.text("container-offset", hex16(container.start))
        xml.text("supplemental-offset", hex16(container.size))
    }

    /** Everything is in one chunk, see [ImageResult.parts]. */
    private fun describeChunks(xml: XmlOutput) {
        val all = "0xffffffffffffffff"
        val places = "0x0011"
        val total = container.start
        val parts = image.parts
        xml.group("chunkinfo", "size", playGoSize, "nested", "true", "sdk", "0x00850000", "disps", places) {
            xml.text("contentid", settings.contentId)
            xml.text("languages", all, "default", 1)
            xml.group("scenarios", "num", 1, "default", 0, "groups", 0) {
                xml.group("scenario", "id", 0, "type", 33, "name", if (isApplication) "Scenario #0" else "") {
                    for (name in listOf("overall", "default")) xml.text(name, 0, "initials", 1, "num", 1, "init-size", total, "total", total)
                }
            }
            xml.group("chunks", "num", 1, "default", all) {
                xml.text(
                    "chunk", parts.indices.joinToString(" "), "id", 0, "flag", "0x80", "locus", "0x03", "language", all, "disps", places, "num", parts.size, "size", total,
                    "name", if (isApplication) "Chunk #0" else "",
                )
            }
            xml.group("outers", "num", parts.size, "overlapped", 0, "language-overlapped", 0) {
                parts.forEachIndexed { i, size -> xml.empty("outer", "id", i, "image", 0, "offset", hex16(if (i == 0) 0 else parts[0]), "size", hex16(size), "chunks", 1) }
            }
        }
    }

    private fun describeOuterImage(xml: XmlOutput) {
        val superblock = image.superblock
        val packedSize = layout.blocks.last().let { it.offset + it.packedSize }
        xml.group("pfs-image", "version", 2, "readonly", "true", "offset", BLOCK_SIZE, "metadata", container.start - image.tablesOffset - BLOCK_SIZE) {
            xml.group("sblock", "signed", "true", "encrypted", "true", "ignore-case", "true", "index-size", 32, "blocks", 1, "backups", 0) {
                describeSize(xml, image.size)
                describeNodeList(xml, 1, 5, superblock + 1L, 0)
                xml.text("seed", "0x" + hexOf(OuterTables.PLAIN_IMAGE_SEED.toByteArray(Charsets.US_ASCII)))
                xml.text("icv", "0x" + hexOf(image.superblockSeal))
            }
            xml.group("root", "size", BLOCK_SIZE, "links", 1, "imode", hex8(0x2000C), "index", superblock + 2, "inode", 0, "name", "") {
                xml.empty("file", "size", 96, "imode", hex8(0x2000C), "index", superblock + 3, "inode", 1, "name", "inode_flat_path_table")
                xml.group("dir", "size", BLOCK_SIZE, "links", 3, "imode", hex8(0x0C), "index", image.digests.count - 1, "inode", 2, "name", "uroot") {
                    xml.empty(
                        "file", "size", packedSize, "plain", layout.end, "comp", ratio(packedSize, layout.end, 0, layout.blocks.size), "imode", hex8(0x0D),
                        "index", range(0, image.packedBlocks), "inode", 3, "name", OuterTables.IMAGE_NAME,
                    )
                    xml.empty(
                        "file", "size", image.blockTable.size, "imode", hex8(0x0D), "index", range(image.packedBlocks.toLong(), superblock - image.packedBlocks), "inode", 4,
                        "name", BlockTableWriter.FILE_NAME,
                    )
                }
            }
        }
    }

    private fun describeInnerImage(xml: XmlOutput) {
        val tables = layout.tables
        val tableBlocks = layout.blocks.size - layout.firstTable
        val packedSize = packedSizeOf(layout.firstTable, tableBlocks)
        xml.group("nested-image", "version", 2, "readonly", "true", "offset", 0) {
            xml.group("sblock", "ignore-case", "true", "index-size", 32, "blocks", 1, "backups", 0) {
                describeSize(xml, layout.end)
                describeNodeList(xml, tables.nodeBlocks, layout.nodes.size, tables.start / BLOCK_SIZE + 1, 0x10)
            }
            xml.empty(
                "metadata", "size", packedSize, "plain", tables.size, "comp", ratio(packedSize, tables.size, layout.firstTable, tableBlocks), "offset", image.tablesOffset,
                "poffset", tables.start, "afid", layout.starts.size - 2,
            )
            xml.group("root", "plain", BLOCK_SIZE, "poffset", layout.nodes[0].start, "links", 1, "imode", hex8(TABLE_FLAGS), "inode", 0, "name", "") {
                for (i in 1 until ImageLayout.FIXED_NODES) {
                    val table = layout.nodes[i]
                    xml.empty("file", "plain", tables.sizeOf(table), "poffset", table.start, "imode", hex8(TABLE_FLAGS), "inode", table.number, "name", table.name)
                }
                describeFolder(xml, layout.root)
            }
        }
    }

    private fun describeFolder(xml: XmlOutput, folder: ImageFolder) {
        val attributes = ArrayList<Any>()
        attributes.addAll(listOf("plain", layout.tables.sizeOf(folder), "poffset", folder.start, "links", folder.links))
        if (folder.isSystem) attributes.addAll(listOf("mode", "0x4168", "imode", hex8(TABLE_FLAGS)))
        attributes.addAll(listOf("inode", folder.number, "name", folder.name))
        if (folder.folders.isEmpty() && folder.files.isEmpty()) {
            xml.empty("dir", *attributes.toTypedArray())
            return
        }
        xml.group("dir", *attributes.toTypedArray()) {
            for (child in folder.folders) describeFolder(xml, child)
            for (file in folder.files) describeFile(xml, file)
        }
    }

    private fun describeFile(xml: XmlOutput, file: ImageFile) {
        val attributes = ArrayList<Any>()
        if (file.size == 0L) {
            attributes.addAll(listOf("plain", 0, "poffset", file.start))
        } else {
            val first = firstBlocks[file.number]
            val count = ((file.size + ImageLayout.UNIT_SIZE - 1) / ImageLayout.UNIT_SIZE).toInt()
            val size = packedSizeOf(first, count)
            attributes.addAll(listOf("size", size, "plain", file.size))
            if (!file.isModule) attributes.addAll(listOf("comp", ratio(size, file.size, first, count)))
            attributes.addAll(listOf("offset", layout.blocks[first].offset))
        }
        // Only sce_sys and everything below it is described with its mode.
        if (file.isSystem) attributes.addAll(listOf("mode", "0x8168", "imode", hex8(if (file.isModule) SYSTEM_MODULE_FLAGS else SYSTEM_FILE_FLAGS)))
        else if (file.isModule) attributes.addAll(listOf("imode", hex8(MODULE_FLAGS)))
        attributes.addAll(listOf("inode", file.number, "afid", file.id))
        if (file.size > 0) attributes.addAll(listOf("chunk", 0))
        attributes.addAll(listOf("name", file.name))
        xml.empty("file", *attributes.toTypedArray())
    }

    private fun describeSize(xml: XmlOutput, size: Long) = xml.text("image-size", hex16(size), "block-size", BLOCK_SIZE, "num", size / BLOCK_SIZE)

    private fun describeNodeList(xml: XmlOutput, blocks: Int, nodes: Int, first: Long, flags: Int) = xml.group("super-inode", "blocks", blocks, "inodes", nodes, "root", 0) {
        xml.empty("inode", "size", blocks * BLOCK_SIZE, "links", 1, "mode", "0x0000", "imode", hex8(flags), "index", range(first, blocks))
    }

    private fun packedSizeOf(first: Int, count: Int): Long {
        var size = 0L
        for (i in first until first + count) size += layout.blocks[i].packedSize
        return size
    }

    /** The packed size in percent and how many of the blocks are packed. */
    private fun ratio(packed: Long, plain: Long, first: Int, count: Int): String {
        var smaller = 0
        for (i in first until first + count) if (layout.blocks[i].packedSize < layout.blocks[i].size) smaller++
        return "${packed * 100 / plain}% ($smaller/$count)"
    }

    private fun range(first: Long, count: Int) = if (count > 1) "$first-${first + count - 1}" else "$first"

    /** A digest has 16 bytes in every line. */
    private fun digest(xml: XmlOutput, name: String, value: ByteArray) {
        val lines = value.asList().chunked(16) { line -> line.joinToString(" ") { "0x" + digits(it.toLong() and 0xFF, 2) } }
        xml.text(name, "\n      " + lines.joinToString("\n      ") + "\n    ")
    }

    private companion object {
        const val BLOCK_SIZE = FileSystem.BLOCK_SIZE.toLong()

        // Flags of the nodes in the inner file system.
        const val TABLE_FLAGS = 0x20010
        const val SYSTEM_FILE_FLAGS = 0x20030
        const val SYSTEM_MODULE_FLAGS = 0x20050
        const val MODULE_FLAGS = 0x50

        fun hex16(value: Long) = "0x" + digits(value, 16)
        fun hex8(value: Int) = "0x" + digits(value.toLong() and 0xFFFFFFFFL, 8)
        fun digits(value: Long, count: Int) = value.toString(16).padStart(count, '0')
        fun hexOf(data: ByteArray) = data.joinToString("") { digits(it.toLong() and 0xFF, 2).uppercase() }
    }
}
