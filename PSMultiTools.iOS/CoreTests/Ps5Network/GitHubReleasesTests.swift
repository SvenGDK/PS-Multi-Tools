import XCTest
@testable import Core

final class GitHubReleasesTests: XCTestCase {
    func testKeepsTheNewestPayloadOfAReleasePage() throws {
        let temporary = try temporaryFolder()
        let payload = (0..<50_000).map { UInt8(truncatingIfNeeded: $0 * 7) }
        let checksum = Atomic(sha256(payload).toHex().lowercased())
        let pages = Atomic<[String]>([])
        let server = try TestHttpServer { $0.path == "/tool-1.4.elf" ? TestHttpServer.file($0, payload) : TestAnswer(status: 404, text: "") }
        defer { server.close() }
        let port = server.port
        func releases() -> GitHubReleases {
            GitHubReleases(resolver: DownloadResolver { address, _ in
                pages.run { $0.append(address) }
                let assets = "[{\"name\":\"notes.txt\",\"browser_download_url\":\"http://127.0.0.1:1/\"},"
                    + "{\"name\":\"tool-1.4.elf\",\"browser_download_url\":\"http://127.0.0.1:\(port)/tool-1.4.elf\",\"digest\":\"sha256:\(checksum.value)\"}]"
                return "[{\"tag_name\":\"v1.4\",\"prerelease\":false,\"published_at\":\"2026-01-02T03:04:05Z\",\"assets\":\(assets)}]"
            })
        }

        let store = PayloadStore(root: try temporary.folder("store"), source: releases())
        let file = try store.get("owner/tool", "tool-*.elf", Operation())
        XCTAssertTrue(try file.readAll() == payload)
        XCTAssertEqual(pages.value.count, 1)
        XCTAssertTrue(pages.value[0].hasPrefix("https://api.github.com/repos/owner/tool/releases"))
        XCTAssertEqual(server.requests.filter { $0.path == "/tool-1.4.elf" && $0.method == "GET" }.count, 1)
        XCTAssertEqual(try releases().find("owner/tool", "tool-*.elf", Operation())?.version, "1.4")
        XCTAssertNil(try releases().find("owner/tool", "other-*.elf", Operation()))

        // A download that does not fit to the checksum of the page is refused.
        checksum.value = String(repeating: "0", count: 64)
        let other = PayloadStore(root: try temporary.folder("other"), source: releases())
        userMessage { try other.get("owner/tool", "tool-*.elf", Operation()) }
    }
}
