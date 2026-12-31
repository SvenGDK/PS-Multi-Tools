import XCTest
@testable import Core

/// Small backups of all consoles. The desktop program has made the expected values with the same files.
enum SampleTree {
    /// Extracts an archive of the test files.
    static func extract(_ archive: String, _ target: DiskFolder) throws {
        let reader = try ZipReader(source: MemorySource(Expected.bytes(archive)))
        for item in reader.items {
            if item.isFolder {
                try FileManager.default.createDirectory(atPath: target.path + "/" + item.name, withIntermediateDirectories: true)
            } else {
                try put(target, item.name, reader.read(item))
            }
        }
    }

    /// Writes a file with all of its folders. The names stay exactly as they are.
    @discardableResult
    static func put(_ target: DiskFolder, _ path: String, _ data: [UInt8]) throws -> DiskFile {
        let file = target.path + "/" + path
        try FileManager.default.createDirectory(atPath: file.substringBeforeLast("/"), withIntermediateDirectories: true)
        try Data(data).write(to: URL(fileURLWithPath: file))
        return DiskFile(file)
    }

    /// One of the small packages that the tests for packages use.
    static func packageOf(_ name: String) throws -> [UInt8] { try Zlib.gunzip(Expected.bytes("packages/" + name + ".pkg.gz")) }

    static func infoOf(_ values: Json) throws -> BackupInfo {
        BackupInfo(
            console: ConsoleId.allCases[try values.at("Console").int], title: try values.at("Title").string, id: try values.at("Id").string,
            contentId: try values.at("ContentId").string, region: try values.at("Region").string, version: try values.at("Version").string,
            type: try values.at("Type").string, firmware: try values.at("Firmware").string, titleProblem: try values.at("TitleProblem").asText
        )
    }

    static func bytesOf(_ value: Json) throws -> [UInt8] { Array(try XCTUnwrap(Data(base64Encoded: value.string))) }

    /// The lists belong to the whole program, so a test must not leave its own ones.
    static func forgetTitles() {
        GameTitles.ps1 = GameTitles(text: "")
        GameTitles.ps2 = GameTitles(text: "")
    }

    static func useTitles(_ names: Json) throws {
        GameTitles.ps1 = GameTitles(text: try names.at("ps1").string)
        GameTitles.ps2 = GameTitles(text: GameTitles.decode(try bytesOf(names.at("ps2"))))
    }
}

extension DiskFolder {
    /// The folder or file at a path that does not have to exist.
    func folderAt(_ name: String) -> DiskFolder { name.isEmpty ? self : DiskFolder(path + "/" + name) }

    func diskFile(_ name: String) -> DiskFile { DiskFile(path + "/" + name) }
}
