package com.psmultitools.core.packages

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.fileAt
import com.psmultitools.core.io.readAll
import com.psmultitools.core.io.walk
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t

/**
 * What the check of an app folder has found.
 * @property canBePacked The app starts from a package that is built from this folder.
 * @property hasUnsigned There are programs without a signature.
 */
class Ps5LaunchReport internal constructor(val report: CheckReport, val canBePacked: Boolean, val hasUnsigned: Boolean)

/** Tells whether the app in a folder can start, from a package and from the folder itself. */
object Ps5LaunchCheck {
    private const val COPIES_FOLDER = "decrypted"
    private const val MOST_LINES = 10

    fun run(folder: StorageFolder, operation: Operation): Ps5LaunchReport {
        operation.begin(t("Reading the programs"))
        val lines = mutableListOf<CheckLine>()
        val param = readParam(folder, lines)
        val files = findPrograms(folder, operation)
        val hasMain = files.keys.any { it.equals(Ps5Programs.MAIN_PROGRAM, ignoreCase = true) }
        val hasSfo = files.keys.any { it.equals("sce_sys/param.sfo", ignoreCase = true) }
        val programs = files.filterKeys { Ps5Programs.hasModuleName(it) }
            .map { (path, file) ->
                operation.throwIfCancelled()
                file.open().use { Ps5Programs.inspect(path, it) }
            }
            .filter { it.kind != Ps5ProgramKind.NotExecutable }.sortedWith(Ps5Programs.order)
        val replaced = if (param == null) emptySet() else findReplaced(folder, operation)

        // The package builder signs plain programs. A console does not do that for a folder.
        val unsigned = programs.filter { it.kind == Ps5ProgramKind.PlainElf }
        val copied = programs.filter { !it.canStart && it.path.lowercase() in replaced }
        val others = programs - unsigned.toSet() - copied.toSet()

        lines += describeStart(programs, hasMain, param, isAddOn = param != null && param.category == null)
        lines += describePrograms(others, operation)
        if (unsigned.isNotEmpty()) {
            lines += CheckLine(CheckState.Warning, t("Not signed"), Texts.sentences(sentence(names(unsigned)), t("Building a package signs them. For a folder, use \"Fake sign programs\".")))
        }
        if (copied.isNotEmpty()) {
            lines += CheckLine(CheckState.Warning, t("Encrypted"), Texts.sentences(sentence(names(copied)), t("A package uses their readable copies from the folder \"decrypted\".")))
        }
        if (hasSfo) lines += CheckLine(CheckState.Warning, "param.sfo", t("The PS5 does not start apps that contain this file. A package leaves it out."))
        for (program in unsigned + copied) operation.log(Texts.titled(program.path, program.note))

        val canBePacked = lines.none { it.state == CheckState.Wrong }
        val canStart = canBePacked && unsigned.isEmpty() && copied.isEmpty() && !hasSfo
        val report = when {
            // Add-ons and links have nothing that could start.
            canStart && !hasMain -> CheckReport(CheckState.Right, t("Everything is ready for a package."), lines)
            canStart -> CheckReport(CheckState.Right, t("All programs can start from a package and from the folder."), lines)
            canBePacked -> CheckReport(CheckState.Warning, t("All programs can start from a package, but not from the folder."), lines)
            else -> CheckReport(CheckState.Wrong, t("The app cannot start."), lines)
        }
        return Ps5LaunchReport(report, canBePacked, unsigned.isNotEmpty())
    }

    /** Tells whether the app has a program to start. */
    internal fun describeStart(programs: List<Ps5Program>, hasMain: Boolean, param: Ps5ParamInfo?, isAddOn: Boolean): List<CheckLine> = when {
        hasMain && programs.none { it.path.equals(Ps5Programs.MAIN_PROGRAM, ignoreCase = true) } ->
            listOf(CheckLine(CheckState.Wrong, Ps5Programs.MAIN_PROGRAM, t("This is not a program.")))
        hasMain -> emptyList()
        param != null && param.deeplinkUri.isNotEmpty() -> listOf(CheckLine(CheckState.Right, t("Address"), t("The app opens {0} and needs no program.", param.deeplinkUri)))
        isAddOn -> listOf(CheckLine(CheckState.Right, t("Add-on"), t("It belongs to a game and needs no program.")))
        else -> listOf(CheckLine(CheckState.Wrong, Ps5Programs.MAIN_PROGRAM, t("The file is missing. It is the program of the app.")))
    }

