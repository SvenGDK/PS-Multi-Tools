import XCTest
@testable import Core

final class Ps5ShortcutTests: XCTestCase {
    /// Notes the sizes that it is asked for and always gives the same picture.
    private final class Converter: PictureConverter {
        let picture: [UInt8]?
        var calls: [String] = []

        init(_ picture: [UInt8]? = nil) { self.picture = picture }

        func toPng(_ picture: [UInt8], _ width: Int, _ height: Int) throws -> [UInt8] {
            calls.append("\(width) x \(height)")
            // The pictures of most samples have the right form already.
            return try XCTUnwrap(self.picture, "The picture fits.")
        }
    }

    /// Numbers that are the same in every run.
    private struct Numbers: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            let z = (state ^ state >> 30) &* 0xBF58_476D_1CE4_E5B9
            return z ^ z >> 27
        }
    }

    override func setUp() { BuildData.useAppFiles() }

    func testPackagesAreTheSameAsThoseOfTheDesktopProgram() throws {
        let expected = Dictionary(uniqueKeysWithValues: try BuildData.groups("shortcuts-expected.txt").map { ($0.name, $0.lines) })
        let samples = try BuildData.groups("shortcuts.txt")
        XCTAssertEqual(samples.count, expected.count)
        var differences: [String] = []
        for (name, values) in samples {
            var lines: [String] = []
            let target = BuildData.MemoryFolder()
            do {
                let result = try read(values).build(target, name + ".pkg", Ps5PackageOptions(), Converter(), Operation(), BuildData.encrypt)
                lines += result.notes.map { "note " + $0 }
                lines.append("file \(result.file.size) \(BuildData.hash(try result.file.readAll()))")
            } catch let error as UserException {
                lines.append("error " + error.message)
                XCTAssertEqual(target.entries.count, 0)
            }
            differences += BuildData.compare(name, expected[name], lines)
        }
        XCTAssertEqual(differences.joined(separator: "\n"), "")
    }

    private func read(_ values: [String]) throws -> Ps5Shortcut {
        let shortcut = Ps5Shortcut()
        for value in values {
            let text = value.substringAfter(" ", "")
            let spec = text.components(separatedBy: " ")
            switch value.substringBefore(" ") {
            case "title": shortcut.title = text
            case "link":
                let isHomebrew = text.hasPrefix("homebrew ")
                shortcut.link = isHomebrew ? Ps5Shortcut.homebrewLink(text.removePrefix("homebrew ").substringBefore("|"), text.substringAfter("|")) : text
            case "media": shortcut.isMedia = true
            case "id": shortcut.contentId = text
            case "version": shortcut.version = text
            case "firmware": shortcut.requiredFirmware = try XCTUnwrap(Ps5Shortcut.parseFirmware(text))
            case "cache": shortcut.usesHttpCache = true
            case "turbo": shortcut.isTwinTurbo = true
            case "icon": shortcut.icon = SamplePng.make(spec[0], Int(spec[1])!)
            case "background": shortcut.background = SamplePng.make(spec[0], Int(spec[1])!)
            case "music": shortcut.music = BuildData.MemoryFile("music.at9", Samples.sound(Int(spec[0])!, Int(spec[1])!))
            default: XCTFail(value)
            }
        }
        return shortcut
    }

    func testTheConsoleAcceptsThePackage() throws {
        let shortcut = Ps5Shortcut()
        shortcut.title = "Web page"
        shortcut.link = "https://example.org"
        shortcut.contentId = Ps5Shortcut.newContentId()
        shortcut.icon = SamplePng.make("512:512:soft:2:8:0", 1)
        let result = try shortcut.build(BuildData.MemoryFolder(), "Web page.pkg", Converter(), Operation())
        XCTAssertEqual(result.notes, [])
        try use(Ps5Package.open(result.file)) { pack in
            let report = try Ps5PackageCheck.run(pack, shortcut.contentId, true, Operation())
            XCTAssertEqual(report.state, .right, report.summary)
            XCTAssertEqual(pack.title, "Web page")
            XCTAssertEqual(pack.contentId, shortcut.contentId)
            XCTAssertEqual(pack.param?.deeplinkUri, "https://example.org")
            XCTAssertEqual(try pack.readIcon(), shortcut.icon)
        }
        try use(Ps5Image.open(result.file, Ps5PackageOptions.defaultPasscode, Operation())) { image in
            XCTAssertEqual(image.files.map(\.path), ["manifest.json", "sce_sys/about/right.sprx", "sce_sys/keystone"])
        }
    }

    func testPicturesWithAnotherSizeOrFormatAreConverted() throws {
        let converted = SamplePng.make("8:8:soft:2:8:0", 1)
        func convert(_ icon: [UInt8]?, _ background: [UInt8]?) throws -> [String] {
            let converter = Converter(converted)
            let shortcut = Ps5Shortcut()
            shortcut.link = "https://example.org"
            shortcut.icon = icon
            shortcut.background = background
            let files = try shortcut.createFiles(converter, Operation())
            if icon != nil { XCTAssertEqual(try files.find("sce_sys/icon0.png")?.read(), converter.calls.isEmpty ? icon : converted) }
            return converter.calls
        }
        func png(_ width: Int, _ height: Int) -> [UInt8] { SamplePng.make("\(width):\(height):soft:2:8:0", 2) }
        // A small BMP file.
        func bmp(_ width: Int, _ height: Int) -> [UInt8] {
            var file = bytes(54 + width * height * 4)
            file.put(0, Array("BM".utf8))
            file[10] = 54
            file[14] = 40
            file[18] = UInt8(width)
            file[22] = UInt8(height)
            file[26] = 1
            file[28] = 32
            return file
        }
        XCTAssertEqual(try convert(png(64, 64), nil), ["512 x 512"])
        XCTAssertEqual(try convert(png(512, 511), nil), ["512 x 512"])
        XCTAssertEqual(try convert(png(512, 512), png(64, 36)), [])
        XCTAssertEqual(try convert(nil, png(64, 48)), ["3840 x 2160"])
        XCTAssertEqual(try convert(nil, bmp(64, 36)), ["64 x 36"])
        XCTAssertEqual(try convert(nil, bmp(64, 37)), ["3840 x 2160"])
    }

    func testTextsInsteadOfPicturesAndMusicAreRefused() {
        let text = Array("This is not a picture.".utf8)
        let shortcut = Ps5Shortcut()
        shortcut.link = "https://example.org"
        shortcut.icon = text
        userMessage { try shortcut.createFiles(Converter(), Operation()) }
        shortcut.icon = nil
        shortcut.music = BuildData.MemoryFile("music.at9", text)
        userMessage { try shortcut.createFiles(Converter(), Operation()) }
    }

    func testEveryNewContentIdIsAnotherOne() {
        let ids = (0..<200).map { _ in Ps5Shortcut.newContentId() }
        XCTAssertEqual(Set(ids).count, ids.count)
        let pattern = Pattern("IV9999-NPXS1[0-9]{4}_00-[A-Z0-9]{16}")
        for id in ids {
            XCTAssertNil(Ps5Shortcut.checkContentId(id))
            XCTAssertTrue(pattern.matches(id), id)
        }
        func newId(_ seed: UInt64) -> String {
            var numbers = Numbers(state: seed)
            return Ps5Shortcut.newContentId(random: &numbers)
        }
        XCTAssertNotEqual(newId(1), newId(2))
        XCTAssertEqual(newId(1), newId(1))
    }

    func testFirmwareVersionsAreReadInAllForms() {
        XCTAssertEqual(Ps5Shortcut.parseFirmware(" "), "0x0000000000000000")
        XCTAssertEqual(Ps5Shortcut.parseFirmware("9.00"), "0x0900000000000000")
        XCTAssertEqual(Ps5Shortcut.parseFirmware("12.40 "), "0x1240000000000000")
        XCTAssertEqual(Ps5Shortcut.parseFirmware("0x09a0"), "0x09A0000000000000")
        for wrong in ["9", "9.0", "9,00", "123.00", "0x", "0x12345678901234567", "new"] { XCTAssertNil(Ps5Shortcut.parseFirmware(wrong), wrong) }
    }

    func testLinksNeedASchemeAndNoBlanks() {
        for right in ["https://example.org", "pssettings:play?function=debug_settings", "psdlmgmt:show?tab", "a+b-c.d:x"] { XCTAssertNil(Ps5Shortcut.checkLink(right), right) }
        for wrong in ["", "example.org", "https://example.org/a b", "1a:b", "https:", " https://example.org"] { XCTAssertNotNil(Ps5Shortcut.checkLink(wrong), wrong) }
    }

    func testTheAddressOfWebsrvHasTheProgramItsArgumentsAndItsFolder() {
        XCTAssertEqual(
            Ps5Shortcut.homebrewLink("/data/homebrew/My App/a+b.elf", " -f  ä& "),
            "http://127.0.0.1:8080/hbldr?pipe=0&daemon=1&path=/data/homebrew/My%20App/a%2Bb.elf&args=/data/homebrew/My%20App/a%2Bb.elf+-f+%C3%A4%26&cwd=/data/homebrew/My%20App"
        )
        XCTAssertEqual(Ps5Shortcut.homebrewLink("/a.elf", ""), "http://127.0.0.1:8080/hbldr?pipe=0&daemon=1&path=/a.elf&args=/a.elf&cwd=/")
    }
}
