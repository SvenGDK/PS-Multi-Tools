import Foundation

/// Versions a program is made for.
struct Ps5Sdk: Hashable {
    /// Main version, for example 7 for 7.xx.
    let firmware: Int
    /// SDK of the PS5 as it is stored in programs.
    let ps5: Int
    /// The matching SDK of the PS4, which is stored next to it.
    let ps4: Int

    /// "7.xx"
    var label: String { "\(firmware).xx" }

    /// "PS5 SDK 07000038, PS4 SDK 10590001"
    var detail: String { "PS5 SDK \(Self.hex(ps5)), PS4 SDK \(Self.hex(ps4))" }

    /// The first SDK of each main version.
    static let all: [Ps5Sdk] = [
        Ps5Sdk(firmware: 1, ps5: 0x0100_0050, ps4: 0x0759_0001), Ps5Sdk(firmware: 2, ps5: 0x0200_0009, ps4: 0x0805_0001),
        Ps5Sdk(firmware: 3, ps5: 0x0300_0027, ps4: 0x0854_0001), Ps5Sdk(firmware: 4, ps5: 0x0400_0031, ps4: 0x0904_0001),
        Ps5Sdk(firmware: 5, ps5: 0x0500_0033, ps4: 0x0959_0001), Ps5Sdk(firmware: 6, ps5: 0x0600_0038, ps4: 0x1009_0001),
        Ps5Sdk(firmware: 7, ps5: 0x0700_0038, ps4: 0x1059_0001), Ps5Sdk(firmware: 8, ps5: 0x0800_0041, ps4: 0x1109_0001),
        Ps5Sdk(firmware: 9, ps5: 0x0900_0040, ps4: 0x1159_0001), Ps5Sdk(firmware: 10, ps5: 0x1000_0040, ps4: 0x1209_0001),
    ]

    /// The version most games are changed for.
    static let `default` = all.first { $0.firmware == 7 }!

    static func hex(_ value: Int) -> String { String(value, radix: 16, uppercase: true).padStart(8, "0") }
}

/// Result for one program.
enum Ps5SdkChange {
    /// The versions were changed.
    case changed
    /// The program has the wanted versions already.
    case same
    /// The program does not store a version.
    case noVersion
}

/// What was done with a program, and the versions that it had before.
struct Ps5SdkResult {
    let change: Ps5SdkChange
    var oldPs5 = 0
    var oldPs4 = 0
}

/// Changes the SDK versions in decrypted programs and libraries, so an older firmware accepts them.
enum Ps5SdkPatch {
    private static let programSegment = 0x6100_0001
    private static let librarySegment = 0x6100_0002
    private static let programMark = 0x4942_524F
    private static let libraryMark = 0x3C13_F4BF
    private static let headerSize = 0x40
    private static let segmentSize = 0x38

    /// Changes a program in place. Only the two numbers are written.
    static func apply(_ program: StorageFile, _ target: Ps5Sdk) throws -> Ps5SdkResult {
        // Programs that stay as they are are only read, so their time does not change.
        let found = try use(program.open()) { source in try findVersions(source, program.name).map { (place: $0, values: try source.readAt($0, 8)) } }
        guard let (place, old) = found else { return Ps5SdkResult(change: .noVersion) }
        var values = old
        let ps4 = values.u32le(0)
        let ps5 = values.u32le(4)
        if ps5 == target.ps5 && ps4 == target.ps4 { return Ps5SdkResult(change: .same, oldPs5: ps5, oldPs4: ps4) }
        values.putI32le(0, target.ps4)
        values.putI32le(4, target.ps5)
        try use(program.edit()) { try $0.write(place, values) }
        return Ps5SdkResult(change: .changed, oldPs5: ps5, oldPs4: ps4)
    }

    /// Position of the PS4 version, the PS5 version follows. Nil when the program has none.
    private static func findVersions(_ file: RandomSource, _ name: String) throws -> Int? {
        let header = try file.readUpTo(0, headerSize)
        if header.count < headerSize { return nil }
        let table = header.i64le(0x20)
        let count = header.u16le(0x38)
        if table <= 0 || table > file.size - count * segmentSize { throw FormatException(t("{0} is damaged. Its list of segments is outside of the file.", name)) }
        let segments = try file.readAt(table, count * segmentSize)
        for at in stride(from: 0, to: segments.count, by: segmentSize) {
            let type = segments.u32le(at)
            if type != programSegment && type != librarySegment { continue }
            let offset = segments.i64le(at + 8)
            if offset < 0 || offset > file.size - 4 { throw FormatException(t("{0} is damaged. Its parameters are outside of the file.", name)) }
            let values = try file.readUpTo(offset, 0x18)
            let size = values.u32le(0)
            // Some libraries have an empty structure.
            if size == 0 && type == librarySegment { return nil }
            if size < 0x18 || values.count < 0x18 { throw FormatException(t("{0} has parameters of an unknown size (0x{1}).", name, String(size, radix: 16, uppercase: true))) }
            let mark = values.u32le(8)
            if mark != (type == programSegment ? programMark : libraryMark) { throw FormatException(t("{0} has unknown parameters (0x{1}).", name, Ps5Sdk.hex(mark))) }
            return offset + 0x10
        }
        return nil
    }
}
