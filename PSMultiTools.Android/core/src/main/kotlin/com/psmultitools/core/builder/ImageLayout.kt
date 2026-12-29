// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.builder

import com.psmultitools.core.io.UserException
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t

/** A file or folder of the inner image. The tables beside the application and the root of the application have no folder above. */
internal sealed class ImageNode(val name: String, val parent: ImageFolder?) {
    /** Path from the root of the application, empty for the root itself. */
    val path: String = if (parent == null) "" else if (parent.path.isEmpty()) name else "${parent.path}/$name"

    /** True for sce_sys and everything in it. */
    val isSystem get() = path.startsWith("${SourceTree.SYSTEM_FOLDER}/") || path == SourceTree.SYSTEM_FOLDER

    /** Number of the node. */
    var number = 0

    /** Place in the plain image. */
    var start = 0L

    /** Place of the entry in the list of the folder above. */
    var entryOffset = 0
}

internal class ImageFolder(name: String, parent: ImageFolder?) : ImageNode(name, parent) {
    val folders = ArrayList<ImageFolder>()
    val files = ArrayList<ImageFile>()

    /** A folder is named by itself, by the folder above and by every folder in it. The root counts once more. */
    val links get() = 2 + folders.size + if (parent == null) 1 else 0
}

internal class ImageFile(name: String, parent: ImageFolder?, val source: SourceFile) : ImageNode(name, parent) {
    val size get() = source.size

    /** Modules are stored as they are, in areas of 64 KB without other files. */
    val isModule get() = source.isModule

    /** Number of the file in the order of the data. */
    var id = 0
}

/** What a block of the inner image contains. */
internal enum class BlockContent {
    /** A file or a part of it. */
    File,

    /** The unused area between the last file and the tables. */
    Empty,

    /** The tables of the file system. */
    Tables,
}

/** A block of at most 256 KB: its place in the plain image and, after packing, its place in the package. */
internal class ImageBlock(val content: BlockContent, val file: ImageFile?, val size: Int) {
    /** Place in the plain image. */
    var start = 0L

    /** The block table gets a record with the full place in front of this block. */
    var hasPosition = false

    // Everything below is set when the block is packed.

    /** Place in the packed image. */
    var offset = 0L

    /** The block does not directly follow the one in front of it, see [PackedBlock.bytesInFront]. */
    var isMoved = false
    var packedSize = 0

    /** Packed size of the first 128 KB. */
    var firstPackedSize = 0

    /** How both halves are stored, see [PackedBlock.kinds]. */
    var kinds = 0

    /** Checksum of the plain data. */
    var checksum = 0L

    /** Checksum of the first 64 KB. */
    var shortChecksum = 0L

    /** The block belongs to an executable module. */
    val isModule get() = file != null && file.isModule

    /** Number of records in the block table. */
    val records get() = if (hasPosition) 2 else 1

    /** Modules, other files, the empty area and the tables have areas of their own. Each one starts at a multiple of 64 KB in the package. */
    fun isInAreaOf(other: ImageBlock) = content == other.content && isModule == other.isModule

    /** True when the block can take the place of another one with the same data. */
    val canBeShared get() = !isModule && content != BlockContent.Tables

    /** Takes the place of a block with the same data. */
    fun shareWith(other: ImageBlock) {
        offset = other.offset
        isMoved = other.isMoved
        packedSize = other.packedSize
        firstPackedSize = other.firstPackedSize
        kinds = other.kinds
        checksum = other.checksum
        shortChecksum = other.shortChecksum
    }
}

/**
 * The arrangement of the inner image (pfs_image.dat): the order of the files, their places, the tables of the file system and the list of blocks. It
 * follows the packages of the publishing tools.
 *
 * The image is written in one go. The order of the files and their blocks are known at the start. The places in the plain image depend a little on
 * the ones in the package, so they are given after the last file was packed: first all blocks of the files and of the empty area have to be packed, then
 * [arrange] gives them their places and adds the tables. At the end [complete] finishes the list of blocks.
 *
 * Layout of the plain image:
 *
 *     files        sce_sys first, then all others in the order of their upper-case paths, folder by folder
 *     empty area   up to the next multiple of 256 KB, at least 3.75 MB. Images without data have none
 *     tables       superblock, nodes, list of the root, three tables, one list for every folder
 */
internal class ImageLayout(files: List<SourceFile>, emptyFolders: List<String>) {
    /** The blocks in the order of their place: the files and the empty area, after [arrange] also the tables. */
    val blocks = ArrayList<ImageBlock>()

