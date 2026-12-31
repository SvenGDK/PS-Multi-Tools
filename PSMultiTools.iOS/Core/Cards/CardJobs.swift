import Foundation

/// Programs that a new card image can be made for. The PS3 accepts only 8 MB.
enum CardKind: CaseIterable, Hashable {
    case pcsx2
    case ps3
    case openPs2Loader

    var label: String {
        switch self {
        case .pcsx2: t("PCSX2 (.ps2)")
        case .ps3: t("PS2 games on the PS3 (.vm2)")
        case .openPs2Loader: t("Open PS2 Loader (.bin)")
        }
    }

    var `extension`: String {
        switch self {
        case .pcsx2: ".ps2"
        case .ps3: ".vm2"
        case .openPs2Loader: ".bin"
        }
    }

    /// The possible sizes in megabytes.
    var sizes: [Int] { self == .ps3 ? [8] : [8, 16, 32, 64] }

    /// Name of a size in megabytes.
    static func sizeLabel(_ megabytes: Int) -> String {
        switch megabytes {
        case 8: t("8 MB, works with all games")
        case 16: t("16 MB")
        case 32: t("32 MB")
        case 64: t("64 MB")
        default: ByteSize.format(megabytes << 20)
        }
    }
}

/// An open folder of a memory card with the values of the card.
struct CardFolder {
    let info: CardInfo
    let path: String
    /// Folders first, then sorted by name.
    let entries: [CardEntry]

    /// Size, free space and technical values of the card.
    var facts: [String] {
        [
            t("Size: {0}", ByteSize.format(info.size)), t("Free: {0}", ByteSize.format(info.free)), t("Page: {0}", Counts.bytes(info.pageSize)),
            t("Block: {0}", t(info.pagesPerBlock, "{0} page", "{0} pages", info.pagesPerBlock)), t("ECC: {0}", info.hasEcc ? t("yes") : t("no")),
        ]
    }

    /// Error text for the name of a new folder, or nil.
    func problem(_ name: String) -> String? { CardPath.problem(name) ?? (find([name]).isEmpty ? nil : t("This name already exists.")) }

    /// The names of a list that are already in this folder.
    func find(_ names: [String]) -> [String] {
        let wanted = Set(names.map { $0.uppercased() })
        return entries.map(\.name).filter { wanted.contains($0.uppercased()) }
    }
}

/// What the page for memory cards does, with its texts.
enum CardJobs {
    /// Endings of card images.
    static let extensions = [".ps2", ".vm2", ".bin", ".mc2", ".mcd", ".vmc"]

    /// Reads the card and a folder. A folder that is gone leads to the root.
    static func read(_ card: MemoryCard, _ folder: String, operation: Operation = Operation()) throws -> CardFolder {
        let info = try card.info(operation: operation)
        let path = CardPath.clean(folder)
        do {
            return CardFolder(info: info, path: path, entries: sorted(try card.list(path, operation: operation)))
        } catch let error as UserException {
            if path.isEmpty { throw error }
            return CardFolder(info: info, path: "", entries: sorted(try card.list("", operation: operation)))
        }
    }

    private static func sorted(_ entries: [CardEntry]) -> [CardEntry] {
        let sorted = entries.sortedBy { $0.name.uppercased() }
        return sorted.filter(\.isFolder) + sorted.filter { !$0.isFolder }
    }

    /// Checks names and space before files are added. Fails with a text for the user.
    static func check(_ sources: [StorageEntry], _ info: CardInfo) throws {
        for source in sources {
            if let problem = CardPath.problem(source.name) { throw UserException(t("{0} cannot be stored on a memory card. {1}", source.name, problem)) }
        }
        let needed = try CardTransfer.spaceFor(sources)
        if needed > info.free { throw UserException(t("The files need {0}, but the memory card only has {1} free.", ByteSize.format(needed), ByteSize.format(info.free))) }
    }

    @discardableResult
    static func add(_ card: MemoryCard, _ sources: [StorageEntry], _ folder: String, _ operation: Operation) throws -> Outcome {
        try check(sources, card.info(operation: operation))
        let count = try CardTransfer.add(card, sources, folder, operation)
        return Outcome(message: t(count, "{0} file was added to the memory card.", "{0} files were added to the memory card.", count))
    }

