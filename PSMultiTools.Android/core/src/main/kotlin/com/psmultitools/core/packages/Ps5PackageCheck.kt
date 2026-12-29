package com.psmultitools.core.packages

import com.psmultitools.core.io.ByteSize
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.UserException
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t
import java.io.Closeable

/** The files in the image of a package, given by a class that can open images. */
interface Ps5ImageContent : Closeable {
    /** Paths with "/" from the root of the app, for example "sce_module/libc.prx". */
    val paths: List<String>

    /** The first bytes of a file, less when the file is smaller. */
    fun readStart(path: String, count: Int): ByteArray
}

/** Checks a PS5 package before it goes to a console. It knows the rules of kstuff. */
object Ps5PackageCheck {
    /**
     * @param contentId The content ID that the package has to have, or "".
     * @param withContent Reads the complete package and compares it with its checksums.
     * @param openImage Opens the image of a fake-signed package, so its programs can be checked, too. Null leaves this check out.
     */
    fun run(pack: Ps5Package, contentId: String, withContent: Boolean, operation: Operation, openImage: (() -> Ps5ImageContent)? = null): CheckReport {
        operation.begin(t("Reading the package"))
        operation.log(Texts.listOf(listOf(pack.title, pack.contentId)))
        val lines = mutableListOf<CheckLine>()

        // The log has everything, the page only what is of interest.
        fun add(report: List<CheckLine>, withPassed: Boolean): Boolean {
            for (line in report) {
                operation.log(Texts.titled(line.name, line.text))
                if (withPassed || line.state != CheckState.Right) lines += line
            }
            return report.none { it.state == CheckState.Wrong }
        }

        val isAccepted = add(Ps5PackageValidator.validate(pack.source, pack.opened, contentId), withPassed = false)
        if (isAccepted) lines.add(0, CheckLine(CheckState.Right, t("Structure"), t("The package is complete ({0}).", ByteSize.format(pack.size))))
        if (pack.isFakeSigned) lines += CheckLine(CheckState.Right, t("Image"), t("It is fake-signed, so kstuff can read it."))

        val programs = if (openImage != null && pack.isFakeSigned && pack.isComplete) checkPrograms(pack, openImage, operation) else emptyList()
        lines += programs
        val canStart = programs.none { it.state == CheckState.Wrong }

        var isUndamaged = true
        if (withContent && pack.isComplete) {
            operation.report(0, pack.size, t("Comparing the checksums"))
            isUndamaged = add(Ps5PackageChecksums(pack.source, pack.container).check(operation), withPassed = true)
        }
        val (state, summary) = judge(pack, isAccepted, canStart, isUndamaged, withContent)
        return CheckReport(state, summary, lines)
    }

    private fun judge(pack: Ps5Package, isAccepted: Boolean, canStart: Boolean, isUndamaged: Boolean, withContent: Boolean): Pair<CheckState, String> = when {
        !isUndamaged -> CheckState.Wrong to t("The package is damaged. Download or copy it again.")
        pack.metadataName != pack.name || (!pack.isImage && pack.name.endsWith("_sc.pkg", ignoreCase = true)) ->
            CheckState.Wrong to t("This is a part of a split package. Merge all parts and check the result.")
        !pack.isImage -> CheckState.Wrong to t("This file only has the details of a package. A console cannot install it.")
        !isAccepted -> CheckState.Wrong to t("A console cannot install this package.")
        pack.type == Ps5PackageType.Retail -> CheckState.Warning to t("The package comes from the store. Only a console with a license for it can use it.")
        !pack.isFakeSigned -> CheckState.Warning to t("kstuff refuses this package. Only consoles for developers can install it.")
        !canStart -> CheckState.Warning to t("kstuff accepts this package, but the app in it cannot start.")
        withContent -> CheckState.Right to t("kstuff accepts this package, and the file is undamaged.")
        else -> CheckState.Right to t("kstuff accepts this package.")
    }

    private fun checkPrograms(pack: Ps5Package, openImage: () -> Ps5ImageContent, operation: Operation): List<CheckLine> {
        operation.begin(t("Reading the programs"))
        return try {
            openImage().use { image ->
                val paths = image.paths.filter { Ps5Programs.hasModuleName(it) }
                val programs = paths.map {
                    operation.throwIfCancelled()
                    Ps5Programs.inspectPacked(it, image.readStart(it, Ps5Programs.HEADER_WINDOW))
                }.filter { it.kind != Ps5ProgramKind.NotExecutable }.sortedWith(Ps5Programs.order)
                val hasMain = paths.any { it.equals(Ps5Programs.MAIN_PROGRAM, ignoreCase = true) }
                Ps5LaunchCheck.describeStart(programs, hasMain, pack.param, pack.isAddOn) + Ps5LaunchCheck.describePrograms(programs, operation)
            }
        } catch (error: UserException) {
            listOf(CheckLine(CheckState.Wrong, t("Programs"), error.message.orEmpty()))
        }
    }
}
