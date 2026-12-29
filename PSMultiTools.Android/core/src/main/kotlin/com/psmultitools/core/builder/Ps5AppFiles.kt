package com.psmultitools.core.builder

import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.fileAt
import com.psmultitools.core.io.readAll
import com.psmultitools.core.io.walk
import com.psmultitools.core.packages.Ps5Executables
import com.psmultitools.core.packages.Ps5ParamInfo
import com.psmultitools.core.packages.Ps5ProgramKind
import com.psmultitools.core.packages.Ps5Programs
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t

/**
 * The files for a package. The build only reads them.
 * @property replacedPrograms Encrypted programs of a dump, as paths in the package. Their readable copies take their place.
 */
class Ps5AppFiles internal constructor(internal val tree: SourceTree, val replacedPrograms: List<String> = emptyList()) {
    /** Number of files. */
    val count: Int get() = tree.files.size

    /** Size of all files. */
    val size: Long get() = tree.files.sumOf { it.size }

    /** The values of param.json. */
    fun readParam(): Ps5ParamInfo {
        val file = tree.find(PARAM) ?: throw UserException(t("The project has no {0}. Every package needs one.", PARAM))
        return Ps5ParamInfo.parse(String(file.open().use { it.readAll(MOST_JSON) }, Charsets.UTF_8))
    }

    /** The programs that cannot start from the package, as a text for the user. Null when all of them can. */
    fun findProblem(operation: Operation): String? {
        val wrong = tree.files.filter { Ps5Programs.hasModuleName(it.path) }
            .map {
                operation.throwIfCancelled()
                Ps5Programs.inspect(it.path, it.readStart(Ps5Programs.HEADER_WINDOW))
            }
            .filter { !it.canStart && it.kind != Ps5ProgramKind.NotExecutable }.sortedWith(Ps5Programs.order)
        if (wrong.isEmpty()) return null
        if (wrong.size == 1) return Texts.titled(wrong[0].path, wrong[0].note)
        val names = Texts.firstOf(wrong.map { it.path }, 5)
        return Texts.sentences(t(wrong.size, "{0} cannot start.", "{0} cannot start.", names), t("Such programs are usually still encrypted."))
    }

