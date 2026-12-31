import XCTest
@testable import Core

/// The files of a disc backup and of split packages.
enum SplitSamples {
    /// Files by their names, in their order.
    typealias Files = [(name: String, data: [UInt8])]

    /// End of the container. The data behind it is not on a disc.
    static let discSize = 0xF0000
    private static let first = 0x50000
    private static let second = 0xD0000

    static func disc() throws -> Files {
        let package = try TestData.read("ps5.pkg")
        return [
            ("app.json", try TestData.read("app.json")), ("app.crc", try TestData.read("app.crc")),
            ("app_0.pkg", package.part(0, first)), ("app_1.pkg", package.part(first, second - first)), ("app_sc.pkg", package.part(second, discSize - second)),
        ]
    }

    /// One package of the PS5 (x) and one of the PS4 (y).
    static func packages() throws -> Files {
        let ps5 = try TestData.read("ps5.pkg")
        let ps4 = try TestData.read("ps4.pkg")
        return [
            ("x_0.pkg", ps5.part(0, first)), ("x_1.pkg", ps5.part(first, second - first)), ("x_sc.pkg", ps5.part(second, discSize - second)),
            ("y_0.pkg", ps4.part(0, 0x1000)), ("y_1.pkg", ps4.part(0x1000, 0x1000)),
        ]
    }

    static func find(_ files: Files, _ name: String) throws -> [UInt8] { try XCTUnwrap(files.first { $0.name == name }, name).data }

    /// The files in memory.
    static func inMemory(_ files: Files) -> [MemoryFile] { files.map { MemoryFile($0.name, $0.data) } }

    /// Runs commands with a semicolon in between: "delete FILE", "copy FROM TO", "change FILE CHANGES" as in ``TestData/change(_:_:)`` and "text FILE OLD NEW".
    static func change(_ files: inout Files, _ commands: String) throws {
        func put(_ name: String, _ data: [UInt8]) {
            if let index = files.firstIndex(where: { $0.name == name }) { files[index].data = data } else { files.append((name, data)) }
        }
        for command in commands.components(separatedBy: ";") where !command.isEmpty {
            let words = command.components(separatedBy: " ")
            let file = words[1]
            switch words[0] {
            case "delete": files.removeAll { $0.name == file }
            case "copy": put(words[2], try find(files, file))
            case "change": put(file, try TestData.change(find(files, file), words[2]))
            default:
                let text = try find(files, file).text()
                XCTAssertTrue(words[2].isEmpty || text.contains(words[2]), command)
                put(file, (words[2].isEmpty ? words[3] : text.replacingOccurrences(of: words[2], with: words[3])).utf8Bytes)
            }
        }
    }
}
