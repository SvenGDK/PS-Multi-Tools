import Foundation

/// A resource file.
struct ResourceFile {
    let file: StorageFile
    /// Starts at the opened folder.
    let path: String

    /// Folder for the extracted files below the output folder.
    fileprivate func target() throws -> String {
        let parts = try FileNames.partsInside(path)
        return (parts.dropLast() + [FileNames.stem(parts.last ?? "")]).joined(separator: "/")
    }
}

/// What a page shows of an entry.
struct ResourcePreview {
    /// A PNG or JPG file, which the system decodes itself.
    var pictureFile: [UInt8]?
    /// A decoded texture.
    var picture: Picture?
    /// Text of a string table, XML, JSON or SVG file.
    var text = ""
    /// Size of the picture or why there is no preview.
    var note = ""
    /// True for sounds that `PcmReader` can open.
    var canPlay = false
}

/// Finds, downloads, shows and extracts resource files (.rco) of PS Vita, PS4 and PS5.
enum ResourceFiles {
    /// Extracted files go to this folder below the output folder.
    static let outputFolder = "Converted"

    /// The resource files of the PS5 home screen.
    static let consoleFolder = "/system_ex/vsh_asset"

    private static let ending = ".rco"
    private static let maxText = 200_000
    private static let maxSide = 2048

    /// All resource files below a folder, sorted by path.
    static func find(_ folder: StorageFolder, _ operation: Operation) throws -> [ResourceFile] {
        var found: [ResourceFile] = []
        try folder.visit(operation) { path, entry in
            if let file = entry as? StorageFile, FileNames.ending(path) == ending { found.append(ResourceFile(file: file, path: path)) }
            return true
        }
        if found.isEmpty { throw UserException(t("There are no resource files (*.rco) in this folder.")) }
        return found.sortedBy { $0.path.uppercased() }
    }

    /// Files that were chosen one by one. Files with the same name get a number, because they come from different folders.
    static func of(_ files: [StorageFile]) -> [ResourceFile] {
        var used = Set<String>()
        return files.sortedBy { $0.name.uppercased() }.map { file in
            let (stem, ending) = FileNames.split(file.name)
            var path = file.name
            var number = 2
            while !used.insert(path.lowercased()).inserted {
                path = "\(stem) (\(number))\(ending)"
                number += 1
            }
            return ResourceFile(file: file, path: path)
        }
    }

    /// Downloads the resource files of the PS5 home screen over FTP.
    static func download(_ address: FtpAddress, _ folder: StorageFolder, _ operation: Operation) throws -> Outcome {
        try operation.begin(t("Connecting to the PS5"))
        return try use(ConsoleFtp.connect(address, operation)) { console in
            let files = try console.list(consoleFolder, operation).filter { !$0.isFolder && FileNames.ending($0.name) == ending }
            if files.isEmpty { throw UserException(t("There are no resource files in {0} on the console.", consoleFolder)) }
            let total = Double(max(1, files.reduce(0) { $0 + $1.size }))
            var done = 0
            var saved: [StorageEntry] = []
            for file in files {
                operation.log(Texts.listOf([file.name, ByteSize.format(file.size)]))
                let part = operation.part(Double(done) / total, min(1, Double(done + file.size) / total))
                done += file.size
                saved.append(try console.downloadFile(file.path, folder, FileNames.clean(file.name), part))
            }
            return Outcome(message: t(files.count, "{0} resource file was downloaded.", "{0} resource files were downloaded.", files.count), files: saved)
        }
    }

    /// True when the output folder has extracted files of these resource files already. They would be replaced.
    static func isExtracted(_ files: [ResourceFile], _ output: StorageFolder) throws -> Bool {
        for file in files { if try output.at(outputFolder + "/" + file.target()) is StorageFolder { return true } }
        return false
    }

