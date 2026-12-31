import XCTest
@testable import Core

final class DownloadResolverTests: XCTestCase {
    private var catalog: DownloadCatalog!
    private var expected: Json!

    override func setUpWithError() throws {
        catalog = try DownloadCatalog(downloads: Expected.text("downloads/downloads.json"))
        expected = try Expected.read("downloads/resolver.json")
    }

    private func textsOf(_ value: Json?) -> [String?]? { value?.list?.map(\.asText) }

    func testChoosesTheSameReleaseAsTheDesktopProgram() throws {
        let releases = try expected.at("releases")
        for step in try expected.at("chosen").items {
            let (name, pattern, finished) = (try step.at("name").string, try step.at("pattern").string, try step.at("finished").string)
            let found = DownloadResolver.choose(try JsonText.parse(releases.at(name).string), pattern, finished == "true")
            XCTAssertEqual(found.map { [$0.url, $0.version, $0.fileName, $0.sha256] }, textsOf(step["result"]), "\(name) \(pattern) \(finished)")
        }
        for label in try expected.at("labels").items.map(\.strings) { XCTAssertEqual(DownloadResolver.shortLabel(label[0]), label[1]) }
        for version in try expected.at("versions").items.map(\.strings) {
            XCTAssertEqual(DownloadResolver.versionOf(version[0], "2024-12-31T00:00:00Z"), version[1])
            XCTAssertEqual(DownloadResolver.versionOf(version[0], "2024"), version[2])
        }
    }

    func testFindsTheSameAddressesAsTheDesktopProgram() throws {
        let answers = try expected.at("answers")
        var name = ""
        // Releases are remembered over all steps, as in the desktop program.
        let resolver = DownloadResolver { url, _ in
            guard let answer = answers[name]?[url] else { throw HttpStatusException(500) }
            if answer.asText == "error" { throw HttpStatusException(403) }
            return answer.asText
        }
        for step in try expected.at("found").items {
            name = try step.at("name").string
            let entry = catalog.entries[Int(try step.at("entry").string)!]
            let server = try step.at("server").asText
            var found: [String?]
            do {
                let address = try resolver.resolve(entry, server)
                found = [address.url, address.titleOf(entry), address.fileName ?? entry.fileName, address.sha256]
            } catch let error as UserException {
                // The desktop program puts the title in front of the message.
                found = [entry.title + ": " + error.message]
            }
            let wanted: [String?]
            if let request = textsOf(step["request"]) { wanted = request } else { wanted = [try step.at("error").string] }
            XCTAssertEqual(found, wanted, "\(name) \(entry.title) \(server ?? "")")
        }
    }

    func testUsesTheFixedAddressWhenTheAnswerIsDamaged() throws {
        let entry = try XCTUnwrap(catalog.entries.first { $0.repo == "brad-lin/FreePSXBoot" })
        let fixed = ResolvedDownload(url: entry.url, version: entry.version, fileName: entry.fileName)
        for answer in ["", "{", "<html></html>", "{}", "[1,null,{}]", #"[{"assets":5}]"#, #"[{"assets":[5,{},{"name":"freepsxboot-3.zip"}]}]"#, nil] {
            XCTAssertEqual(try DownloadResolver { _, _ in answer }.resolve(entry, nil), fixed)
        }
        XCTAssertNil(try DownloadResolver { _, _ in "[]" }.latestRelease("a/b", "*"))
        userMessage { try DownloadResolver { _, _ in nil }.latestRelease("a/b", "*") }
    }

    func testRefusesDamagedListsOfSony() {
        let lists = [
            "", "<a", "<html></html>", "<!DOCTYPE a [<!ENTITY b SYSTEM \"file:///c:/windows/win.ini\">]><a>&b;</a>", "<list><system_pup label=\"1\" /></list>", "<list><version label=\"1\" /></list>",
            "<list><version label=\"1\"><image> </image></version></list>",
        ]
        for entry in catalog.entries where entry.isFirmwareFeed {
            for list in lists {
                XCTAssertEqual(
                    userMessage { try DownloadResolver { _, _ in list }.resolve(entry, nil) },
                    entry.url == "sony:ps3" ? "The update list of the PS3 has an unknown format." : "The update list has an unknown format."
                )
            }
        }
    }

    func testStopsWhenTheUserCancels() throws {
        let entry = try XCTUnwrap(catalog.entries.first { $0.repo != nil })
        let operation = Operation()
        let resolver = DownloadResolver { _, _ in
            operation.cancel()
            throw IOException("The connection is closed.")
        }
        assertThrows(CancellationException.self) { try resolver.resolve(entry, nil, operation: operation) }
    }
}
