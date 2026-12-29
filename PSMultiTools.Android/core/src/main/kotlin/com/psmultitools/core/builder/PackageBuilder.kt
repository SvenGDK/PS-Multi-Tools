// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.builder

import com.psmultitools.core.extract.Ps5Container
import com.psmultitools.core.extract.Ps5ImageOpener
import com.psmultitools.core.extract.Sha3
import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.RandomTarget
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.describe
import com.psmultitools.core.io.putI32le
import com.psmultitools.core.packages.Crc32C
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import java.io.Closeable
import java.io.EOFException

/**
 * Builds a fake-signed package. The steps:
 *
 *     1. [ProgramSigner]        fake-signs the programs
 *     2. [PackageSource]        sorts the files: some belong into the container, all others into the image
 *     3. [ImageLayout]          arranges the files of the image
 *     4. [ImageWriter]          packs and writes the image in one go
 *     5. [FirstBlock]           makes the first block
 *     6. [ContainerWriter]      writes the container with all hashes and its signature
 *     7. [InstallationArchive]  writes the installation data
 *
 * At the end the package is opened like every other one to compare its files, and only then it gets its name.
 *
 * A console with kstuff accepts the package because of three things: the programs have the type of fake-signed ones, the image is not encrypted and has a mark in
 * its superblock, and the license is a test license. Everything else is as in the packages of the publishing tools.
 *
 * @param passcode The passcode with 32 characters. The default one has only zeros.
 * @param isPacked Packs the files. Without it the build is faster and the package is larger.
 * @param entitlementKey The 16 bytes of an add-on that its application can ask for, or null.
 * @param encrypt Encrypts the keys and the digest of the header.
 */
