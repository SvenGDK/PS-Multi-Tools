package com.psmultitools.core.packages

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.formats.FileKind
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.toHex
import com.psmultitools.core.text.t

/**
 * What a list of packages and an installer on the console need to know about a package of PS4 or PS5.
 * @property console The console that the package is made for. A PS5 also installs packages of the PS4.
 * @property title Title of the game, else its ID, else the file name.
 * @property version For example "01.05", "" when unknown.
 * @property contentTypeName The name that the installation services use for the content: GD, AC, AL, DP or "".
 * @property packageSize Size that the header states. In a package for debug mode the installation data behind it is not included.
 * @property fileSize Size of the file, or of all parts together.
 * @property digest The 32 bytes at 0xFE0 of a PS4 package as hex text, "" for the PS5.
 * @property icon The icon as PNG, or null.
 * @property hasOnlyDetails True for a PS5 file without the app itself, for example the last part of a split package. A console cannot install it.
 */
class PackageSummary private constructor(
    val console: ConsoleId,
    val title: String,
    val titleId: String,
    val contentId: String,
    val kind: PackageKind,
    val version: String,
    val contentTypeName: String,
    val packageSize: Long,
    val fileSize: Long,
    val digest: String,
    val icon: ByteArray?,
    val hasOnlyDetails: Boolean,
) {
    /** False when the end of the file is missing. */
    val isComplete: Boolean get() = fileSize >= packageSize

    companion object {
        /** The installers on the consoles need no larger one. */
        private const val LARGEST_ICON = 4 shl 20

        fun read(file: StorageFile): PackageSummary = file.open().use { read(it, file.name) }

        /**
         * Reads the headers, the parameters and the icon, a few small pieces of the package. The source stays open.
         * Fails with a clear message when it is no package of PS4 or PS5.
         * @param source The package, or all parts of a split one, see [PackageSet.open].
         */
        fun read(source: RandomSource, name: String): PackageSummary {
            val kept = ReadAheadSource.of(
                object : RandomSource by source {
                    override fun close() {}
                },
            )
            return when (PackageInfo.kindOf(kept)) {
                FileKind.Ps4Package -> Ps4Package.open(kept, name).use { of(it) }
                FileKind.Ps5Package -> Ps5Package.open(kept, name).use { of(it) }
                else -> throw UserException(Ps5Package.middlePartProblem(name) ?: t("{0} is not a package of the PS4 or PS5.", name))
            }
        }

        private fun of(pack: Ps4Package): PackageSummary {
            val sfo = pack.readSfo()
            return PackageSummary(
                ConsoleId.PS4, titleOf(sfo?.text("TITLE").orEmpty(), pack.titleId, pack.name), pack.titleId, pack.contentId, pack.kind,
                sfo?.run { text("APP_VER").ifEmpty { text("VERSION") } }.orEmpty(), pack.contentTypeName, pack.expectedSize, pack.size, pack.headerDigest.toHex(),
                pack.readFile("icon0.png", LARGEST_ICON)?.takeIf { it.isNotEmpty() }, hasOnlyDetails = false,
            )
        }

        private fun of(pack: Ps5Package): PackageSummary = PackageSummary(
            ConsoleId.PS5, titleOf(pack.title, pack.titleId, pack.name), pack.titleId, pack.contentId, if (pack.isAddOn) PackageKind.AddOn else if (pack.isUpdate) PackageKind.Update else PackageKind.Game,
            pack.version, pack.contentTypeName, pack.packageSize, pack.size, "", pack.readIcon()?.takeIf { it.size <= LARGEST_ICON }, hasOnlyDetails = !pack.isImage,
        )

        private fun titleOf(title: String, titleId: String, name: String): String = oneLine(title).ifEmpty { titleId.ifEmpty { FileNames.stem(name) } }
    }
}
