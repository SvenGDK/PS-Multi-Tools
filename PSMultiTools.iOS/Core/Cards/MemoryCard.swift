import Foundation

/// A PS2 memory card. All paths use "/", "" is the root folder.
protocol MemoryCard: AnyObject {
    /// Name for the page.
    var name: String { get }

    func info(operation: Operation) throws -> CardInfo

    /// Files and folders of a folder in the order of the card.
    func list(_ folder: String, operation: Operation) throws -> [CardEntry]

    /// Copies a file from the card to the device. An existing file is replaced.
    @discardableResult
    func extract(_ entry: CardEntry, _ folder: StorageFolder, _ name: String, _ operation: Operation) throws -> StorageFile

    /// Copies files into a folder of the card. Files with the same name are replaced. After an error no file is changed.
    func add(_ files: [StorageFile], _ folder: String, _ operation: Operation) throws

    func createFolder(_ path: String, _ operation: Operation) throws

    /// Deletes a file, or a folder with everything inside.
    func delete(_ entry: CardEntry, _ operation: Operation) throws

    /// Deletes everything on the card.
    func format(_ operation: Operation) throws

    /// Saves the complete card as an image file. Its ending tells for which program, see ``ImageCard/wantsEcc(_:)``.
    @discardableResult
    func saveImage(_ folder: StorageFolder, _ name: String, _ operation: Operation) throws -> StorageFile
}

extension MemoryCard {
    func info() throws -> CardInfo { try info(operation: Operation()) }

    func list(_ folder: String) throws -> [CardEntry] { try list(folder, operation: Operation()) }
}