    /// Names the damaged entries of an open file, or nil when all are fine.
    static func damageOf(_ file: RcoFile) -> String? { damageText(file.entries.filter(\.isDamaged).map(\.path)) }

    private static func damageText(_ names: [String]) -> String? {
        names.isEmpty ? nil : t(names.count, "{0} part could not be read: {1}.", "{0} parts could not be read: {1}.", names.count, Texts.firstOf(names))
    }

    /// Extracts some entries of an open file into a folder.
    static func extract(_ file: RcoFile, _ entries: [RcoEntry], _ folder: StorageFolder, _ options: RcoOptions, _ operation: Operation) throws -> Outcome {
        let count = try file.extract(folder, entries, options, operation)
        let damage = damageText(entries.filter(\.isDamaged).map(\.path))
        let text = t(count, "{0} file was extracted.", "{0} files were extracted.", count)
        return Outcome(message: Texts.sentences(text, damage), state: damage == nil ? .good : .warning, files: [folder])
    }

    /// Extracts everything into a folder for each resource file. A damaged one does not stop the others.
    static func extract(_ files: [ResourceFile], _ output: StorageFolder, _ options: RcoOptions, _ operation: Operation) throws -> Outcome {
        let folder = try output.folder(outputFolder)
        let writer = FolderWriter(folder)
        var damaged: [String] = []
        var count = 0
        var failed = 0
        for (index, item) in files.enumerated() {
            let part = operation.part(Double(index) / Double(files.count), Double(index + 1) / Double(files.count))
            do {
                let opened = try RcoFile.open(item.file, operation: part)
                let target = try item.target()
                let written = try opened.extract(writer.folder(target), opened.entries, options, part)
                operation.log(Texts.titled(item.path, Counts.files(written)))
                count += written
                damaged += opened.entries.filter(\.isDamaged).map { files.count == 1 ? $0.path : target + "/" + $0.path }
            } catch let error as UserException {
                operation.log(error.message.contains(item.path) ? error.message : Texts.titled(item.path, error.message))
                failed += 1
            }
        }
        let text = t(count, "{0} file was extracted.", "{0} files were extracted.", count)
        if failed == 0 && damaged.isEmpty { return Outcome(message: text, files: [folder]) }
        let problem = failed == 0 ? nil : t(failed, "{0} resource file could not be read. See the log.", "{0} resource files could not be read. See the log.", failed)
        return Outcome(message: Texts.sentences(text, damageText(damaged), problem), state: failed == files.count ? .bad : .warning, files: [folder])
    }

    /// Never fails: the note tells why there is no preview.
    static func preview(_ file: RcoFile, _ entry: RcoEntry) -> ResourcePreview {
        do {
            if entry.isDamaged { throw UserException(RcoFile.damageOf(entry.name)) }
            switch entry.extension {
            case ".png", ".jpg":
                let data = try file.read(entry)
                let size = try Pictures.sizeOf(data)
                return ResourcePreview(pictureFile: data, note: "\(size.width) x \(size.height)")
            case ".dds":
                let picture = try DdsImage.decode(file.read(entry))
                return ResourcePreview(picture: picture.smaller(maxSide), note: "\(picture.width) x \(picture.height)")
            case ".cxml": return ResourcePreview(text: cut(try RcoDocument.parse(file.read(entry)).toXml()))
            case ".json", ".xml", ".svg": return ResourcePreview(text: cut(try file.read(entry).text().removePrefix("\u{FEFF}")))
            case ".vag": return ResourcePreview(note: t("Sounds in this format can be saved, but not played here."))
            case ".wav", ".at9": return ResourcePreview(note: t("Sound"), canPlay: true)
            default: return ResourcePreview(note: t("There is no preview for this kind of file."))
            }
        } catch {
            return ResourcePreview(note: t("No preview. {0}", describe(error)))
        }
    }

    private static func cut(_ text: String) -> String { text.utf8.count <= maxText ? text : String(text.prefix(maxText)) + "\n..." }
}
