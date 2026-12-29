package com.psmultitools.app.tools.packages

import androidx.compose.runtime.Composable
import com.psmultitools.app.jobs.ToolResult
import com.psmultitools.app.tools.ToolInfo
import com.psmultitools.core.formats.SfoKeys
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.packages.NpPackage
import com.psmultitools.core.packages.NpPlatform
import com.psmultitools.core.text.t

/** Extracts packages of PS3 and PSP. */
internal class Ps3PackageTool(info: ToolInfo) : ExtractorTool(info) {
    override val label: String
        @Composable get() = t("Package")

    override val help: String
        @Composable get() = ""

    override fun read(chosen: ChosenPackage): PackageCard = openPackage(chosen.file).use { pack ->
        val firmware = pack.readSfo()?.let(SfoKeys::firmware).orEmpty()
        cardOf(chosen, more = listOf(if (firmware.isEmpty()) "" else t("needs firmware {0}", firmware)))
    }

    override fun list(chosen: ChosenPackage, operation: Operation): List<ListedFile> = openPackage(chosen.file).use { pack ->
        pack.filesProblem?.let { throw UserException(it) }
        pack.entries.filter { !it.isFolder }.map { ListedFile(it.name, it.size, isEncrypted = false) }
    }

    override fun extract(chosen: ChosenPackage, paths: Set<String>?, operation: Operation, target: () -> StorageFolder): ToolResult = openPackage(chosen.file).use { pack ->
        pack.filesProblem?.let { throw UserException(it) }
        val folder = target()
        pack.extract(folder, operation, if (paths == null) null else ({ it.name in paths }))
        val count = paths?.size ?: pack.entries.count { !it.isFolder }
        ToolResult(t(count, "{0} file was extracted.", "{0} files were extracted.", count), files = listOf(folder))
    }

    private fun openPackage(file: StorageFile): NpPackage {
        val pack = NpPackage.open(file)
        if (pack.platform != NpPlatform.Vita) return pack
        pack.close()
        throw UserException(t("This package is for the PS Vita. Use the tool \"PS Vita package extractor\"."))
    }
}
