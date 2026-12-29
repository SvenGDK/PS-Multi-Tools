package com.psmultitools.core.files

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.formats.FileKind
import com.psmultitools.core.formats.SfoFile
import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.readAll
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t

/** An extracted game: a folder with the parameters that its console reads. */
internal class GameFolder private constructor(
    val kind: FileKind,
    private val parameters: StorageFile,
    /** The folder with the parameters and pictures. */
    private val system: List<StorageEntry>,
    private val content: List<StorageEntry>,
    /** True for a PS3 game from the folder "game" of the hard disk. The PS3 finds it by the name of its folder. */
    val isInstalled: Boolean = false,
    private val isScript: Boolean = false,
) {
    /** True when the file is there that starts a game of PS4 or PS5. */
    val hasProgram: Boolean get() = content.file("eboot.bin") != null

    /** True when the files of a PS Vita game are still encrypted by its file system. */
    val isProtected: Boolean by lazy { kind == FileKind.VitaFolder && content.folder("sce_pfs")?.list()?.file("files.db") != null }

    /** Reads the parameters. */
    fun read(): BackupInfo = when {
        isScript -> BackupInfo(ConsoleId.PS5, titleOfScript(String(bytesOf(parameters), Charsets.UTF_8)), type = mark("Homebrew"), group = BackupGroups.HOMEBREW)
        kind == FileKind.Ps5Folder -> BackupInfo.ofPs5(bytesOf(parameters))
        kind == FileKind.Ps4Folder -> BackupInfo.ofPs4(SfoFile.load(parameters))
        kind == FileKind.VitaFolder -> BackupInfo.ofVita(SfoFile.load(parameters))
        kind == FileKind.PspFolder -> BackupInfo.ofPsp(SfoFile.load(parameters))
        else -> BackupInfo.ofPs3(SfoFile.load(parameters), packages().file("PARAM.SFO")?.let { SfoFile.tryParse(bytesOf(it)) })
    }

    /** Files that every complete backup of a PS5 game has and this one does not have. */
    fun missingFiles(): List<String> {
        val places = mapOf("" to content, "sce_module" to content.folder("sce_module")?.list().orEmpty(), "sce_sys" to system, "sce_sys/about" to system.folder("about")?.list().orEmpty())
        return ps5Files.filter { path -> places.getValue(path.substringBeforeLast('/', "")).file(path.substringAfterLast('/')) == null }
    }

    /** The icon of the game, null when it has none. A PS5 game can have it as DDS texture only. */
    fun readIcon(): ByteArray? {
        val picture = if (kind == FileKind.Ps3Folder || kind == FileKind.PspFolder) picture(system, "ICON0.PNG") ?: picture(packages(), "ICON0.PNG") else picture(system, "icon0.png") ?: picture(system, "icon0.dds")
        return picture?.open()?.use { it.readAll() }
    }

    /** Files of discs that install packages. */
    private fun packages(): List<StorageEntry> = if (kind == FileKind.Ps3Folder) system.folder("PKGDIR")?.list().orEmpty() else emptyList()

    private fun picture(folder: List<StorageEntry>, name: String): StorageFile? = folder.file(name)?.takeIf { it.size in 1..MAX_PICTURE }

    companion object {
        const val MAX_PICTURE = 16L shl 20
        private const val MAX_PARAMETERS = 8L shl 20
        private val ps5Files = listOf("eboot.bin", "sce_module/libc.prx", "sce_sys/icon0.png", "sce_sys/keystone", "sce_sys/nptitle.dat", "sce_sys/about/right.sprx")

        /** The title in the script of homebrew. It is missing when the script calculates it. */
        private val scriptTitle = Regex("mainText[$BLANKS]*:[$BLANKS]*([\"'`])(.*?)\\1")

        /** Recognizes the folder of a game by its content, null for all other folders. */
        fun of(content: List<StorageEntry>): GameFolder? {
            content.folder("sce_sys")?.list()?.let { system ->
                system.file("param.json")?.let { return GameFolder(FileKind.Ps5Folder, it, system, content) }
                system.file("param.sfo")?.let { return GameFolder(if (isVita(it)) FileKind.VitaFolder else FileKind.Ps4Folder, it, system, content) }
            }
            content.folder("PS3_GAME")?.list()?.let { game -> game.file("PARAM.SFO")?.let { return GameFolder(FileKind.Ps3Folder, it, game, content) } }
            content.file("PARAM.SFO")?.let { if (content.folder("USRDIR") != null) return GameFolder(FileKind.Ps3Folder, it, content, content, isInstalled = true) }
            content.folder("PSP_GAME")?.list()?.let { game -> game.file("PARAM.SFO")?.let { return GameFolder(FileKind.PspFolder, it, game, content) } }
            return null
        }

        /** Homebrew of the PS5 that consists of a script, null for all other folders. */
        fun ofScript(content: List<StorageEntry>): GameFolder? = content.file("homebrew.js")?.let { GameFolder(FileKind.Ps5Folder, it, content.folder("sce_sys")?.list().orEmpty(), content, isScript = true) }

        /** True for the folder of an application whose parameters are missing. */
        fun isIncomplete(content: List<StorageEntry>): Boolean = content.folder("sce_sys") != null

        /** True when a folder may be the copy of a PS5 disc. Its list app.json names the parts of the package. */
        fun mayBeDiscCopy(content: List<StorageEntry>): Boolean = content.file("app.json") != null || (content.folder("app") != null && content.folder("bd") != null)

        internal fun titleOfScript(script: String): String = scriptTitle.find(script)?.groupValues?.get(2)?.trim().orEmpty()

        /** Applications of PS4 and PS Vita have the same structure. The IDs in the parameters tell them apart. */
        private fun isVita(parameters: StorageFile): Boolean {
            val text = String(bytesOf(parameters), Charsets.ISO_8859_1)
            return "PCS" in text && "CUSA" !in text
        }

        private fun bytesOf(file: StorageFile): ByteArray {
            if (file.size > MAX_PARAMETERS) throw FormatException(t("{0} is too large for this file type.", file.name))
            return file.open().use { it.readAll() }
        }

        /** The console tells upper and lower case apart, its drives do not. The exact name counts first. */
        fun List<StorageEntry>.file(name: String): StorageFile? = named(name).firstNotNullOfOrNull { it as? StorageFile }

        fun List<StorageEntry>.folder(name: String): StorageFolder? = named(name).firstNotNullOfOrNull { it as? StorageFolder }

        private fun List<StorageEntry>.named(name: String): List<StorageEntry> = filter { it.name.equals(name, ignoreCase = true) }.sortedByDescending { it.name == name }
    }
}
