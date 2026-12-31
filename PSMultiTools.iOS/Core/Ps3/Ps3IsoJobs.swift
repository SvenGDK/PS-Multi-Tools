import Foundation

/// What the page for PS3 disc images can do.
enum Ps3IsoTask: CaseIterable {
    case create, extract, patch, split, join, decrypt

    private var texts: (label: String, help: String, action: String) {
        switch self {
        case .create: (mark("Create"), mark("Builds a disc image from a game folder."), mark("Create ISO"))
        case .extract: (mark("Extract"), mark("Writes the files of a disc image into a folder."), mark("Extract ISO"))
        case .patch: (mark("Patch"), mark("Lets a game start on older firmware."), mark("Patch ISO"))
        case .split: (mark("Split"), mark("Cuts a disc image into parts of 4 GB for FAT32 drives."), mark("Split ISO"))
        case .join: (mark("Join"), mark("Puts the parts of a disc image or of a large game file together."), mark("Join parts"))
        case .decrypt: (mark("Decrypt"), mark("Makes an encrypted disc image readable with the key of its disc."), mark("Decrypt ISO"))
        }
    }

    var label: String { t(texts.label) }

    var help: String { t(texts.help) }

    /// Text of the button that starts the task.
    var action: String { t(texts.action) }
}

/// Creates, extracts, patches, splits, joins and decrypts PS3 disc images, with suggested names, questions and the results in words.
enum Ps3IsoJobs {
    /// The task that fits to a chosen file or folder.
    static func taskFor(_ entry: StorageEntry, _ current: Ps3IsoTask) -> Ps3IsoTask {
        if entry is StorageFolder { return .create }
        if SplitFiles.isPart(entry.name) { return .join }
        return current == .create || current == .join ? .extract : current
    }

    /// Title, size and picture of a chosen disc image or game folder. Stops when it is no PS3 game.
    static func readGame(_ entry: StorageEntry, near: Neighbours = .none, operation: Operation? = nil) throws -> Ps3GameSummary {
        if let game = try Ps3GameSummary.read(entry, near: near, operation: operation) { return game }
        throw UserException(entry is StorageFolder ? t("This folder is not a disc game. Choose the folder that contains PS3_GAME.") : t("This is not a PS3 disc image."))
    }

    /// Suggested name for the image of a game folder.
    static func imageName(_ game: Ps3GameSummary) -> String { Ps3GameFolder.isoName(game.title, game.titleId) + ".iso" }

    /// Suggested name of the folder for the files of an image.
    static func folderName(_ image: String) -> String { FileNames.stem(SplitFiles.joinedName(image)) }

    /// Text to ask before files are written into a folder that is not empty, or nil.
    static func questionBeforeExtracting(_ folder: StorageFolder) throws -> String? {
        try folder.list().isEmpty ? nil : t("{0} already contains files. Files with the same name are replaced.", folder.location)
    }

    /// Text to ask before the parts of an image are written again, or nil. `name` is the name of the complete image.
    static func questionBeforeSplitting(_ folder: StorageFolder, _ name: String) throws -> String? {
        guard let first = try folder.find("\(name).0") as? StorageFile else { return nil }
        return t("{0} is already in {1}. The parts will be written again.", first.name, folder.location)
    }

    /// - Parameter split: Writes parts of 4 GB for FAT32 drives.
    static func create(_ gameFolder: StorageFolder, _ folder: StorageFolder, _ name: String, _ split: Bool, _ operation: Operation) throws -> JobOutcome {
        let files = try Ps3IsoBuilder.create(gameFolder, folder, name, split, operation)
        if files.count == 1 { return JobOutcome(message: t("The ISO file was created."), files: files) }
        return JobOutcome(message: t(files.count, "The ISO file was created in {0} part.", "The ISO file was created in {0} parts.", files.count), files: files)
    }

    /// Extracts all files. The result has ``JobOutcome/isWarning`` for an encrypted image: then offer to decrypt it.
    /// - Parameter splitLargeFiles: Writes files over 4 GB in parts for FAT32 drives.
    static func extract(_ image: StorageFile, _ near: Neighbours, _ folder: StorageFolder, _ splitLargeFiles: Bool, _ operation: Operation) throws -> JobOutcome {
        try use(Ps3Iso.open(image, near: near)) { iso in
            let count = try Ps3IsoTools.extract(iso, folder, splitLargeFiles, operation)
            let isEncrypted = iso.isEncrypted == true
            let problem = isEncrypted ? t("The image is encrypted, so the game files cannot be used until the image is decrypted.") : nil
            return JobOutcome(message: Texts.sentences(t(count, "{0} file was extracted.", "{0} files were extracted.", count), problem), files: [folder], isWarning: isEncrypted)
        }
    }

    /// Changes the image itself. `version` is one of ``Ps3IsoTools/patchVersions``.
    static func patch(_ image: StorageFile, _ near: Neighbours, _ version: String, _ operation: Operation) throws -> JobOutcome {
        try use(Ps3Iso.open(image, near: near, writable: true)) { iso in
            let result = try Ps3IsoTools.patch(iso, version, operation)
            for program in result.programs { operation.log(t("Changed {0}", program)) }
            let count = result.programs.count
            let text = !result.parametersChanged && count == 0
                ? t("Nothing had to be changed. The game already starts on firmware {0}.", version)
                : Texts.sentences(t("The game asks for firmware {0} now.", version), t(count, "{0} program was changed.", "{0} programs were changed.", count))
            return JobOutcome(message: text, files: iso.parts)
        }
    }

    static func split(_ image: StorageFile, _ folder: StorageFolder, _ operation: Operation) throws -> JobOutcome {
        let parts = try SplitFiles.splitIso(image, folder, operation)
        return JobOutcome(message: t(parts.count, "The ISO file was split into {0} part.", "The ISO file was split into {0} parts.", parts.count), files: parts)
    }

    static func join(_ firstPart: StorageFile, _ near: Neighbours, _ folder: StorageFolder, _ name: String, _ operation: Operation) throws -> JobOutcome {
        JobOutcome(message: t("The parts were joined."), files: [try SplitFiles.join(firstPart, near, folder, name, operation)])
    }

    /// `key` is the text of the key field: 32 hex characters.
    static func decrypt(_ image: StorageFile, _ near: Neighbours, _ key: String, _ folder: StorageFolder, _ name: String, _ operation: Operation) throws -> JobOutcome {
        JobOutcome(message: t("The ISO file was decrypted."), files: [try Ps3IsoDecryption.decrypt(image, near, key, folder, name, operation)])
    }

    /// Searches the key of an image. The result is the key, or nil, and a text that says where it was found or what to do without it.
    /// - Parameters:
    ///   - keyFolder: Another folder with key files.
    ///   - table: The key table (dkeydb.html).
    static func findKey(_ image: StorageFile, _ near: Neighbours, keyFolder: StorageFolder? = nil, table: StorageFile? = nil) throws -> (key: DiscKey?, text: String) {
        let (key, titleId) = try use(Ps3Iso.open(image, near: near)) { iso -> (DiscKey?, String) in
            let titleId = try iso.readSfo()?.text("TITLE_ID") ?? ""
            return (iso.isEncrypted == false ? nil : try DiscKeys.find(image, near, titleId, iso.data.size, keyFolder: keyFolder, table: table), titleId)
        }
        if let key { return (key, t("Found in {0}.", key.source)) }
        return (nil, t("No key was found for {0}. Enter it, or choose the .dkey file that belongs to this disc.", titleId.nilIfEmpty ?? image.name))
    }
}
