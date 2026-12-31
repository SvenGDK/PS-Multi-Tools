package com.psmultitools.core.packages

import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.JoinedSource
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.copyTo
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.i64be
import com.psmultitools.core.io.i64le
import com.psmultitools.core.io.quietly
import com.psmultitools.core.io.readAt
import com.psmultitools.core.io.readUpTo
import com.psmultitools.core.io.requireSpace
import com.psmultitools.core.io.u32be
import com.psmultitools.core.io.write
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import java.io.IOException

/**
 * The parts of one split package, in the order they belong together.
 * @property name Common part of the file names, for example "UP0000-PPSA00000_00-NAME000000000000".
 * @property size Size of all parts together.
 * @property problem Why the parts cannot be merged, or null.
 */
class PackageSet internal constructor(val name: String, val parts: List<StorageFile>, val size: Long, val problem: String?) {
    val outputName: String get() = "$name-merged.pkg"

    /** All parts as one package, for example for [PackageSummary] or for a console that installs it. Nothing is copied. */
    fun open(): RandomSource {
        problem?.let { throw UserException(Texts.titled(name, it)) }
        val sources = mutableListOf<RandomSource>()
        try {
            parts.forEach { sources += it.open() }
            return JoinedSource(sources)
        } catch (error: Exception) {
            sources.forEach { quietly { it.close() } }
            throw error
        }
    }

    override fun toString(): String = name
}

/**
 * What [PackageMerger.find] has found.
 * @property skipped Names of the packages that are complete already and of other files.
 */
class PackageSets internal constructor(val sets: List<PackageSet>, val skipped: List<String>)

/**
 * Joins split packages of PS4 and PS5: "name_0.pkg", "name_1.pkg" ... and the last part "name_sc.pkg".
 * When a package has only two files, the first one is "name.pkg".
 */
object PackageMerger {
    private class Part(val name: String, val number: Int, val file: StorageFile)

    // Android's \d would also accept the digits of other scripts.
    private val partName = Regex("""^(.+)_([0-9]{1,4}|sc)\.pkg$""", RegexOption.IGNORE_CASE)
    private const val LAST = Int.MAX_VALUE
    private const val CONTAINER = 0x7F434E54L
    private const val IMAGE = 0x7F464948L

    /** Finds all split packages in a folder. */
    fun find(folder: StorageFolder, onlyName: String? = null): PackageSets = find(folder.list().filterIsInstance<StorageFile>(), onlyName)

    /** Finds all split packages in a list of files and puts their parts into the right order. Files without the ending ".pkg" are left out. */
    fun find(files: List<StorageFile>, onlyName: String? = null): PackageSets {
        val parts = mutableListOf<Part>()
        val skipped = mutableListOf<String>()
        for (file in files.filter { it.name.endsWith(".pkg", ignoreCase = true) }.sortedBy { it.name.lowercase() }) {
            if (file.name.endsWith("-merged.pkg", ignoreCase = true)) continue
            val part = partOf(file) ?: if (pairOf(file, files).isEmpty()) null else Part(FileNames.stem(file.name), 0, file)
            if (part == null) skipped += file.name else parts += part
        }
        val sets = parts.groupBy { it.name.lowercase() }.values
            .filter { onlyName == null || it[0].name.equals(onlyName, ignoreCase = true) }
            .map { set -> check(set[0].name, set.sortedBy { it.number }) }
        return PackageSets(sets, skipped)
    }

    /** The split package that a file belongs to. Null when the file is no part or the only one. The list has to contain the file itself. */
    fun findWith(part: StorageFile, files: List<StorageFile>): PackageSet? {
        val name = partOf(part)?.name ?: FileNames.stem(part.name)
        return find(files, name).sets.firstOrNull { set -> set.parts.size > 1 && set.parts.any { it.name.equals(part.name, ignoreCase = true) } }
    }

    /** True when a file has the name of a part, such as "name_0.pkg" or "name_sc.pkg". */
    fun isPart(name: String): Boolean = partName.matches(name)

