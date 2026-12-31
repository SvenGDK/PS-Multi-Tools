import Foundation

/// A memory card in an image file. Every change is written to the file at once. The file is only open while a function runs.
final class ImageCard: MemoryCard {
    let file: StorageFile
    private let journal: CardJournal

    /// The time for new entries. Tests use a fixed one.
    var now: () -> Date = { Date() }

    private init(_ file: StorageFile, _ changes: StorageFolder) throws {
        self.file = file
        journal = try CardJournal(changes, file.location)
    }

    /// Opens an image. Fails when the file is something else.
    /// - Parameter changes: A private folder of the app. Each change is saved there until it is complete in the image. When the app ends in the middle of
    ///   a change, the next use of the card completes it.
    static func open(_ file: StorageFile, _ changes: StorageFolder) throws -> ImageCard {
        let card = try ImageCard(file, changes)
        try card.read { _ in }
        return card
    }

    /// Creates a formatted card. An existing file is replaced.
    /// - Parameters:
    ///   - name: Name with the ending of the program that will use the card, see ``wantsEcc(_:)``.
    ///   - megabytes: 8, 16, 32 or 64. Games are only made for 8 MB.
    static func create(_ folder: StorageFolder, _ name: String, _ megabytes: Int, _ changes: StorageFolder, _ operation: Operation) throws -> ImageCard {
        let card = NewCard(megabytes: megabytes, hasEcc: wantsEcc(name) != false, time: Date())
        try folder.requireSpace(card.size)
        return try ImageCard(folder.write(name) { try card.writeTo($0, operation) }, changes)
    }

    /// Error correction data belongs into the files of PCSX2 (.ps2) and the PS3 (.vm2), but not into those of Open PS2 Loader (.bin).
    /// Other names tell nothing.
    static func wantsEcc(_ name: String) -> Bool? {
        switch FileNames.ending(name) {
        case ".ps2", ".vm2": true
        case ".bin": false
        default: nil
        }
    }

    var name: String { file.name }

    func info(operation: Operation = Operation()) throws -> CardInfo {
        try read { try CardInfo(size: $0.size, free: $0.freeSpace(), pageSize: CardImage.pageSize, pagesPerBlock: CardImage.pagesPerBlock, hasEcc: $0.hasEcc) }
    }

    func list(_ folder: String, operation: Operation = Operation()) throws -> [CardEntry] { try read { try $0.list(folder) } }

    @discardableResult
    func extract(_ entry: CardEntry, _ folder: StorageFolder, _ name: String, _ operation: Operation) throws -> StorageFile {
        let file = try read { image in try folder.write(name) { try image.readFile(entry.path, $0, operation) } }
        if let modified = entry.modified { file.setModified(Int((modified.timeIntervalSince1970 * 1000).rounded())) }
        return file
    }

    func add(_ files: [StorageFile], _ folder: String, _ operation: Operation) throws {
        try change { image in
            for (i, source) in files.enumerated() {
                try operation.report(i, files.count, text: t("Adding {0}", source.name))
                try use(source.open()) { content in
                    if content.size > image.size { throw UserException(t("{0} is larger than the memory card.", source.name)) }
                    try image.writeFile(CardPath.join(CardPath.clean(folder), source.name), content, now(), operation)
                }
            }
        }
    }

    func createFolder(_ path: String, _ operation: Operation) throws { try change { try $0.createFolder(path, now()) } }

    func delete(_ entry: CardEntry, _ operation: Operation) throws { try change { try $0.delete(entry.path) } }

    func format(_ operation: Operation) throws {
        try operation.throwIfCancelled()
        try journal.finish(file)
        try use(file.edit()) { target in
            let old = try CardImage.open(target, name)
            let new = NewCard(megabytes: old.size >> 20, hasEcc: old.hasEcc, time: now())
            try use(CardJournal.Change(journal, target, new.stride, new.pageCount)) { change in
                for page in new.usedPages { try change.put(page, target.readAt(page * new.stride, new.stride), new.page(page)) }
                try change.commit()
            }
            // With these pages the card is empty. The rest is only erased, so an interruption from here on does no harm.
            let used = Set(new.usedPages)
            let writer = PageWriter(target, new.stride)
            for page in 0..<new.pageCount where !used.contains(page) {
                let place = try writer.next(page)
                for i in place..<place + new.stride { writer.buffer[i] = CardImage.erased }
            }
            try writer.flush()
            if target.size > new.size { try target.truncate(new.size) }
        }
    }

    @discardableResult
    func saveImage(_ folder: StorageFolder, _ name: String, _ operation: Operation) throws -> StorageFile {
        try read { image in
            let withEcc = Self.wantsEcc(name) ?? image.hasEcc
            try folder.requireSpace(image.imageSize(withEcc))
            return try folder.write(name) { try image.writeImage($0, withEcc, operation) }
        }
    }

    private func read<R>(_ action: (CardImage) throws -> R) throws -> R {
        try journal.finish(file)
        return try use(file.open()) { try action(CardImage.open($0, name)) }
    }

    /// Changes the image. After an error it is as before.
    private func change(_ action: (CardImage) throws -> Void) throws {
        try journal.finish(file)
        try use(file.edit()) { target in
            let image = try CardImage.open(target, name)
            try use(CardJournal.Change(journal, target, image.stride, image.pageCount)) { change in
                image.begin(change)
                try action(image)
                try image.commit()
            }
        }
    }
}
