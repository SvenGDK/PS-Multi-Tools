import Foundation
@testable import Core

/// Programs with generated content: ELF files, and signed ones in the forms of several tools. The C# program that made the expected values has the same function.
enum SamplePrograms {
    private static let load = 1
    private static let dynamic = 2
    private static let moduleData = 0x6100_0000
    private static let relro = 0x6100_0010
    private static let comment = 0x6FFF_FF00
    private static let version = 0x6FFF_FF01

    /// - Parameter spec: "elf:kind:size" or "self:kind of the ELF file:form:size".
    static func make(_ spec: String, _ seed: Int) throws -> [UInt8] {
        let parts = spec.components(separatedBy: ":")
        return parts[0] == "elf" ? elf(parts[1], Int(parts[2])!, seed) : try signed(elf(parts[1], Int(parts[3])!, seed), parts[2], seed)
    }

    private static func elf(_ kind: String, _ size: Int, _ seed: Int) -> [UInt8] {
        let (type, system, abi, machine): (Int, UInt8, UInt8, Int)
        switch kind {
        case "prx": (type, system, abi, machine) = (0xFE18, 9, 2, 0x3E)
        case "stub": (type, system, abi, machine) = (0xFE0C, 9, 3, 0x3E)
        case "homebrew": (type, system, abi, machine) = (3, 0, 0, 0x3E)
        case "plain": (type, system, abi, machine) = (0, 3, 1, 0)
        case "gpu": (type, system, abi, machine) = (2, 0x64, 0, 0xE0)
        case "arm": (type, system, abi, machine) = (2, 0, 0, 0xB7)
        case "object": (type, system, abi, machine) = (1, 0, 0, 0x3E)
        default: (type, system, abi, machine) = (0xFE10, 9, 2, 0x3E)
        }
        let isSimple = kind == "homebrew" || kind == "plain"
        var segments: [(type: Int, data: [UInt8])] = []
        if kind == "many" {
            for i in 0..<700 { segments.append((load, Samples.random(16, i * 16))) }
        } else {
            segments.append((load, Samples.text(size * 5 / 8, seed)))
            segments.append((relro, Samples.records(size / 16, seed)))
            segments.append((dynamic, Samples.random(0x200, 800)))
            segments.append((load, Samples.records(size / 4, seed + 1)))
            if !isSimple { segments.append((moduleData, Samples.random(0x101, 1600))) }
            segments.append((load, []))
            if !isSimple && kind != "noversion" {
                segments.append((comment, Samples.text(0x33, 4)))
                segments.append((version, record("libSceSample", 0x0500_0000_0000_0000 + seed) + record("libc", 0x0403_0000_0000_0000)))
            }
        }
        var table = bytes(64 + segments.count * 56)
        table.put(0, Array("\u{7F}ELF".utf8))
        table[4] = kind == "bits" ? 1 : 2
        table[5] = kind == "big" ? 2 : 1
        table[6] = 1
        table[7] = system
        table[8] = abi
        table.putU16le(0x10, type)
        table.putU16le(0x12, machine)
        table.putI32le(0x14, 1)
        table.putI64le(0x18, 0x1230)
        table.putI64le(0x20, kind == "place" ? 0x80 : 0x40)
        table.putU16le(0x34, 64)
        table.putU16le(0x36, kind == "headers" ? 0x20 : 0x38)
        table.putU16le(0x38, kind == "count" ? 0xFFFF : segments.count)
        var file = table
        var versionStart = 0
        for (i, (segment, data)) in segments.enumerated() {
            // Large segments start at a page. The small ones at the end follow directly.
            if data.count >= 0x1000 && kind != "many" { file += bytes(-file.count & 0xFFF) }
            let row = 64 + i * 56
            table.putI32le(row, segment)
            table.putI32le(row + 4, segment == load ? 5 : 4)
            for place in [0x08, 0x10, 0x18] { table.putI64le(row + place, file.count) }
            table.putI64le(row + 0x20, kind == "none" ? 0 : data.count)
            table.putI64le(row + 0x28, data.count + 0x100)
            table.putI64le(row + 0x30, 0x4000)
            if segment == version { versionStart = file.count }
            file += data
        }
        if kind == "homebrew" { file += Samples.text(100, 9) }
        file.put(0, table)
        switch kind {
        case "cut": return file.part(0, file.count * 3 / 5)
        case "cutversion": return file.part(0, versionStart + 5)
        case "short": return file.part(0, 100)
        default: return file
        }
    }

