import Foundation
@testable import Core

/// The programs for the consoles from the folder of the repository, or from the one with the other files for the tests.
enum InstallSamples {
    private static let folder: String = {
        let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../PSMultiTools.Core/Data/Install").standardized.path
        return FileManager.default.fileExists(atPath: repository) ? repository : Expected.folder + "/../agents/install"
    }()

    static func read(_ name: String) throws -> [UInt8] { try DiskFile(folder + "/" + name).readAll() }

    /// Where the address of this device stands in the program for the PS4.
    static let place = ((try? read("ps4-installer.bin")) ?? []).indexOf([UInt8](repeating: 0xB4, count: 6))
}