    companion object {
        internal const val PARAM = "sce_sys/param.json"
        private const val MOST_JSON = 4 shl 20
        private const val KEYSTONE = "keystone"

        // Extracted packages have two folders that do not belong to the app: tables for the installer and entries that only a console can read.
        private const val INSTALLATION_FOLDER = "sce_suppl"
        private const val ENCRYPTED_FOLDER = "encrypted"

        /** Dumps have readable copies of their programs in this folder. */
        private const val COPIES_FOLDER = "decrypted"

        /** Copies of files that other tools have changed, and projects. */
        private val backupEndings = listOf(".esbak", ".psbak", ".prx.bak", ".sprx.bak", ".elf.bak", ".self.bak", ".gp5")

        /** Files that every package gets new, or that a console writes next to an installed app. */
        private val generatedFiles = setOf(
            KEYSTONE, "license.dat", "license.info", "param.sfo", "disc_info.dat", "pfs-version.dat", "ext_info.dat", "playgo-chunk.dat", "playgo-ficm.dat",
            "playgo-hash-table.dat", "imagedigs.dat",
        )

        /**
         * Everything from the folder of an app or game except files that every package gets new and backups. The readable copies of a dump only take the
         * place of encrypted programs.
         */
        fun of(folder: StorageFolder, operation: Operation): Ps5AppFiles {
            if (folder.fileAt(PARAM) == null) throw UserException(t("There is no sce_sys/param.json in {0}. Choose the folder of an app or game.", folder.location))
            val folders = ArrayList<String>()
            val files = ArrayList<SourceFile>()
            val originals = HashMap<String, StorageFile>()
            val systemFiles = ArrayList<StorageFile>()
            var copies = emptyList<Pair<String, StorageFile>>()
            fun add(path: String, file: StorageFile) {
                files += SourceFile(path, file)
                originals[path.lowercase()] = file
            }

            for (entry in folder.list().sortedBy { it.name }) {
                val name = entry.name
                if (entry is StorageFile) {
                    if (!isBackup(name)) add(checkName(name), entry)
                    continue
                }
                if (name.equals(INSTALLATION_FOLDER, ignoreCase = true)) continue
                val content = (entry as StorageFolder).walk(operation).toList()
                val inside = content.mapNotNull { (path, item) -> (item as? StorageFile)?.let { path to it } }
                if (name.equals(ENCRYPTED_FOLDER, ignoreCase = true) && inside.all { it.first.contains(".pkg_", ignoreCase = true) }) continue
                if (name.equals(COPIES_FOLDER, ignoreCase = true) && inside.all { Ps5Executables.canStart(it.second) }) {
                    copies = inside
                    continue
                }
                val isSystem = name.equals(SourceTree.SYSTEM_FOLDER, ignoreCase = true)
                val top = if (isSystem) SourceTree.SYSTEM_FOLDER else checkName(name)
                val used = if (isSystem) content.filterNot { (path, item) -> isInAbout(path, item) } else content
                folders += top
                for ((path, item) in used) {
                    if (item is StorageFolder) folders += "$top/$path"
                    else if (item is StorageFile && !isBackup(item.name) && !(isSystem && isGenerated(item.name))) add("$top/$path", item)
                }
                if (isSystem) systemFiles += inside.filter { '/' !in it.first }.map { it.second }
            }

            val replaced = ArrayList<String>()
            for ((path, copy) in copies.sortedBy { it.first }) {
                operation.throwIfCancelled()
                val original = originals[path.lowercase()] ?: continue
                if (path.startsWith(SourceTree.SYSTEM_FOLDER, ignoreCase = true) || Ps5Executables.canStart(original)) continue
                val index = files.indexOfFirst { it.path.equals(path, ignoreCase = true) }
                files[index] = SourceFile(files[index].path, copy)
                replaced += files[index].path
            }
            // Folders and files in the order of their names, as in every package.
            val tree = SourceTree(folders.sorted(), files.sortedBy { it.path })
            return Ps5AppFiles(addSystemFiles(tree, systemFiles), replaced)
        }

        /**
         * Games from a console have some pictures only as DDS, and a keystone that their saved games belong to. The package takes these files. The builder makes all
         * others of their kind.
         */
        private fun addSystemFiles(tree: SourceTree, systemFiles: List<StorageFile>): SourceTree {
            var result = tree
            for (file in systemFiles) {
                val name = "${SourceTree.SYSTEM_FOLDER}/${file.name.lowercase()}"
                val isMissing = if (name.endsWith(".dds")) tree.find(name.removeSuffix(".dds") + ".png") == null else name.endsWith("/$KEYSTONE")
                if (isMissing && result.find(name) == null) result = result.with(SourceFile(name, file))
            }
            return result
        }

        private fun isBackup(name: String) = name.equals("eboot.bin.bak", ignoreCase = true) || backupEndings.any { name.endsWith(it, ignoreCase = true) }

        private fun isGenerated(name: String) = name.lowercase() in generatedFiles || name.endsWith(".dds", ignoreCase = true)

        /** True for a folder with the name "about" and everything in it. Every package gets the library in it new. */
        private fun isInAbout(path: String, entry: Any): Boolean {
            val parts = path.split('/')
            return (if (entry is StorageFolder) parts else parts.dropLast(1)).any { it.equals("about", ignoreCase = true) }
        }

        /** Windows and the drives of consoles do not know names with these characters. */
        private fun checkName(name: String): String {
            if (name.any { it in ":*?\"<>|\\" || it.isISOControl() }) throw UserException(t("\"{0}\" cannot be used as a name in a package.", name))
            return name
        }
    }
}