    private static func record(_ name: String, _ version: Int) -> [UInt8] {
        var data = bytes(5 + name.utf8.count + 1 + 16)
        data.putU16le(2, data.count - 4)
        data[4] = 8
        data.put(5, Array((name + ":").utf8))
        data.putI64be(data.count - 16, version)
        data.putI64be(data.count - 8, version)
        return data
    }

    private static func signed(_ elf: [UInt8], _ form: String, _ seed: Int) throws -> [UInt8] {
        if ["right", "older", "type", "ps4"].contains(form) {
            var signed = try SignedProgram.sign(MemorySource(elf), nil, Operation()).open(MemorySource(elf)).readAll()
            if form == "older" { signed.put(0, [0x4F, 0x15, 0x3D, 0x1D]) }
            if form == "type" { signed[0x0B] = 0 }
            if form == "ps4" { signed[0x20 + signed.u16le(0x18) * 0x20 + 8] = 0 }
            return signed
        }

        // The form of another tool: less metadata, and places at multiples of 16 KB.
        let headers = 64 + elf.u16le(0x38) * 56
        var segments: [(number: Int, data: [UInt8])] = []
        var versionData: [UInt8] = []
        for i in 0..<elf.u16le(0x38) {
            let row = 64 + i * 56
            let data = elf.part(elf.i64le(row + 0x08), elf.i64le(row + 0x20))
            if data.isEmpty { continue }
            switch elf.u32le(row) {
            case version: versionData = data
            case load, moduleData, relro, comment: segments.append((i, data))
            default: break
            }
        }
        let entries = segments.count * 2
        let elfStart = 0x20 + entries * 0x20
        let extended = (elfStart + headers + 15) & ~15
        let headerSize = extended + 0x40 + 0x30
        let metaSize = entries * 0x50 + 0x200
        var start = bytes(headerSize + metaSize)
        start.put(0, [0x4F, 0x15, 0x3D, 0x1D, 0, 1, 1, 0x12, 1, 1, 0, 0])
        start.putU16le(0x0C, form == "header" ? 0xFFFF : headerSize)
        start.putU16le(0x0E, metaSize)
        start.putU16le(0x18, form == "table" ? 0xFFFF : entries)
        start.putU16le(0x1A, 0x22)
        var file = start
        func addEntry(_ number: Int, _ flags: Int, _ size: Int) {
            let row = 0x20 + number * 0x20
            start.putI64le(row, flags)
            start.putI64le(row + 8, file.count)
            start.putI64le(row + 16, size)
            start.putI64le(row + 24, size)
        }
        for (i, (number, data)) in segments.enumerated() {
            file += bytes(-file.count & 0x3FFF)
            addEntry(i * 2, (i * 2 + 1) << 20 | 0x10004, 0x20)
            file += Samples.random(0x20, 240)
            addEntry(i * 2 + 1, number << 20 | 0x2804 | (form == "encrypted" ? 2 : form == "packed" ? 8 : 0), data.count)
            file += data
        }
        start.putI64le(0x10, file.count)
        if form == "aligned" { file += bytes(-file.count & 15) }
        if form != "noversion" { file += versionData }
        if form == "garbage" { file += bytes(7) }
        start.put(elfStart, elf, count: headers)
        let authorities = ["rights": 0x4800_0000_0000_0010, "zero": 0, "library": 0x3100_0000_0000_0002]
        start.putI64le(extended, authorities[form] ?? 0x3100_0000_0000_0001)
        start.putI64le(extended + 8, form == "retail" ? 8 : 1)
        start.putI64le(extended + 0x10, 0x0100_0000_0000_0000)
        start.putI64le(extended + 0x18, 0x0403_0000_0000_0000 + seed)
        start.put(extended + 0x20, Samples.random(0x20, 320))
        if form == "rights" {
            let rights = headerSize + (entries + 1) * 0x50
            start.putI64le(rights, 0x88)
            start.put(rights + 8, Samples.random(0x88, 4000))
        }
        file.put(0, start)
        if form == "noelf" { file[elfStart] = 0 }
        return form == "cut" ? file.part(0, file.count * 3 / 5) : file
    }
}
