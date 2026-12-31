import Foundation

/// Files of the app that the tools for discs need.
enum DiscFiles {
    /// Reads a file by its name, for example "esr-dvd-video.bin". The app sets where its files are.
    static let load = Atomic<(String) throws -> [UInt8]> { _ in throw FileNotFoundException() }
}