    /**
     * "name.pkg" and "name_sc.pkg" when they are the only two files of a package. Empty when [file] is none of them.
     * @param files All files of the folder.
     */
    internal fun pairOf(file: StorageFile, files: List<StorageFile>): List<StorageFile> {
        val part = partOf(file)
        if (part != null && part.number != LAST) return emptyList()
        val name = part?.name ?: FileNames.stem(file.name)
        val parts = files.filter { it.name.startsWith(name, ignoreCase = true) }.mapNotNull(::partOf).filter { it.name.equals(name, ignoreCase = true) }
        // With numbered parts the file without a number is another package.
        val last = parts.firstOrNull()?.takeIf { parts.all { other -> other.number == LAST } } ?: return emptyList()
        val first = files.firstOrNull { it.name.equals("$name.pkg", ignoreCase = true) }?.takeIf(::isFirstOfTwo) ?: return emptyList()
        return listOf(first, last.file)
    }

    /** True for a file such as "name.pkg" that only is the start of a package. Its header names a place behind its own end, where "name_sc.pkg" follows. */
    internal fun isFirstOfTwo(file: StorageFile): Boolean = !isPart(file.name) && try {
        file.open().use { source ->
            val header = source.readUpTo(0, 0x60)
            header.size == 0x60 && header.u32be(0) == IMAGE && known(header.i64le(0x58)) >= source.size
        }
    } catch (_: IOException) {
        false
    }

    /** Writes "name-merged.pkg". The parts are not changed. */
    fun merge(set: PackageSet, target: StorageFolder, operation: Operation): StorageFile {
        set.problem?.let { throw UserException(Texts.titled(set.name, it)) }
        target.requireSpace(set.size)
        return target.write(set.outputName) { output ->
            set.parts.forEachIndexed { i, part ->
                operation.log(t("Adding {0}", part.name))
                part.open().use { it.copyTo(output, operation, doneBefore = output.position, total = set.size, status = t("Merging part {0} of {1}", i + 1, set.parts.size)) }
            }
            if (output.position != set.size) throw UserException(t("A part changed its size while it was being merged. Start again when all downloads are finished."))
        }
    }

    private fun partOf(file: StorageFile): Part? {
        val (name, number) = partName.matchEntire(file.name)?.destructured ?: return null
        return Part(name, number.toIntOrNull() ?: LAST, file)
    }

    private fun check(name: String, parts: List<Part>): PackageSet {
        val size = parts.sumOf { it.file.size }
        val problem = try {
            findProblem(parts, size)
        } catch (error: Exception) {
            // The other packages have nothing to do with it.
            describe(error)
        }
        return PackageSet(name, parts.map { it.file }, size, problem)
    }

    private fun findProblem(parts: List<Part>, size: Long): String? {
        fun fileName(number: Int) = "${parts[0].name}_$number.pkg"
        if (parts[0].number != 0) return t("The first part {0} is missing.", fileName(0))
        for (i in 1 until parts.size) {
            val number = parts[i].number
            if (number == LAST) break
            if (number == parts[i - 1].number) return t("Part {0} exists twice.", number)
            if (number != i) return t("Part {0} is missing.", fileName(i))
        }
        if (parts.size == 1) return t("Only one part was found, so there is nothing to merge.")

        // The header of the first part tells where the data has to end.
        val header = parts[0].file.open().use { it.readUpTo(0, 0x440) }
        if (header.size < 0x440) return t("The first part is too small.")
        if (header.u32be(0) == CONTAINER) {
            val expected = known(header.i64be(0x430))
            if (size >= expected) return null
            return t("The parts are smaller than the package: {0} of {1}. A part is missing or incomplete.", ByteSize.format(size), ByteSize.format(expected))
        }
        if (header.u32be(0) != IMAGE) return t("The first part is not the start of a PS4 or PS5 package.")
        val container = known(header.i64le(0x58))
        val last = readAcross(parts, container, 0x30)
        if (last.isEmpty() || last.u32be(0) != CONTAINER) return t("The last part (_sc.pkg) does not match the others, or a part is missing or incomplete.")
        // The start and the size of its content.
        val expected = known(known(last.i64be(0x20)) + known(last.i64be(0x28)))
        return if (size - container < expected) t("The last part is incomplete: {0} of {1}.", ByteSize.format(size - container), ByteSize.format(expected)) else null
    }

    /** A damaged number can be larger than every file. As a negative one it would look like a small one. */
    private fun known(number: Long): Long = if (number < 0) Long.MAX_VALUE else number

    /** Reads bytes at a position of the merged file. Empty when they are not there. */
    private fun readAcross(parts: List<Part>, position: Long, count: Int): ByteArray {
        var place = position
        for (part in parts) {
            val length = part.file.size
            if (place < length) return if (place <= length - count) part.file.open().use { it.readAt(place, count) } else ByteArray(0)
            place -= length
        }
        return ByteArray(0)
    }
}
