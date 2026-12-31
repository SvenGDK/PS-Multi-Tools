import Foundation

/// The files for a package. The build only reads them.
struct Ps5AppFiles {
    static let param = "sce_sys/param.json"
    private static let mostJson = 4 << 20
    private static let keystone = "keystone"

    // Extracted packages have two folders that do not belong to the app: tables for the installer and entries that only a console can read.
    private static let installationFolder = "sce_suppl"
    private static let encryptedFolder = "encrypted"

    /// Dumps have readable copies of their programs in this folder.
    private static let copiesFolder = "decrypted"

    /// Copies of files that other tools have changed, and projects.
    private static let backupEndings = [".esbak", ".psbak", ".prx.bak", ".sprx.bak", ".elf.bak", ".self.bak", ".gp5"]

    /// Files that every package gets new, or that a console writes next to an installed app.
    private static let generatedFiles: Set = [
        keystone, "license.dat", "license.info", "param.sfo", "disc_info.dat", "pfs-version.dat", "ext_info.dat", "playgo-chunk.dat", "playgo-ficm.dat",
        "playgo-hash-table.dat", "imagedigs.dat",
    ]

    let tree: SourceTree

    /// Encrypted programs of a dump, as paths in the package. Their readable copies take their place.
    var replacedPrograms: [String] = []

    /// Number of files.
    var count: Int { tree.files.count }

    /// Size of all files.
    var size: Int { tree.files.reduce(0) { $0 + $1.size } }

    /// The values of param.json.
    func readParam() throws -> Ps5ParamInfo {
        guard let file = tree.find(Self.param) else { throw UserException(t("The project has no {0}. Every package needs one.", Self.param)) }
        return try Ps5ParamInfo.parse(try use(file.open()) { try $0.readAll(maxSize: Self.mostJson) }.text())
    }

    /// The programs that cannot start from the package, as a text for the user. Nil when all of them can.
    func findProblem(_ operation: Operation) throws -> String? {
        let programs = try tree.files.filter { Ps5Programs.hasModuleName($0.path) }.map { file in
            try operation.throwIfCancelled()
            return Ps5Programs.inspect(file.path, try file.readStart(Ps5Programs.headerWindow))
        }
        let wrong = programs.filter { !$0.canStart && $0.kind != .notExecutable }.sorted(by: Ps5Programs.order)
        if wrong.isEmpty { return nil }
        if wrong.count == 1 { return Texts.titled(wrong[0].path, wrong[0].note) }
        let names = Texts.firstOf(wrong.map(\.path), most: 5)
        return Texts.sentences(t(wrong.count, "{0} cannot start.", "{0} cannot start.", names), t("Such programs are usually still encrypted."))
    }

    /// Everything from the folder of an app or game except files that every package gets new and backups. The readable copies of a dump only take the
    /// place of encrypted programs.
    static func of(_ folder: StorageFolder, _ operation: Operation) throws -> Ps5AppFiles {
        if try folder.fileAt(param) == nil { throw UserException(t("There is no sce_sys/param.json in {0}. Choose the folder of an app or game.", folder.location)) }
        var folders: [String] = []
        var files: [SourceFile] = []
        var originals: [String: StorageFile] = [:]
        var systemFiles: [StorageFile] = []
        var copies: [(path: String, file: StorageFile)] = []
        func add(_ path: String, _ file: StorageFile) {
            files.append(SourceFile(path: path, file: file))
            originals[path.lowercased()] = file
        }

        for entry in try folder.list().sortedBy({ $0.name }) {
            let name = entry.name
            if let file = entry as? StorageFile {
                if !isBackup(name) { add(try checkName(name), file) }
                continue
            }
            guard let folder = entry as? StorageFolder, !name.equalsIgnoreCase(installationFolder) else { continue }
            let content = try folder.walk(operation)
            let inside = content.compactMap { path, item in (item as? StorageFile).map { (path: path, file: $0) } }
            if name.equalsIgnoreCase(encryptedFolder) && inside.allSatisfy({ $0.path.containsIgnoreCase(".pkg_") }) { continue }
            if try name.equalsIgnoreCase(copiesFolder) && inside.allSatisfy({ try Ps5Executables.canStart($0.file) }) {
                copies = inside
                continue
            }
            let isSystem = name.equalsIgnoreCase(SourceTree.systemFolder)
            let top = isSystem ? SourceTree.systemFolder : try checkName(name)
            folders.append(top)
            for (path, item) in content where !(isSystem && isInAbout(path, item)) {
                if item is StorageFolder {
                    folders.append(top + "/" + path)
                } else if let file = item as? StorageFile, !isBackup(file.name), !(isSystem && isGenerated(file.name)) {
                    add(top + "/" + path, file)
                }
            }
            if isSystem { systemFiles += inside.filter { !$0.path.contains("/") }.map(\.file) }
        }

        var replaced: [String] = []
        for (path, copy) in copies.sortedBy({ $0.path }) {
            try operation.throwIfCancelled()
            guard let original = originals[path.lowercased()], !path.hasPrefixIgnoreCase(SourceTree.systemFolder), try !Ps5Executables.canStart(original) else { continue }
            let index = files.firstIndex { $0.path.equalsIgnoreCase(path) }!
            files[index] = SourceFile(path: files[index].path, file: copy)
            replaced.append(files[index].path)
        }
        // Folders and files in the order of their names, as in every package.
        let tree = SourceTree(folders: folders.sorted(), files: files.sortedBy { $0.path })
        return Ps5AppFiles(tree: addSystemFiles(tree, systemFiles), replacedPrograms: replaced)
    }

    /// Games from a console have some pictures only as DDS, and a keystone that their saved games belong to. The package takes these files. The builder makes all
    /// others of their kind.
    private static func addSystemFiles(_ tree: SourceTree, _ systemFiles: [StorageFile]) -> SourceTree {
        var result = tree
        for file in systemFiles {
            let name = SourceTree.systemFolder + "/" + file.name.lowercased()
            let isMissing = name.hasSuffix(".dds") ? tree.find(name.removeSuffix(".dds") + ".png") == nil : name.hasSuffix("/" + keystone)
            if isMissing && result.find(name) == nil { result = result.with(SourceFile(path: name, file: file)) }
        }
        return result
    }

    private static func isBackup(_ name: String) -> Bool { name.equalsIgnoreCase("eboot.bin.bak") || backupEndings.contains { name.hasSuffixIgnoreCase($0) } }

    private static func isGenerated(_ name: String) -> Bool { generatedFiles.contains(name.lowercased()) || name.hasSuffixIgnoreCase(".dds") }

    /// True for a folder with the name "about" and everything in it. Every package gets the library in it new.
    private static func isInAbout(_ path: String, _ entry: StorageEntry) -> Bool {
        let parts = path.split(separator: "/")
        return (entry is StorageFolder ? parts[...] : parts.dropLast()).contains { String($0).equalsIgnoreCase("about") }
    }

    /// Windows and the drives of consoles do not know names with these characters.
    private static func checkName(_ name: String) throws -> String {
        let isWrong = name.unicodeScalars.contains { ":*?\"<>|\\".unicodeScalars.contains($0) || $0.properties.generalCategory == .control }
        if isWrong { throw UserException(t("\"{0}\" cannot be used as a name in a package.", name)) }
        return name
    }
}
