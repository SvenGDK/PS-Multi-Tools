import XCTest
@testable import Core

/// The owner in archives of real firmware files. The tests of the desktop program and of the Android app read the same list.
final class TarFixerTests: XCTestCase {
    /// Real archives of the firmware versions 1.50 to 4.82. They stay as they are, and a replaced entry gets the owner that the rest of its archive has.
    func testKeepsTheOwnerThatTheFirmwareOfAnArchiveHas() throws {
        let folder = try temporaryFolder()
        let archives = try firmwareArchives()
        XCTAssertEqual(archives.count, 21)
        for (name, headers) in archives {
            let real = archiveOf(headers)
            let file = try folder.testFile("real.tar", real)
            XCTAssertEqual(try TarFixer.fix(file, Operation()), headers.map { $0.zeroTerminated(0, 100) })
            XCTAssertTrue(try file.readAll() == real, name)
            if headers.count == 1 { continue }
            for (user, id) in [("user", 1000), ("root", 0)] {
                let changed = try folder.testFile("changed.tar", archiveOf([withOwner(headers[0], user, id, user, id)] + Array(headers.dropFirst())))
                _ = try TarFixer.fix(changed, Operation())
                XCTAssertTrue(try changed.readAll() == real, "\(name) with an entry of \(user)")
            }
        }
    }

    /// An archive that no longer has an entry with the owner of its firmware gets the one of 3.55.
    func testGivesOtherArchivesTheOwnerOfFirmware355() throws {
        let folder = try temporaryFolder()
        let headers = try XCTUnwrap(firmwareArchives()["3.55 update_files.tar"])
        // Older programs wrote the rights 0644 (420) in the place of the user ID.
        for (user, userId, group, groupId) in [("user", 1000, "users", 1000), ("root", 0, "root", 0), ("make_pup2", 420, "psnes", 700), ("pup_tool", 420, "psnes", 700)] {
            let file = try folder.testFile("new.tar", archiveOf(headers.map { withOwner($0, user, userId, group, groupId) }))
            _ = try TarFixer.fix(file, Operation())
            XCTAssertTrue(try file.readAll() == archiveOf(headers), "\(user) \(userId)")
        }
    }

    /// The headers in each archive.
    private func firmwareArchives() throws -> [String: [[UInt8]]] {
        var archives: [String: [[UInt8]]] = [:]
        for parts in try FormatSamples.table("firmware-headers.txt") {
            var header = bytes(512)
            for (place, text) in zip([0, 0x64, 0x6C, 0x74, 0x7C, 0x88, 0x94, 0x9C, 0x109, 0x129, 0x149], parts.dropFirst()) { header.put(place, text.latin1) }
            header.put(0x94, (parts[7] + "\u{0} ").latin1)
            header.put(0x101, "ustar  ".latin1)
            header.put(0x151, parts[11].latin1)
            XCTAssertEqual(checksumOf(header), parts[7])
            archives[parts[0], default: []].append(header)
        }
        return archives
    }

    /// An archive with these headers. The files in it are empty space.
    private func archiveOf(_ headers: [[UInt8]]) -> [UInt8] {
        var data: [UInt8] = []
        for header in headers {
            let size = Int(header.zeroTerminated(0x7C, 12), radix: 8) ?? 0
            data += header + bytes((size + 511) / 512 * 512)
        }
        return data + bytes(1024)
    }

    /// The header with an owner as the tar programs of today write it.
    private func withOwner(_ source: [UInt8], _ user: String, _ userId: Int, _ group: String, _ groupId: Int) -> [UInt8] {
        var header = source
        header.put(0x101, bytes(0x58))
        header.put(0x6C, (octal(userId) + " \u{0}" + octal(groupId) + " \u{0}").latin1)
        header.put(0x101, ("ustar\u{0}00" + user).latin1)
        header.put(0x129, group.latin1)
        let sum = checksumOf(header)
        header.put(0x94, (sum + "\u{0} ").latin1)
        return header
    }

    private func checksumOf(_ header: [UInt8]) -> String { octal(header.indices.reduce(8 * 32) { (0x94..<0x9C).contains($1) ? $0 : $0 + Int(header[$1]) }) }

    private func octal(_ value: Int) -> String { String(value, radix: 8).padStart(6, "0") }
}
