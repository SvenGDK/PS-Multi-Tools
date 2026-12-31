import Foundation

/// Shows the package check the files in the image of a fake-signed package.
final class Ps5ProgramReader: Ps5ImageContent {
    /// The image of a fake-signed package has no encryption, so any passcode opens it.
    private static let noPasscode = String(repeating: "0", count: PackageKeys.passcodeLength)

    private let image: Ps5Image
    let paths: [String]

    private init(_ image: Ps5Image) {
        self.image = image
        paths = image.files.map(\.path)
    }

    func readStart(_ path: String, _ count: Int) throws -> [UInt8] { try image.readStart(path, count) }

    func close() { image.close() }

    static func open(_ file: StorageFile, _ operation: Operation, neighbours: StorageFolder? = nil) throws -> Ps5ProgramReader {
        Ps5ProgramReader(try Ps5Image.open(file, noPasscode, operation, neighbours: neighbours))
    }
}
