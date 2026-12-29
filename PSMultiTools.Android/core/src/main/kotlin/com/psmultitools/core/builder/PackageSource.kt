// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
package com.psmultitools.core.builder

import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.MemorySource
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.packages.EntryNames
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t

/**
 * Decides where each file of a package belongs:
 *
 *     container   param.json, pictures, sounds, trophies (trophy2), activities (uds), network files and all others in sce_sys that have an entry number, and a
 *                 new license
 *     image       everything else. Applications also have a keystone, which is made when the folder has none, and the library about/right.sprx of the
 *                 publishing tools
 *     not used    licenses of the store, which only work on one console; files that describe the image of one certain package (imagedigs.dat, the PlayGo files and
 *                 the folder sce_suppl of extracted packages); files that a console writes next to an installed application (pfs-version.dat and others);
 *                 projects and copies of programs
 *
 * @property containerFiles All files for the container except the ones that describe the image.
 * @property folders All folders, also the empty ones.
 */
internal class PackageSource private constructor(val containerFiles: List<ContainerFile>, val imageFiles: List<SourceFile>, val folders: List<String>, val pictures: DdsPictures) {
    /** Sorts the files. */
    private class Reader(private val param: PackageParam, private val warnings: MutableList<String>, private val operation: Operation) {
        val containerFiles = LinkedHashMap<Int, ContainerFile>()
        val imageFiles = ArrayList<SourceFile>()
        val pictures = DdsPictures(operation)

        fun add(file: SourceFile) {
            val name = systemNameOf(file.path)
            val id = numbers[name]
            if (id == null) {
                imageFiles += if (file.path.equals(KEYSTONE, ignoreCase = true)) SourceFile(KEYSTONE, file.size, file.isModule, file.open) else file
                return
            }
            SystemFiles.problemOf(name, file)?.let { throw FormatException(t(mark("LibProsperoPkg", "sce_sys/{0}: {1}"), name, it)) }
            val content = when {
                id == ContainerFile.PARAM_JSON -> SourceFile(file.path, param.data)
                name.endsWith(".ucp") -> SystemFiles.repairArchive(file, operation)
                else -> file
            }
            if (containerFiles.put(id, ContainerFile(id, name, content)) != null) {
                throw FormatException(t(mark("LibProsperoPkg", "sce_sys/{0} is there twice. Upper and lower case are the same in a package."), name))
            }
        }

        /** The console shows the DDS versions of the pictures. The ones that are not in the folder are made here. */
        fun addPictures() {
            for (file in containerFiles.values.filter { it.name.endsWith(".png") }) {
                val name = file.name.removeSuffix(".png") + ".dds"
                val id = numbers[name] ?: continue
                if (id in containerFiles) continue
                val picture = pictures.create(file.source, "${SourceTree.SYSTEM_FOLDER}/$name")
                if (picture != null) containerFiles[id] = ContainerFile(id, name, picture)
                else warnings += t(mark("LibProsperoPkg", "sce_sys/{0} is not a picture that can be read, so the package has no {1}."), file.name, name)
            }
        }

        /** Adds the library right.sprx, and a keystone when the folder has none. Saved games belong to the keystone, so the one of the folder is kept. */
        fun addApplicationFiles(folders: List<String>, passcode: String) {
            if (imageFiles.none { it.path == KEYSTONE }) imageFiles += SourceFile(KEYSTONE, SystemFiles.createKeystone(passcode))
            // The folder can be there in another spelling.
            val about = folders.firstOrNull { it.equals(ABOUT_FOLDER, ignoreCase = true) } ?: ABOUT_FOLDER
            imageFiles += SourceFile("$about/right.sprx", PlayGoFiles.rightSprx, isModule = true)
        }

        /** The console starts an application and shows an add-on only with a license. */
        fun addLicense(settings: PackageSettings) {
            addCreated(ContainerFile.LICENSE_DAT, LicenseFiles.createLicense(settings.contentId, settings.isAddOn, param.drmType, settings.entitlementKey))
            addCreated(ContainerFile.LICENSE_INFO, LicenseFiles.createInfo(settings.contentId, settings.isAddOn, settings.entitlementKey))
        }

        private fun addCreated(id: Int, data: ByteArray) {
            containerFiles[id] = createdFile(id, data)
        }
    }

