// From LibProsperoPkg, a library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GNU General Public License, version 3
import Foundation

/// Decides where each file of a package belongs:
///
///     container   param.json, pictures, sounds, trophies (trophy2), activities (uds), network files and all others in sce_sys that have an entry number, and a
///                 new license
///     image       everything else. Applications also have a keystone, which is made when the folder has none, and the library about/right.sprx of the
///                 publishing tools
///     not used    licenses of the store, which only work on one console; files that describe the image of one certain package (imagedigs.dat, the PlayGo files and
///                 the folder sce_suppl of extracted packages); files that a console writes next to an installed application (pfs-version.dat and others);
///                 projects and copies of programs
struct PackageSource {
    private static let param = "sce_sys/param.json"
    private static let keystone = "sce_sys/keystone"
    private static let aboutFolder = "sce_sys/about"

    /// The installation data of an extracted package. Every package gets its own.
    private static let installationFolder = "sce_suppl"

    /// Every package gets its own ones.
    private static let createdFiles: Set = [
        ContainerFile.licenseDat, ContainerFile.licenseInfo, ContainerFile.imageDigests, ContainerFile.playgoChunks, ContainerFile.playgoHashes, ContainerFile.playgoFiles,
    ]

    /// A console writes these files to sce_sys of an installed application. They are no part of a package.
    private static let filesOfTheConsole: Set = ["disc_info.dat", "pfs-version.dat", "ext_info.dat"]

    /// Projects and the copies of programs that other tools make before they change them.
    private static let otherEndings = [".gp4", ".gp5", ".esbak"]

    /// The numbers of all files for the container. The ones in front of 0x400 belong to its tables.
    private static let numbers: [String: Int] = (0x400...0x207F).reduce(into: [:]) { map, id in if let name = EntryNames.ofPs5(id) { map[name] = id } }

    /// All files for the container except the ones that describe the image.
    let containerFiles: [ContainerFile]
    let imageFiles: [SourceFile]
    /// All folders, also the empty ones.
    let folders: [String]
    let pictures: DdsPictures

    /// The path below sce_sys in lower case, or nothing for a file in another folder.
    private static func systemNameOf(_ path: String) -> String {
        let folder = SourceTree.systemFolder + "/"
        return path.hasPrefix(folder) ? String(path.dropFirst(folder.count)).lowercased() : ""
    }

    /// A file for the container that is not from the folder.
    static func createdFile(_ id: Int, _ data: [UInt8]) -> ContainerFile { createdFile(id, data.count) { MemorySource(data) } }

    static func createdFile(_ id: Int, _ size: Int, _ open: @escaping () throws -> RandomSource) -> ContainerFile {
        let name = EntryNames.ofPs5(id)!
        return ContainerFile(id: id, name: name, source: SourceFile(path: SourceTree.systemFolder + "/" + name, size: size, open: open))
    }

    /// Leaves out all files that do not belong into a package, see above.
    static func leaveOutUnused(_ files: SourceTree, _ isAddOn: Bool, _ operation: Operation) -> SourceTree {
        var used = files
        if files.folders.contains(where: { SourceTree.isIn($0, installationFolder) }) {
            operation.log(t(mark("LibProsperoPkg", "{0} is not used. Every package gets its own."), installationFolder))
            used = files.without(installationFolder)
        }
        return used.change { file in
            guard let problem = problemOf(file.path, isAddOn) else { return file }
            operation.log(problem)
            return nil
        }
    }

    /// The reason why a file is no part of a package, or nil when it is one.
    private static func problemOf(_ path: String, _ isAddOn: Bool) -> String? {
        let name = systemNameOf(path)
        if otherEndings.contains(where: { path.hasSuffixIgnoreCase($0) }) { return t(mark("LibProsperoPkg", "{0} is not used."), path) }
        if filesOfTheConsole.contains(name) { return t(mark("LibProsperoPkg", "{0} is not used. It belongs to an installed application."), path) }
        if name == "param.sfo" { return t(mark("LibProsperoPkg", "{0} is not used. PS5 packages have a param.json."), path) }
        if !isAddOn && SourceTree.isIn(path, aboutFolder) { return t(mark("LibProsperoPkg", "{0} is not used. Every package gets the one of the publishing tools."), path) }
        if let id = numbers[name], createdFiles.contains(id) { return t(mark("LibProsperoPkg", "{0} is not used. Every package gets its own."), path) }
        return nil
    }