internal class PackageBuilder(
    private val passcode: String,
    private val isAddOn: Boolean,
    private val isPacked: Boolean,
    private val entitlementKey: ByteArray?,
    private val operation: Operation,
    private val encrypt: Encrypt = PackageRsa::encrypt,
) {
    /** Everything the user should know about the package, for example a picture that cannot be read. */
    val warnings = ArrayList<String>()

    /** Builds the package. The content ID and the versions come from param.json. */
    fun build(files: SourceTree, folder: StorageFolder, name: String): StorageFile {
        if (passcode.length != 32) throw FormatException(t(mark("LibProsperoPkg", "The passcode must have exactly 32 characters.")))
        if (!passcode.all { it in 'a'..'z' || it in 'A'..'Z' || it in '0'..'9' || it == '-' || it == '_' }) {
            throw FormatException(t(mark("LibProsperoPkg", "The passcode can only have letters without accents, digits, - and _.")))
        }
        val param = PackageSource.readParam(files, isAddOn)
        checkContentId(param.contentId)
        operation.log(t(mark("LibProsperoPkg", "Reading the files...")))
        val used = PackageSource.leaveOutUnused(files, isAddOn, operation)
        if (!isAddOn && !param.hasLink && used.find(ProgramSigner.MAIN_PROGRAM) == null) {
            warnings += t(mark("LibProsperoPkg", "There is no eboot.bin. A console cannot start the application."))
        }
        val signed = ProgramSigner.sign(used, param.sdkVersionNumber, warnings, operation)
        val settings = PackageSettings(param.contentId, passcode, isAddOn, isPacked, entitlementKey)
        val source = PackageSource.read(signed, param, settings, warnings, operation)
        for (path in ProgramSigner.findEncrypted(signed)) {
            warnings += t(mark("LibProsperoPkg", "{0} is encrypted and cannot start. The package needs a readable copy of it."), path)
        }
        val layout = ImageLayout(source.imageFiles, source.folders)
        val count = Texts.number(layout.data.size + layout.emptyFiles.size.toLong())
        operation.log(t(mark("LibProsperoPkg", "{0} file(s) for the image, {1} bytes."), count, Texts.number(layout.data.sumOf { it.size })))

        val result = folder.create(name).use { file ->
            write(file.target, settings, source, param, layout)
            operation.log(t(mark("LibProsperoPkg", "Checking the package...")))
            operation.report(1, 1, t("Checking the package"))
            check(file.target, layout)
            file.commit()
        }
        operation.log(t(mark("LibProsperoPkg", "Done: {0} ({1} bytes)."), result.name, Texts.number(result.size)))
        return result
    }

    private fun checkContentId(id: String) {
        if (id.isEmpty()) throw FormatException(t(mark("LibProsperoPkg", "The content ID is missing, and param.json has none.")))
        if (!Regex("[A-Z]{2}[0-9]{4}-[A-Z]{4}[0-9]{5}_00-[A-Z0-9]{16}").matches(id)) {
            throw FormatException(t(mark("LibProsperoPkg", "The content ID {0} cannot be used. It has to look like UP9000-PPSA00000_00-PROSPERO00000000."), id))
        }
    }

    /** Writes all parts of the package. */
    private fun write(target: RandomTarget, settings: PackageSettings, source: PackageSource, param: PackageParam, layout: ImageLayout) {
        // The first block is written at the end, when everything is known.
        target.write(0, ByteArray(FirstBlock.SIZE))
        operation.log(t(mark("LibProsperoPkg", "Packing the files...")))
        operation.report(0, 1, t("Packing the files"))
        val partOfFiles = PART_OF_CONTENT * partOfFiles(layout, source.pictures)
        source.pictures.progress = operation.part(partOfFiles, PART_OF_CONTENT)
        val image = ImageWriter(layout, target, FirstBlock.SIZE.toLong(), isPacked, operation.part(0.0, partOfFiles)).write()

        operation.log(t(mark("LibProsperoPkg", "Writing the container and the installation data...")))
        val firstBlock = FirstBlock.create(layout, image, param.packedContentVersion)
        val paths = (layout.data + layout.emptyFiles).map { it.path }
        val chunks = PlayGoFiles.createChunks(settings.contentId, image.parts, hasLabels = !isAddOn)
        val files = source.containerFiles + listOf(
            PackageSource.createdFile(ContainerFile.IMAGE_DIGESTS, image.digests.count.toLong() * Sha3.SIZE) { StoredDigests(image.digests) },
            PackageSource.createdFile(ContainerFile.PLAYGO_CHUNKS, chunks),
            PackageSource.createdFile(ContainerFile.PLAYGO_HASHES, PlayGoFiles.createHashTable(paths)),
            PackageSource.createdFile(ContainerFile.PLAYGO_FILES, PlayGoFiles.createFileChunks(paths.size)),
        )
        val container = ContainerWriter(settings, files, image, firstBlock, target, encrypt, operation).write()

        val archive = InstallationArchive(target, container.start + container.size, operation)
        val naps = NapsData(layout, image)
        val sizes = naps.createSizes()
        archive.add("common/etc/naps_meta_18.dat") { naps.writeRecords(it, sizes) }
        for (number in intArrayOf(300, 301, 302, 308)) archive.add("common/etc/naps_meta_$number.dat", sizes)
        archive.add("common/etc/pfsimage.xml") { ImageDescription(settings, layout, image, container, param, chunks.size).write(it) }
        archive.add("common/etc/playgo-chunk.dat", chunks)
        archive.add("config/${settings.contentId}/playgo-chunk.crc") { output ->
            val row = ByteArray(4)
            output.write(row.also { it.putI32le(0, Crc32C.of(firstBlock)) })
            for (list in listOf(image.checksums, container.checksums)) for (i in 0 until list.count) output.write(row.also { it.putI32le(0, list[i]) })
        }
        archive.finish()
        target.write(0, firstBlock)
        operation.throwIfCancelled()
    }

    /** The share of the files in the time of the build. The rest is for the pictures, which need much more time for every byte. */
    private fun partOfFiles(layout: ImageLayout, pictures: DdsPictures): Double {
        val files = layout.data.sumOf { it.size } + 1.0
        return files / (files + pictures.pixels.toDouble() * if (isPacked) PACKED_BYTES_PER_PIXEL else STORED_BYTES_PER_PIXEL)
    }

    /** Opens the finished package like every other one and compares its files with the ones of the source. */
    private fun check(file: RandomSource, layout: ImageLayout) {
        val expected = (layout.data + layout.emptyFiles).sortedBy { it.path }
        // The messages about opening a package are of no use here.
        val quiet = Operation()
        val files = try {
            operation.watch(Closeable(quiet::cancel)) {
                Ps5Container.open(file, "", null).use { container ->
                    Ps5ImageOpener(file, container, passcode, quiet).open().use { opened -> opened.tree.files.sortedBy { it.path } }
                }
            }
        } catch (error: UserException) {
            throw UserException(t(mark("LibProsperoPkg", "The new package cannot be read. {0}"), describe(error)), error)
        } catch (error: EOFException) {
            throw UserException(t(mark("LibProsperoPkg", "The new package cannot be read. {0}"), describe(error)), error)
        }
        if (files.size != expected.size || files.indices.any { files[it].path != expected[it].path || files[it].contentSize != expected[it].size }) {
            throw UserException(t(mark("LibProsperoPkg", "The new package does not contain the files of the source folder.")))
        }
    }

    /** The digests of the image as the container has them: each one is stored backwards. */
    private class StoredDigests(private val digests: DigestList) : RandomSource {
        override val size get() = digests.count.toLong() * Sha3.SIZE

        override fun read(position: Long, buffer: ByteArray, offset: Int, count: Int): Int {
            if (position >= size) return -1
            val wanted = minOf(count.toLong(), size - position).toInt()
            val digest = ByteArray(Sha3.SIZE)
            var done = 0
            while (done < wanted) {
                digests.copyTo(((position + done) / Sha3.SIZE).toInt(), digest, 0)
                val inside = ((position + done) % Sha3.SIZE).toInt()
                val part = minOf(Sha3.SIZE - inside, wanted - done)
                for (i in 0 until part) buffer[offset + done + i] = digest[Sha3.SIZE - 1 - inside - i]
                done += part
            }
            return wanted
        }
    }

    private companion object {
        /** The tables and the check at the end need very little time. */
        const val PART_OF_CONTENT = 0.98

        // A pixel of a picture needs as much time as so many bytes of the files.
        const val PACKED_BYTES_PER_PIXEL = 30
        const val STORED_BYTES_PER_PIXEL = 400
    }
}