    companion object {
        private const val PARAM = "sce_sys/param.json"
        private const val KEYSTONE = "sce_sys/keystone"
        private const val ABOUT_FOLDER = "sce_sys/about"

        /** The installation data of an extracted package. Every package gets its own. */
        private const val INSTALLATION_FOLDER = "sce_suppl"

        /** Every package gets its own ones. */
        private val createdFiles = setOf(
            ContainerFile.LICENSE_DAT, ContainerFile.LICENSE_INFO, ContainerFile.IMAGE_DIGESTS, ContainerFile.PLAYGO_CHUNKS, ContainerFile.PLAYGO_HASHES, ContainerFile.PLAYGO_FILES,
        )

        /** A console writes these files to sce_sys of an installed application. They are no part of a package. */
        private val filesOfTheConsole = setOf("disc_info.dat", "pfs-version.dat", "ext_info.dat")

        /** Projects and the copies of programs that other tools make before they change them. */
        private val otherEndings = listOf(".gp4", ".gp5", ".esbak")

        /** The numbers of all files for the container. The ones in front of 0x400 belong to its tables. */
        private val numbers: Map<String, Int> by lazy {
            val map = HashMap<String, Int>()
            for (id in 0x400..0x207F) EntryNames.ofPs5(id.toLong())?.let { map[it] = id }
            map
        }

        /** The path below sce_sys in lower case, or nothing for a file in another folder. */
        private fun systemNameOf(path: String) = if (path.startsWith("${SourceTree.SYSTEM_FOLDER}/")) path.substring(SourceTree.SYSTEM_FOLDER.length + 1).lowercase() else ""

        /** A file for the container that is not from the folder. */
        fun createdFile(id: Int, data: ByteArray): ContainerFile = createdFile(id, data.size.toLong()) { MemorySource(data) }

        fun createdFile(id: Int, size: Long, open: () -> RandomSource): ContainerFile {
            val name = EntryNames.ofPs5(id.toLong())!!
            return ContainerFile(id, name, SourceFile("${SourceTree.SYSTEM_FOLDER}/$name", size, open = open))
        }

        /** Leaves out all files that do not belong into a package, see above. */
        fun leaveOutUnused(files: SourceTree, isAddOn: Boolean, operation: Operation): SourceTree {
            var used = files
            if (files.folders.any { SourceTree.isIn(it, INSTALLATION_FOLDER) }) {
                operation.log(t(mark("LibProsperoPkg", "{0} is not used. Every package gets its own."), INSTALLATION_FOLDER))
                used = files.without(INSTALLATION_FOLDER)
            }
            return used.change { file ->
                val path = file.path
                val name = systemNameOf(path)
                val problem = when {
                    otherEndings.any { path.endsWith(it, ignoreCase = true) } -> t(mark("LibProsperoPkg", "{0} is not used."), path)
                    name in filesOfTheConsole -> t(mark("LibProsperoPkg", "{0} is not used. It belongs to an installed application."), path)
                    name == "param.sfo" -> t(mark("LibProsperoPkg", "{0} is not used. PS5 packages have a param.json."), path)
                    !isAddOn && SourceTree.isIn(path, ABOUT_FOLDER) -> t(mark("LibProsperoPkg", "{0} is not used. Every package gets the one of the publishing tools."), path)
                    numbers[name] in createdFiles -> t(mark("LibProsperoPkg", "{0} is not used. Every package gets its own."), path)
                    else -> null
                }
                if (problem != null) operation.log(problem)
                file.takeIf { problem == null }
            }
        }

        /** Reads param.json. */
        fun readParam(files: SourceTree, isAddOn: Boolean): PackageParam {
            val file = files.find(PARAM) ?: throw FormatException(t(mark("LibProsperoPkg", "sce_sys/param.json is missing. Every package needs it.")))
            return PackageParam.read(file.read(), !isAddOn, hasProgram = files.find(ProgramSigner.MAIN_PROGRAM) != null)
        }

        /**
         * Sorts the files.
         * @param files The files with signed programs, see [leaveOutUnused] and [ProgramSigner.sign].
         * @param warnings Gets everything the user should know about the files.
         */
        fun read(files: SourceTree, param: PackageParam, settings: PackageSettings, warnings: MutableList<String>, operation: Operation): PackageSource {
            val reader = Reader(param, warnings, operation)
            files.files.forEach(reader::add)
            if (!settings.isAddOn) reader.addApplicationFiles(files.folders, settings.passcode)
            reader.addPictures()
            if (settings.isAddOn || param.needsLicense) reader.addLicense(settings)
            return PackageSource(reader.containerFiles.values.toList(), reader.imageFiles, files.folders, reader.pictures)
        }
    }
}
