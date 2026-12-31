import XCTest
@testable import Core

/// Signs and renews programs with random damage. The expected checksums stand for everything that the Android app makes of the same programs.
final class SignedProgramTests: XCTestCase {
    func testDamagedProgramsGiveTheExpectedResults() throws {
        let specs = [
            "elf:app:3000", "elf:prx:2000", "elf:homebrew:2000", "elf:plain:2000", "self:app:right:3000", "self:app:older:3000", "self:prx:usual:2000", "self:app:rights:2000",
            "self:app:aligned:2000", "self:app:garbage:2000",
        ]
        let expected = [
            "4f9315326dbfc81f", "969124a8c2438775", "5f6892bd88493adc", "484754118b3d53f4", "40f64bdeb1f691a6",
            "be8434007e4f5495", "dd8a7f55b83070c0", "49e04a125621eb28", "35d2756a90757b20", "b5885601981c7bd5",
        ]
        var random = JavaRandom(5)
        for (hundred, checksum) in expected.enumerated() {
            var lines: [String] = []
            for round in (hundred * 100)..<(hundred * 100 + 100) {
                var data = try SamplePrograms.make(specs[round % specs.count], round % 7)
                if round % 10 < 3 { data = data.part(0, random.nextInt(data.count + 1)) }
                if !data.isEmpty {
                    for _ in 0..<random.nextInt(6) {
                        let end = min(data.count, random.nextInt(3) == 0 ? data.count : 0x300)
                        let at = random.nextInt(end)
                        data[at] = random.nextInt(3) == 0 ? 0xFF : UInt8(random.nextInt(256))
                    }
                }
                lines.append(describe(data, round % 3 == 0 ? nil : SignedProgram.createVersion("näme \(round)", 0x0500_0000_0000_0000 + round)))
            }
            XCTAssertEqual(String(BuildData.hash(lines.joined(separator: "\n").utf8Bytes).prefix(16)), checksum, "Programs from \(hundred * 100) on")
        }
    }

    /// The version of the SDK, the signed program, the renewed program, and what the first bytes tell.
    private func describe(_ data: [UInt8], _ version: [UInt8]?) -> String {
        let source = MemorySource(data)
        func shown(_ program: SignedProgram?) throws -> String {
            guard let program else { return "null" }
            return "\(program.size) " + BuildData.hash(try program.open(source).readAll()).prefix(16)
        }
        let kind = Ps5Programs.inspect("a.prx", data)
        let marks = [SignedProgram.hasPackageForm(data), SignedProgram.isElf(data), SignedProgram.isSigned(data), SignedProgram.isModule(data), SignedProgram.isGraphicsProgram(data)]
        return [
            result { try SignedProgram.findSdkVersion(source).map { String($0) } ?? "null" },
            result { try shown(SignedProgram.sign(source, version, Operation())) },
            result { try shown(SignedProgram.renew(source, version, Operation())) },
            marks.map(String.init).joined(separator: " "),
            "\(kind.kind)".capitalizedFirst + " \(kind.authorityId) \(kind.canStart)",
        ].joined(separator: "|")
    }

    private func result(_ work: () throws -> String) -> String {
        do {
            return try work()
        } catch let error as UserException {
            return "error: " + error.message
        } catch {
            return error is EOFException ? "end of file" : "unexpected: \(error)"
        }
    }

    func testAProgramCanBeReadFromEveryPlace() throws {
        let elf = try SamplePrograms.make("elf:app:9000", 1)
        let signed = try SignedProgram.sign(MemorySource(elf), nil, Operation())
        let program = signed.open(MemorySource(elf))
        let whole = try program.readAll()
        XCTAssertEqual(whole.count, signed.size)
        for position in stride(from: 0, to: whole.count, by: 97) { XCTAssertEqual(try program.readUpTo(position, 1000), Array(whole[position...].prefix(1000)), "\(position)") }
        var behind = bytes(1)
        XCTAssertEqual(try program.read(signed.size, &behind), -1)
        // A finished program stays as it is.
        XCTAssertNil(try SignedProgram.renew(MemorySource(whole), nil, Operation()))
    }
}
