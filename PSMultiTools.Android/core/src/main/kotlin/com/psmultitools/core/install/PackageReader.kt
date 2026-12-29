package com.psmultitools.core.install

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.downloads.FileDownload
import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.describe
import com.psmultitools.core.net.HttpSource
import com.psmultitools.core.packages.PackageMerger
import com.psmultitools.core.packages.PackageSummary
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import java.net.URI

/** Reads title, icon and version of packages for the sender. */
object PackageReader {
    /** The packages of the chosen files, and one message for every file that cannot be sent. */
    class Found(val packages: List<SendPackage>, val problems: List<String>)

    /** Reads files that belong together, for example a game and its update. The parts of a split package become one entry, and the console gets them as one file. */
    fun fromFiles(files: List<StorageFile>, operation: Operation): Found {
        val packages = ArrayList<SendPackage>()
        val problems = ArrayList<String>()
        files.forEachIndexed { i, file ->
            operation.throwIfCancelled()
            operation.report(i.toLong(), files.size.toLong(), file.name)
            try {
                packages += fromFile(file, files)
            } catch (error: Exception) {
                problems += describe(error)
            }
        }
        return Found(packages.distinctBy { it.key }, problems.distinct())
    }

    private fun fromFile(file: StorageFile, others: List<StorageFile>): SendPackage = try {
        create(file.name, keyOf(file), file::open)
    } catch (error: UserException) {
        // One part of a split package is no package of its own.
        val set = PackageMerger.findWith(file, others)
        if (set == null) throw if (PackageMerger.isPart(file.name)) UserException(t("{0} is one part of a split package. Add all of its parts at once.", file.name)) else error
        create("${set.name}.pkg", keyOf(set.parts[0]), set::open)
    }

    private fun keyOf(file: StorageFile): String = "${file.location}|${file.modified}"

    /**
     * Reads a package on a web server without downloading it.
     * @param isRelayed This device loads the package and passes it on. Otherwise the console loads it itself.
     */
    fun fromAddress(address: String, isRelayed: Boolean, operation: Operation): SendPackage {
        if (isRelayed) return create(HttpSource.nameOf(address).ifEmpty { address }, address) { HttpSource.open(address) }
        val file = FileDownload().probe(address, operation)
        val title = FileNames.stem(file.fileName).ifEmpty { hostOf(address) }
        if (!file.canResume) return SendPackage(title, file.fileName, address, file.size ?: 0, address = address)
        // The addresses of some servers end after a while, so the console gets the one that the user has entered.
        return create(file.fileName, address, address) { HttpSource.open(address) }
    }

    /** A package whose address does not answer this device. The console may still reach it. */
    fun unknown(address: String): SendPackage {
        val name = HttpSource.nameOf(address)
        return SendPackage(name.ifEmpty { hostOf(address) }, name, address, 0, address = address)
    }

    private fun hostOf(address: String): String = URI(address).host

    private fun create(name: String, key: String, open: () -> RandomSource): SendPackage = create(name, key, null, open)

    private fun create(name: String, key: String, address: String?, open: () -> RandomSource): SendPackage {
        val summary = open().use { PackageSummary.read(it, name) }
        if (summary.hasOnlyDetails) throw UserException(t("{0} only contains the details of a PS5 package. Merge the parts of the package first.", name))
        if (!summary.isComplete) {
            throw UserException(t("{0} is incomplete: {1} is missing at the end. Download it again, or merge its parts first.", name, ByteSize.format(summary.packageSize - summary.fileSize)))
        }
        return SendPackage(
            summary.title, name, key, summary.fileSize, summary.contentId, summary.contentTypeName.ifEmpty { "GD" }, summary.digest.uppercase(), summary.icon,
            order = minOf(summary.kind.ordinal, 3),
            kindText = Texts.listOf(listOf(summary.kind.label, if (summary.version.isEmpty()) null else t("Version {0}", summary.version))),
            isForPs5 = summary.console == ConsoleId.PS5,
            address = address,
            open = if (address == null) open else null,
        )
    }
}
