import XCTest
@testable import Core

final class PbpFileTests: XCTestCase {
    private func sample() throws -> [UInt8] { try TestData.read("EBOOT.PBP") }

    private func open(_ data: [UInt8]? = nil) throws -> PbpFile { try PbpFile.open(MemorySource(data ?? sample()), "EBOOT.PBP") }

    /// The parts of the sample. The empty ones are nil.
    private func parts() throws -> [StorageFile?] { try use(open()) { file in try PbpFile.names.map { name in try file.read(name).map { MemoryFile(name, $0) } } } }

    /// The sample with another start of its last part.
    private func sampleWith(_ start: String) throws -> [UInt8] {
        var data = try sample()
        data.put(864, start.utf8Bytes)
        return data
    }

    func testBuildsTheSameFileFromItsParts() throws {
        let operation = Operation()
        let target = try temporaryFolder()
        let written = try PbpFile.pack(parts(), target, "NEW.PBP", operation)
        XCTAssertEqual("NEW.PBP", written.name)
        XCTAssertEqual(try sample(), try TestData.content(target, "NEW.PBP"))
        XCTAssertEqual(1, operation.progress.value.fraction)

        // An empty file is the same as a missing part.
        let empty = try PbpFile.pack((0..<8).map { _ in MemoryFile("empty", []) }, target, "EMPTY.PBP", Operation())
        try use(PbpFile.open(empty)) { file in
            XCTAssertEqual(40, file.size)
            XCTAssertTrue(file.sections.allSatisfy { $0.isEmpty && $0.offset == 40 })
            XCTAssertEqual(PbpContent.none, try file.content())
            XCTAssertEqual("", try file.discId())
            XCTAssertEqual([], try file.extract(target, Operation()))
        }
    }

    func testExtractsThePartsThatHaveContent() throws {
        let target = try temporaryFolder()
        let written = try use(open()) { try $0.extract(target, Operation()) }
        XCTAssertEqual(["PARAM.SFO", "ICON0.PNG", "PIC1.PNG", "SND0.AT3", "DATA.PSP", "DATA.PSAR"], written.map(\.name))
        XCTAssertEqual(written.map(\.name).sorted(), try target.list().map(\.name).sorted())
        XCTAssertEqual(TestData.noise(16, 123), try TestData.content(target, "DATA.PSP"))
        XCTAssertEqual(TestData.noise(15, 50), try TestData.content(target, "SND0.AT3"))
        for section in written { XCTAssertEqual(section.size, try TestData.content(target, section.name).count) }
    }

    func testReadsPartsAndTheirFirstBytes() throws {
        try use(open()) { file in
            XCTAssertEqual(0x10000, file.version)
            XCTAssertEqual("NPUMDIMG".utf8Bytes, try file.readStart("data.psar", 8))
            XCTAssertEqual(300, try file.readStart("DATA.PSAR", 5000).count)
            XCTAssertNil(try file.read("DATA.PSAR", maxSize: 299))
            XCTAssertNil(try file.read("ICON1.PMF"))
            XCTAssertEqual(PbpContent.pspDisc, try file.content())
            XCTAssertEqual("PSP disc image", try file.content().label)
        }
    }

    func testKnowsTheContentOfTheLastPart() throws {
        func content(_ start: String) throws -> PbpContent { try use(open(sampleWith(start))) { try $0.content() } }
        XCTAssertEqual(.ps1Disc, try content("PSISOIMG"))
        XCTAssertEqual(.ps1Discs, try content("PSTITLEIMG"))
        XCTAssertEqual(.firmware, try content("PSAR0000"))
        XCTAssertEqual(.other, try content("OTHER000"))
        // Without an image of a disc the ID comes from the parameters.
        try use(open(sampleWith("PSISOIMG"))) { XCTAssertEqual(try $0.readSfo()?.text("DISC_ID"), try $0.discId()) }
    }

    func testFindsDamageAndWrongFiles() throws {
        let sample = try sample()
        XCTAssertEqual("EBOOT.PBP is not a PBP file.", userMessage { try open(bytes(100)) })
        XCTAssertEqual("EBOOT.PBP is not a PBP file.", userMessage { try open(sample.part(0, 39)) })
        XCTAssertEqual("EBOOT.PBP is damaged or incomplete: DATA.PSP lies outside of the file.", userMessage { try open(sample.part(0, 860)) })
        XCTAssertEqual("EBOOT.PBP is damaged or incomplete: PARAM.SFO lies outside of the file.", userMessage { try open(TestData.change(sample, "8=27")) })
        let source = CountedSource([])
        assertThrows(UserException.self) { try PbpFile.open(source, "x") }
        XCTAssertTrue(source.isClosed)
    }

    func testChecksFilesBeforePacking() throws {
        func check(_ part: String, _ content: String) throws -> String? { try PbpFile.checkPart(part, MemoryFile("file", content.latin1)) }
        for part in PbpFile.names { XCTAssertEqual("This file is empty.", try check(part, "")) }
        for (part, right, text) in [
            ("PARAM.SFO", "\0PSF", "This is not a PARAM.SFO file."), ("ICON0.PNG", "\u{89}PNG", "This is not a PNG picture."),
            ("PIC1.PNG", "\u{89}PNG", "This is not a PNG picture."), ("ICON1.PMF", "PSMF", "This is not a PMF video."),
            ("SND0.AT3", "RIFF", "This is not an ATRAC3 sound file."), ("DATA.PSP", "~PSP", "This is not a PSP program. It has to start with ~PSP or ELF."),
            ("DATA.PSP", "\u{7F}ELF", "This is not a PSP program. It has to start with ~PSP or ELF."),
        ] {
            XCTAssertNil(try check(part, right + "more"), part)
            XCTAssertEqual(text, try check(part, "other"))
        }
        XCTAssertNil(try check("DATA.PSAR", "x"))
    }

    func testLeavesNoPartialFileBehind() throws {
        let target = try temporaryFolder()
        let operation = Operation()
        operation.cancel()
        assertThrows(CancellationException.self) { try PbpFile.pack(parts(), target, "NEW.PBP", operation) }
        assertThrows(CancellationException.self) { try use(open()) { try $0.extract(target, operation) } }
        XCTAssertEqual([], try target.list().map(\.name))

        // The offsets are 32-bit numbers.
        let large = MemoryFile("large", [], size: 5 << 30)
        let message = userMessage { try PbpFile.pack((0..<8).map { $0 == 6 ? large : nil }, target, "NEW.PBP", Operation()) }
        XCTAssertEqual("The files are too large for a PBP file. All parts before DATA.PSAR together must be smaller than 4 GB.", message)
    }
}