    /** Number of the first block of the tables, after [arrange]. */
    var firstTable = 0
        private set

    /** The root of the application. */
    val root = ImageFolder("uroot", null)

    /** All folders from the top. */
    val folders = ArrayList<ImageFolder>()

    /** All nodes by their number. The first ones are the root of the image and its three tables. All folders follow, then the files. */
    val nodes = ArrayList<ImageNode>()

    /** All files with content, in the order of their place. */
    val data: List<ImageFile>
    val emptyFiles: List<ImageFile>

    /** The tables of the file system, after [arrange]. */
    lateinit var tables: ImageTables
        private set

    /** Size of the plain image. */
    val end get() = tables.start + tables.size

    /** Number of gaps between small files. */
    var gaps = 0
        private set

    /** Start of every file, every gap, the empty area and the tables, and the end of the image. */
    val starts = ArrayList<Long>()

    /** The number of the node of each start, -1 for gaps and areas. The empty files follow. */
    private val owners = ArrayList<Int>()

    /** Number of records in the block table without the two at its end. */
    var records = 0
        private set

    init {
        // Two spellings of a folder are one folder. The first one is used.
        val known = HashMap<String, ImageFolder>()
        val names = HashMap<String, String>()
        known[""] = root
        for (file in files) {
            checkName(file.path, names)
            val slash = file.path.lastIndexOf('/')
            val folder = folderOf(if (slash < 0) "" else file.path.substring(0, slash), known, names)
            folder.files += ImageFile(file.path.substring(slash + 1), folder, file)
        }
        for (path in emptyFolders) folderOf(path, known, names)

        collectFolders(root)
        nodes += ImageFolder("", null)
        for (name in TABLE_NAMES) nodes += ImageFile(name, null, SourceFile(name, ByteArray(0)))
        nodes += folders
        collectFiles(root)
        nodes.forEachIndexed { i, node -> node.number = i }

        val all = nodes.subList(FIXED_NODES + folders.size, nodes.size).map { it as ImageFile }
        data = inOrder(all.filter { it.size > 0 })
        emptyFiles = inOrder(all.filter { it.size == 0L })
        for (file in data) {
            for (done in 0 until file.size step UNIT_SIZE.toLong()) blocks += ImageBlock(BlockContent.File, file, minOf(UNIT_SIZE.toLong(), file.size - done).toInt())
        }
        addEmptyArea()
    }

    private fun folderOf(path: String, known: HashMap<String, ImageFolder>, names: HashMap<String, String>): ImageFolder {
        checkCharacters(path)
        val key = path.lowercase()
        known[key]?.let { return it }
        checkName(path, names)
        val slash = path.lastIndexOf('/')
        val parent = folderOf(if (slash < 0) "" else path.substring(0, slash), known, names)
        val folder = ImageFolder(path.substring(slash + 1), parent)
        parent.folders += folder
        known[key] = folder
        return folder
    }

    /** The file system ignores upper and lower case, and its names have one byte for every character. */
    private fun checkName(path: String, names: HashMap<String, String>) {
        checkCharacters(path)
        val other = names.put(path.lowercase(), path) ?: return
        throw UserException(t(mark("LibProsperoPkg", "'{0}' and '{1}' cannot be packed together. Upper and lower case are the same in a package."), path, other))
    }

    private fun checkCharacters(path: String) {
        if (path.any { it !in ' '..'~' }) {
            throw UserException(t(mark("LibProsperoPkg", "'{0}' cannot be packed. The names in a package can only have printable ASCII characters."), path))
        }
    }

    private fun collectFolders(folder: ImageFolder) {
        folder.folders.sortBy { it.name }
        folder.files.sortBy { it.name }
        folders += folder
        for (child in folder.folders) collectFolders(child)
    }

    /** The files begin with the ones in the deepest folder. */
    private fun collectFiles(folder: ImageFolder) {
        for (child in folder.folders) collectFiles(child)
        nodes += folder.files
    }

    /**
     * The keystone is the first file, then the rest of sce_sys and all others by their upper-case path. The paths are compared folder by folder, so the
     * content of "Resources" is in front of "resources.assets".
     */
    private fun inOrder(files: List<ImageFile>): List<ImageFile> = files
        .map { file ->
            val rank = if (file.path == KEYSTONE) '0' else if (file.isSystem) '1' else '2'
            rank + file.path.uppercase().replace('/', '\u0000') to file
        }
        .sortedBy { it.first }
        .map { it.second }

