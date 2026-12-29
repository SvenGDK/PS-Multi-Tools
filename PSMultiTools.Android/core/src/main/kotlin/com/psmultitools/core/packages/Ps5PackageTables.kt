package com.psmultitools.core.packages

import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t

/** A table with details of a package. Each row has one text for each column. */
class Ps5PackageTable internal constructor(val title: String, val columns: List<String>, val rows: List<List<String>>)

/**
 * The tables of a package. The entries come from the package itself. All others are in the configuration of the publishing tools
 * (pfsimage.xml), which only packages for debug mode have in a readable form.
 */
object Ps5PackageTables {
    const val CONFIGURATION_PATH = "common/etc/pfsimage.xml"

    /** The title of a column and the attribute with its value. */
    private class Column(val title: String, val attribute: String)

    private val fileColumns = listOf(
        Column(mark("Size"), "size"), Column(mark("Unpacked"), "plain"), Column(mark("Compression"), "comp"), Column(mark("Mode"), "imode"),
        Column(mark("Index"), "index"), Column(mark("Node"), "inode"), Column(mark("Name"), "name"),
    )
    private val folderColumns = listOf(
        Column(mark("Size"), "size"), Column(mark("Links"), "links"), Column(mark("Mode"), "imode"), Column(mark("Index"), "index"), Column(mark("Node"), "inode"), Column(mark("Name"), "name"),
    )

    /** The parts of the configuration with simple values, in the order of the table. */
    private val detailParts = listOf("config", "params", "digests", "container", "mount-image")

    /** The text of the configuration, null when the package has none. */
    fun readConfiguration(pack: Ps5Package): String? = pack.readSupplement(CONFIGURATION_PATH)?.let { String(it, Charsets.UTF_8).trimStart('\uFEFF') }

    /** All tables that have content. The entries are always the first one. */
    fun read(pack: Ps5Package, configuration: String?): List<Ps5PackageTable> {
        val rows = pack.entries.map { listOf(hex(it.offset), it.size.toString(), if (it.isEncrypted) t("Yes") else "", it.name) }
        return listOf(Ps5PackageTable(t("Entries"), listOf(t("Offset"), t("Size"), t("Encrypted"), t("Name")), rows)) + (configuration?.let { parse(it) } ?: emptyList())
    }

    /** Reads the configuration. Missing parts and values are left out, they never stop the others. */
    fun parse(configuration: String): List<Ps5PackageTable> {
        val scenarios = Collector(t("Scenarios"), listOf(Column(mark("ID"), "id"), Column(mark("Type"), "type"), Column(mark("Name"), "name")))
        val chunks = Collector(
            t("Chunks"),
            listOf(
                Column(mark("ID"), "id"), Column(mark("Flag"), "flag"), Column("Locus", "locus"), Column(mark("Language"), "language"), Column("Disps", "disps"),
                Column(mark("Count"), "num"), Column(mark("Size"), "size"), Column(mark("Name"), "name"), Column(mark("Value"), ""),
            ),
        )
        val outers = Collector(
            "Outers",
            listOf(Column(mark("ID"), "id"), Column(mark("Image"), "image"), Column(mark("Offset"), "offset"), Column(mark("Size"), "size"), Column(mark("Chunks"), "chunks")),
        )
        val files = Collector(t("Files in the image"), fileColumns)
        val folders = Collector(t("Folders in the image"), folderColumns)
        val nestedFiles = Collector(t("Files in the nested image"), fileColumns)
        val nestedFolders = Collector(t("Folders in the nested image"), folderColumns)
        val details = detailParts.associateWith { mutableListOf<List<String>>() }

        XmlText.read(
            configuration,
            problem = { t("The configuration in the package is damaged.") },
            start = { element ->
                when (element.name) {
                    "scenario" -> if (element.isAt("chunkinfo", "scenarios", "scenario")) scenarios.add(element)
                    "outer" -> if (element.isAt("chunkinfo", "outers", "outer")) outers.add(element)
                    "file" -> if (isInImage(element, "pfs-image")) files.add(element) else if (isInImage(element, "nested-image")) nestedFiles.add(element)
                    "dir" -> if (isInImage(element, "pfs-image")) folders.add(element) else if (isInImage(element, "nested-image")) nestedFolders.add(element)
                }
                if (element.isAt("chunkinfo", "chunks", "chunk") || detailsOf(element, details) != null) element.keepsText = true
            },
            end = { element ->
                if (element.isAt("chunkinfo", "chunks", "chunk")) chunks.add(element)
                if (!element.hasElements) detailsOf(element, details)?.add(listOf(element.parent!!.name, element.name, compact(element.text)))
            },
        )
        val tables = listOf(scenarios, chunks, outers, files, folders, nestedFiles, nestedFolders).map { it.toTable() }
        return (tables + Ps5PackageTable(t("Details"), listOf(t("Part"), t("Name"), t("Value")), details.values.flatten())).filter { it.rows.isNotEmpty() }
    }

    private class Collector(private val title: String, private val columns: List<Column>) {
        private val rows = mutableListOf<List<String>>()

        fun add(element: XmlElement) {
            rows += columns.map {
                when (it.attribute) {
                    "" -> element.text.trim().toString()
                    "name" -> pathOf(element)
                    else -> element.attribute(it.attribute)
                }
            }
        }

        fun toTable() = Ps5PackageTable(title, columns.map { t(it.title) }, rows)
    }

    /** The rows for a value directly below one of the parts, or null for all other elements. */
    private fun detailsOf(element: XmlElement, details: Map<String, MutableList<List<String>>>): MutableList<List<String>>? {
        val part = element.parent?.takeIf { it.parent != null && it.parent.parent == null } ?: return null
        return details[part.name]
    }

    private fun isInImage(element: XmlElement, image: String): Boolean = generateSequence(element.parent) { it.parent }.any { it.isAt(image, "root") }

    /** Name with all folders above it. */
    private fun pathOf(element: XmlElement): String {
        val folders = generateSequence(element.parent) { it.parent }.takeWhile { it.name == "dir" }.map { it.attribute("name") }.toList()
        return (folders.reversed() + element.attribute("name")).joinToString("/")
    }

    /** Checksums are written as "0x8e 0xcf ..." over two lines. */
    private fun compact(value: CharSequence): String {
        val parts = value.split(' ', '\t', '\r', '\n').filter { it.isNotEmpty() }
        return if (parts.size > 4 && parts.all { it.length == 4 && it.startsWith("0x") }) parts.joinToString("") { it.substring(2) }.uppercase() else parts.joinToString(" ")
    }

    private fun hex(value: Long): String = "0x" + value.toString(16).uppercase().padStart(8, '0')
}
