import Foundation

/// The programs that this app sends to the consoles: ps4-installer.bin and ps5-receiver.elf. They are resources of the app, which sets the function that reads
/// them. It gets the name of the file.
enum InstallFiles {
    static let load = Atomic<(String) throws -> [UInt8]> { _ in throw FileNotFoundException() }
}
