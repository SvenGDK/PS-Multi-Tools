package com.psmultitools.core.ps5

import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.net.ConsoleFtp
import com.psmultitools.core.net.FtpEntry
import com.psmultitools.core.net.RemotePath
import com.psmultitools.core.text.t

/** A homebrew folder that websrv shows in its menu. */
data class HomebrewItem(val path: String, val hasScript: Boolean) {
    val folderName: String get() = RemotePath.nameOf(path)

    val scriptPath: String get() = "$path/${Homebrew.SCRIPT_NAME}"

    val iconPath: String get() = "$path/sce_sys/icon0.png"
}

/** Homebrew for the payload websrv: folders with a homebrew.js or an eboot.elf in "homebrew" on the internal drive, USB and M.2 drives. */
object Homebrew {
    const val SCRIPT_NAME = "homebrew.js"
    const val PROGRAM_NAME = "eboot.elf"
    const val MAIN_FOLDER = "/data/homebrew"
    private val pictureExtensions = listOf(".jpg", ".jpeg", ".png")
    private val drive = Regex("(usb|ext)[0-9]")

    /** All installed homebrew, the internal drive first. */
    fun list(ftp: ConsoleFtp, operation: Operation): List<HomebrewItem> {
        val roots = ArrayList<String>()
        if (ftp.exists(MAIN_FOLDER, operation)) roots += MAIN_FOLDER
        if (ftp.exists("/mnt", operation)) {
            ftp.list("/mnt", operation).filter { it.isFolder && drive.matches(it.name) }.map { "${it.path}/homebrew" }.filterTo(roots) { ftp.exists(it, operation) }
        }
        return roots.flatMap { ftp.list(it, operation) }.filter { it.isFolder }.mapNotNull { folder ->
            val names = ftp.list(folder.path, operation).mapTo(HashSet()) { it.name }
            if (SCRIPT_NAME in names || PROGRAM_NAME in names) HomebrewItem(folder.path, SCRIPT_NAME in names) else null
        }
    }

    /** Checks a folder of this device before it is copied to the console. Returns an error text or null. */
    fun checkFolder(folder: StorageFolder): String? =
        if (hasFile(folder, SCRIPT_NAME) || hasFile(folder, PROGRAM_NAME)) null
        else t("{0} is not homebrew for websrv: it has no {1} and no {2}.", folder.name, SCRIPT_NAME, PROGRAM_NAME)

    /** Copies a homebrew folder to the console. Files that exist already are replaced, other files stay. */
    fun install(ftp: ConsoleFtp, folder: StorageFolder, operation: Operation): HomebrewItem {
        checkFolder(folder)?.let { throw UserException(it) }
        val target = RemotePath.combine(MAIN_FOLDER, folder.name)
        ftp.uploadFolder(folder, target, operation)
        return HomebrewItem(target, hasFile(folder, SCRIPT_NAME))
    }

    /** Folder of the ROM or media files: the value of the script below the folder of the homebrew, which can stand in front of the value in the script, too. */
    fun contentFolder(item: HomebrewItem, value: String): String = RemotePath.combine(item.path, value.removePrefix("\${window.workingDir}"))

    /** All files of a content folder with its subfolders. Pictures that belong to a ROM can be left out. */
    fun listContent(ftp: ConsoleFtp, folder: String, withoutPictures: Boolean, operation: Operation): List<FtpEntry> {
        if (!ftp.exists(folder, operation)) return emptyList()
        return ftp.listTree(folder, operation).filter { !it.isFolder && !(withoutPictures && isPicture(it.name)) }.sortedWith(compareBy(String.CASE_INSENSITIVE_ORDER) { it.path })
    }

    fun isPicture(name: String): Boolean = FileNames.extension(name) in pictureExtensions

    /** The picture of a ROM has the same name with another extension. */
    fun picturePath(rom: String, extension: String): String = RemotePath.combine(RemotePath.folderOf(rom), FileNames.stem(RemotePath.nameOf(rom)) + extension)

    /** The picture of a ROM, or null when there is none. */
    fun readPicture(ftp: ConsoleFtp, rom: String, extension: String, operation: Operation): ByteArray? =
        ftp.read(picturePath(rom, extension), operation) ?: ftp.read(picturePath(rom, if (extension == ".png") ".jpg" else ".png"), operation)

    /** Deletes a ROM and its pictures. */
    fun deleteRom(ftp: ConsoleFtp, rom: String, operation: Operation) {
        ftp.deleteFile(rom, operation)
        pictureExtensions.map { picturePath(rom, it) }.filter { ftp.exists(it, operation) }.forEach { ftp.deleteFile(it, operation) }
    }

    private fun hasFile(folder: StorageFolder, name: String): Boolean = folder.find(name) is StorageFile
}
