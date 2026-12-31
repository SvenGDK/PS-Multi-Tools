import Foundation

/// The files that packages need: "package-keys.bin" with the public keys, "license-key.bin" with the key of test licenses, and the library "right.sprx".
enum BuilderFiles {
    /// Reads one of these files by its name. They are resources of the app, which sets this at its start.
    static let load = Atomic<(String) throws -> [UInt8]> { throw FileNotFoundException($0) }

    private static let known = Atomic<[String: [UInt8]]>([:])

    static func read(_ name: String) throws -> [UInt8] {
        if let file = known.value[name] { return file }
        let file = try load.value(name)
        known.run { $0[name] = file }
        return file
    }
}