    /** One line for all programs that are right, one for all that are encrypted, and one for each of the others. */
    internal fun describePrograms(programs: List<Ps5Program>, operation: Operation): List<CheckLine> {
        val lines = mutableListOf<CheckLine>()
        for (program in programs) operation.log(Texts.titled(program.path, program.note))
        val right = programs.count { it.canStart }
        if (right > 0) lines += CheckLine(CheckState.Right, t("Programs"), t(right, "{0} program is fake-signed.", "{0} programs are fake-signed.", right))
        // Games from a disc or from the store have all of their programs encrypted.
        val (encrypted, wrong) = programs.filter { !it.canStart }.partition { it.kind == Ps5ProgramKind.Encrypted }
        if (encrypted.isNotEmpty()) lines += CheckLine(CheckState.Wrong, t("Encrypted"), t(encrypted.size, "{0} cannot start.", "{0} cannot start.", names(encrypted)))
        for (program in wrong.take(MOST_LINES)) lines += CheckLine(CheckState.Wrong, program.path, program.note)
        val more = wrong.size - MOST_LINES
        if (more > 0) lines += CheckLine(CheckState.Wrong, t("More programs"), t(more, "{0} more cannot start. The log names it.", "{0} more cannot start. The log names them.", more))
        return lines
    }

    private fun readParam(folder: StorageFolder, lines: MutableList<CheckLine>): Ps5ParamInfo? = try {
        val file = folder.fileAt("sce_sys/param.json") ?: throw UserException(t("The file is missing from the folder sce_sys. The console needs it."))
        val param = Ps5ParamInfo.parse(String(file.open().use { it.readAll(4 shl 20) }, Charsets.UTF_8))
        lines += CheckLine(CheckState.Right, "param.json", "${param.title.ifEmpty { t("No title") }}, ${param.titleId}")
        param
    } catch (error: UserException) {
        lines += CheckLine(CheckState.Wrong, "param.json", error.message.orEmpty())
        null
    }

    /** All programs and libraries that the console would load, and the file that keeps an app from starting. */
    private fun findPrograms(folder: StorageFolder, operation: Operation): Map<String, StorageFile> {
        val files = LinkedHashMap<String, StorageFile>()
        for ((path, entry) in folder.walk(operation)) {
            if (entry !is StorageFile || path.startsWith("$COPIES_FOLDER/", ignoreCase = true)) continue
            if (Ps5Programs.hasModuleName(path) || path.equals("sce_sys/param.sfo", ignoreCase = true)) files[path] = entry
        }
        return files
    }

    /** The programs that a package takes from the folder "decrypted", in lower case. Readable copies only take the place of programs that cannot start. */
    private fun findReplaced(folder: StorageFolder, operation: Operation): Set<String> {
        val copies = (folder.find(COPIES_FOLDER) as? StorageFolder)?.walk(operation)?.filter { it.second is StorageFile }?.toList() ?: return emptySet()
        if (!copies.all { (_, file) -> Ps5Executables.canStart(file as StorageFile) }) return emptySet()
        return copies.map { it.first }
            .filter { path -> !path.startsWith("sce_sys", ignoreCase = true) && folder.fileAt(path)?.let { !Ps5Executables.canStart(it) } == true }
            .mapTo(HashSet()) { it.lowercase() }
    }

    private fun names(programs: List<Ps5Program>): String = Texts.firstOf(programs.map { it.path }, 5)

    /** Words with the sign for the end of a sentence. */
    private fun sentence(words: String): String = words + if (Texts.current.code in setOf("ja", "zh-Hans", "zh-Hant")) "。" else "."
}