    /** The empty area ends at a multiple of 256 KB. Gaps between the files are complete units, so its size is known without them. */
    private fun addEmptyArea() {
        if (data.isEmpty()) return
        var rest = EMPTY_AREA_SIZE - (data.sumOf { it.size } % UNIT_SIZE).toInt()
        while (rest > 0) {
            blocks += ImageBlock(BlockContent.Empty, null, minOf(UNIT_SIZE, rest))
            rest -= UNIT_SIZE
        }
    }

    /** True for the starts that no block belongs to: gaps between files and the end of the image. */
    fun isUnused(start: Int) = start == starts.size - 1 || start < starts.size - 3 && owners[start] < 0

    /** Gives every file its place in the plain image and adds the tables. All blocks have to be packed. */
    fun arrange() {
        for (i in blocks.indices) countRecords(i, i > 0 && blocks[i].offset == blocks[i - 1].offset + blocks[i - 1].packedSize)
        val tablesStart = placeFiles()
        tables = ImageTables(this, tablesStart, owners)
        starts += end

        firstTable = blocks.size
        for (done in 0 until tables.size step UNIT_SIZE.toLong()) {
            blocks += ImageBlock(BlockContent.Tables, null, minOf(UNIT_SIZE.toLong(), tables.size - done).toInt()).also { it.start = tablesStart + done }
        }
    }

    /** Counts the records of the tables. All blocks have to be packed. */
    fun complete() {
        for (i in firstTable until blocks.size) countRecords(i, i > firstTable && blocks[i].offset == blocks[i - 1].offset + blocks[i - 1].packedSize)
        // The block table ends with a full place.
        makeRoom(blocks.size)
    }

    /**
     * Files follow each other without gaps. Only when too many of them would start in the same 256 KB, the next one goes to the same place of the
     * following 256 KB. The same is true for the empty area. Returns the start of the tables.
     */
    private fun placeFiles(): Long {
        var position = 0L
        var unit = 0L
        var unitRecords = 0
        var block = 0

        fun addStart(owner: Int) {
            starts += position
            owners += owner
        }

        fun leaveGap() {
            if (position / UNIT_SIZE != unit || unitRecords + blocks[block].records <= RECORDS_PER_UNIT) return
            addStart(-1)
            position += UNIT_SIZE
            gaps++
        }

        fun place() {
            if (position / UNIT_SIZE != unit) {
                unit = position / UNIT_SIZE
                unitRecords = 0
            }
            unitRecords += blocks[block].records
            blocks[block].start = position
            position += blocks[block].size
            block++
        }

        for (file in data) {
            leaveGap()
            file.id = starts.size
            file.start = position
            addStart(file.number)
            val end = position + file.size
            while (position < end) place()
        }

        val filesEnd = position
        if (block < blocks.size) {
            leaveGap()
            addStart(-1)
            while (block < blocks.size) place()
        }
        addStart(-1)

        for (file in emptyFiles) {
            file.start = filesEnd
            file.id = owners.size
            owners += file.number
        }
        return position
    }

    /** Counts the records of a block. A block that does not directly follow the one in front of it needs a full place, and every 16th record is a full place, too. */
    private fun countRecords(block: Int, isBehindPrevious: Boolean) {
        if (!isBehindPrevious) makeRoom(block)
        blocks[block].hasPosition = !isBehindPrevious || records % RECORDS_PER_GROUP == 0
        records += blocks[block].records
    }

    /**
     * Two full places never follow each other. When a block needs one at the last position of a group, an earlier block of the group gets one, so that
     * everything behind it moves by one.
     */
    private fun makeRoom(block: Int) {
        if (records % RECORDS_PER_GROUP != RECORDS_PER_GROUP - 1) return
        var earlier = block - 1
        while (blocks[earlier].hasPosition) earlier--
        blocks[earlier].hasPosition = true
        records++
    }

    companion object {
        /** The blocks of the image have at most this size. The block table counts in units of it. */
        const val UNIT_SIZE = KrakenFormat.BLOCK_SIZE

        /** The first nodes are the root of the image and its three tables. */
        const val FIXED_NODES = 4
        private val TABLE_NAMES = listOf("inode_flat_path_table", "apr_flat_path_table", "afid_to_ino_table")

        /** The largest number of records for 256 KB of the plain image. */
        private const val RECORDS_PER_UNIT = 32

        /** The first of so many records is always a full place. */
        private const val RECORDS_PER_GROUP = 16

        private const val EMPTY_AREA_SIZE = 0x400000
        private const val KEYSTONE = "sce_sys/keystone"
    }
}