    /// Reads param.json.
    static func readParam(_ files: SourceTree, _ isAddOn: Bool) throws -> PackageParam {
        guard let file = files.find(param) else { throw FormatException(t(mark("LibProsperoPkg", "sce_sys/param.json is missing. Every package needs it."))) }
        return try PackageParam.read(try file.read(), !isAddOn, files.find(ProgramSigner.mainProgram) != nil)
    }

    /// Sorts the files.
    /// - Parameters:
    ///   - files: The files with signed programs, see ``leaveOutUnused(_:_:_:)`` and ``ProgramSigner/sign(_:_:_:_:)``.
    ///   - warnings: Gets everything the user should know about the files.
    static func read(_ files: SourceTree, _ param: PackageParam, _ settings: PackageSettings, _ warnings: inout [String], _ operation: Operation) throws -> PackageSource {
        var reader = Reader(param: param, operation: operation, pictures: DdsPictures(operation: operation))
        for file in files.files { try reader.add(file) }
        if !settings.isAddOn { try reader.addApplicationFiles(files.folders, settings.passcode) }
        try reader.addPictures(&warnings)
        if settings.isAddOn || param.needsLicense { try reader.addLicense(settings) }
        return PackageSource(containerFiles: reader.containerFiles, imageFiles: reader.imageFiles, folders: files.folders, pictures: reader.pictures)
    }

    /// Sorts the files.
    private struct Reader {
        let param: PackageParam
        let operation: Operation
        let pictures: DdsPictures
        var imageFiles: [SourceFile] = []
        /// In the order in which they were added.
        var containerFiles: [ContainerFile] = []
        private var known = Set<Int>()

        init(param: PackageParam, operation: Operation, pictures: DdsPictures) {
            self.param = param
            self.operation = operation
            self.pictures = pictures
        }

        mutating func add(_ file: SourceFile) throws {
            let name = systemNameOf(file.path)
            guard let id = numbers[name] else {
                let isKeystone = file.path.equalsIgnoreCase(keystone)
                imageFiles.append(isKeystone ? SourceFile(path: keystone, size: file.size, isModule: file.isModule, open: file.open) : file)
                return
            }
            if let problem = try SystemFiles.problemOf(name, file) { throw FormatException(t(mark("LibProsperoPkg", "sce_sys/{0}: {1}"), name, problem)) }
            let content: SourceFile
            if id == ContainerFile.paramJson {
                content = SourceFile(path: file.path, data: param.data)
            } else if name.hasSuffix(".ucp") {
                content = try SystemFiles.repairArchive(file, operation)
            } else {
                content = file
            }
            if known.contains(id) { throw FormatException(t(mark("LibProsperoPkg", "sce_sys/{0} is there twice. Upper and lower case are the same in a package."), name)) }
            add(ContainerFile(id: id, name: name, source: content))
        }

        private mutating func add(_ file: ContainerFile) {
            known.insert(file.id)
            containerFiles.append(file)
        }

        /// The console shows the DDS versions of the pictures. The ones that are not in the folder are made here.
        mutating func addPictures(_ warnings: inout [String]) throws {
            for file in containerFiles where file.name.hasSuffix(".png") {
                let name = file.name.removeSuffix(".png") + ".dds"
                guard let id = numbers[name], !known.contains(id) else { continue }
                if let picture = try pictures.create(file.source, SourceTree.systemFolder + "/" + name) {
                    add(ContainerFile(id: id, name: name, source: picture))
                } else {
                    warnings.append(t(mark("LibProsperoPkg", "sce_sys/{0} is not a picture that can be read, so the package has no {1}."), file.name, name))
                }
            }
        }

        /// Adds the library right.sprx, and a keystone when the folder has none. Saved games belong to the keystone, so the one of the folder is kept.
        mutating func addApplicationFiles(_ folders: [String], _ passcode: String) throws {
            if !imageFiles.contains(where: { $0.path == keystone }) { imageFiles.append(SourceFile(path: keystone, data: SystemFiles.createKeystone(passcode))) }
            // The folder can be there in another spelling.
            let about = folders.first { $0.equalsIgnoreCase(aboutFolder) } ?? aboutFolder
            imageFiles.append(SourceFile(path: about + "/right.sprx", data: try PlayGoFiles.rightSprx(), isModule: true))
        }

        /// The console starts an application and shows an add-on only with a license.
        mutating func addLicense(_ settings: PackageSettings) throws {
            let license = try LicenseFiles.createLicense(settings.contentId, settings.isAddOn, param.drmType, settings.entitlementKey)
            add(createdFile(ContainerFile.licenseDat, license))
            add(createdFile(ContainerFile.licenseInfo, LicenseFiles.createInfo(settings.contentId, settings.isAddOn, settings.entitlementKey)))
        }
    }
}