    /// The names of entries that exist in a folder of the device already.
    static func existing(_ entries: [CardEntry], _ folder: StorageFolder) throws -> [String] { try entries.map(\.name).filter { try folder.find(FileNames.clean($0)) != nil } }

    @discardableResult
    static func extract(_ card: MemoryCard, _ entries: [CardEntry], _ folder: StorageFolder, _ operation: Operation) throws -> Outcome {
        let count = try CardTransfer.extract(card, entries, folder, operation)
        let single = entries.count == 1 ? try folder.find(FileNames.clean(entries[0].name)) : nil
        return Outcome(message: t(count, "{0} file was extracted.", "{0} files were extracted.", count), files: [single ?? folder])
    }

    /// Question before files are replaced.
    /// - Parameter folder: Place on the device, nil for the open folder of the memory card.
    static func replaceQuestion(_ names: [String], _ folder: String?) -> String {
        let text: String
        if names.count == 1 {
            text = folder.map { t("{0} is already in {1}.", names[0], $0) } ?? t("{0} is already in this folder.", names[0])
        } else if let folder {
            text = t(names.count, "{0} of these names is already in {1}.", "{0} of these names are already in {1}.", names.count, folder)
        } else {
            text = t(names.count, "{0} of these names is already in this folder.", "{0} of these names are already in this folder.", names.count)
        }
        return Texts.sentences(text, t("Files with the same name are replaced."))
    }

    /// - Parameter name: Name of the new folder, see ``CardFolder/problem(_:)``.
    @discardableResult
    static func createFolder(_ card: MemoryCard, _ folder: String, _ name: String, _ operation: Operation) throws -> Outcome {
        try card.createFolder(CardPath.join(CardPath.clean(folder), name), operation)
        return Outcome(message: t("The folder {0} was created.", name))
    }

    /// Question before entries are deleted.
    static func deleteQuestion(_ entries: [CardEntry]) -> String {
        let text: String
        if entries.count != 1 {
            text = t(
                entries.count, "{0} entry will be deleted from the memory card. Folders are deleted with everything in them.",
                "{0} entries will be deleted from the memory card. Folders are deleted with everything in them.", entries.count)
        } else if entries[0].isFolder {
            text = t("The folder {0} and all files inside will be deleted from the memory card.", entries[0].name)
        } else {
            text = t("{0} will be deleted from the memory card.", entries[0].name)
        }
        return Texts.sentences(text, t("This cannot be undone."))
    }

    @discardableResult
    static func delete(_ card: MemoryCard, _ entries: [CardEntry], _ operation: Operation) throws -> Outcome {
        for (i, entry) in entries.enumerated() {
            try operation.report(i, entries.count, text: t("Deleting {0}", entry.name))
            try card.delete(entry, operation)
        }
        if entries.count == 1 { return Outcome(message: t("{0} was deleted.", entries[0].name)) }
        return Outcome(message: t(entries.count, "{0} entry was deleted.", "{0} entries were deleted.", entries.count))
    }

    /// Question before a card is formatted.
    static func formatQuestion(_ card: MemoryCard) -> String {
        Texts.sentences(t("Everything on the memory card ({0}) will be deleted, including all saved games.", card.name), t("This cannot be undone."))
    }

    @discardableResult
    static func format(_ card: MemoryCard, _ operation: Operation) throws -> Outcome {
        try operation.begin(t("Formatting the memory card"))
        try card.format(operation)
        return Outcome(message: t("The memory card was formatted."))
    }

    /// - Parameter name: Name of the new image. Its ending tells for which program, see ``ImageCard/wantsEcc(_:)``.
    @discardableResult
    static func saveImage(_ card: MemoryCard, _ folder: StorageFolder, _ name: String, _ operation: Operation) throws -> Outcome {
        let saved = try card.saveImage(folder, name, operation)
        return Outcome(message: t("{0} was saved.", saved.name), files: [saved])
    }
}
