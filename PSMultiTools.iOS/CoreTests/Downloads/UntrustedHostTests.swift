import XCTest
@testable import Core

final class UntrustedHostTests: XCTestCase {
    private let data = (0..<300_000).map { UInt8(truncatingIfNeeded: $0) }

    private func loads(_ url: String, _ host: UntrustedHost?, file: StaticString = #filePath, line: UInt = #line) throws -> Bool {
        let folder = try temporaryFolder()
        do {
            let file = try FileDownload(accepted: host).download(url, folder, "a.bin", Operation())
            XCTAssertEqual(try file.readAll(), data)
            return true
        } catch let error as IOException {
            XCTAssertTrue(UntrustedHost.isCertificateProblem(error), "\(error), \(String(describing: error.cause))", file: file, line: line)
            return false
        }
    }

    func testAcceptsOneServerAfterTheQuestion() throws {
        let certificate = TestCertificate("localhost")
        let server = try FileServer(certificate) { [data] in try $0.file(data) }
        defer { server.close() }
        let url = server.address("/a.bin")
        XCTAssertFalse(try loads(url, nil))
        let host = try XCTUnwrap(UntrustedHost.find(url))
        XCTAssertEqual(host.host, "localhost")
        XCTAssertEqual(host.fingerprint.replacingOccurrences(of: ":", with: ""), sha256(certificate.encoded).toHex())
        XCTAssertTrue(Pattern("[0-9A-F]{2}(:[0-9A-F]{2}){31}").matches(host.fingerprint))
        XCTAssertEqual(server.requests.count, 0, "Nothing was sent before the user has agreed.")
        XCTAssertTrue(try loads(url, host))
        XCTAssertEqual(try FileDownload(accepted: host).probe(url).size, 300_000)
        // The agreement is only good for requests that use it.
        XCTAssertFalse(try loads(url, nil))
        assertThrows(IOException.self) { try Web.text(url) }
    }

    func testAcceptsAWrongNameAndAnOldCertificate() throws {
        for certificate in [TestCertificate("example.invalid"), TestCertificate("localhost", days: -20 ... -10)] {
            let server = try FileServer(certificate) { [data] in try $0.file(data) }
            defer { server.close() }
            XCTAssertFalse(try loads(server.address("/"), nil))
            XCTAssertTrue(try loads(server.address("/"), UntrustedHost.find(server.address("/"))))
        }
    }

    func testRefusesAnotherKeyAndAnotherServer() throws {
        let keys = TestCertificate.newKeys()
        func server(_ keys: SecKey) throws -> FileServer { try FileServer(TestCertificate("localhost", keys: keys)) { [data] in try $0.file(data) } }
        let first = try server(keys)
        let host = try XCTUnwrap(UntrustedHost.find(first.address("/")))
        first.close()
        let same = try server(keys)
        XCTAssertTrue(try loads(same.address("/"), host), "A new certificate with the same key is fine.")
        XCTAssertFalse(try loads(same.address("/", "127.0.0.1"), host))
        same.close()
        let other = try server(TestCertificate.newKeys())
        XCTAssertFalse(try loads(other.address("/"), host))
        XCTAssertEqual(other.requests.count, 0)
        other.close()
    }

    func testChecksEveryServerOfARedirection() throws {
        let certificate = TestCertificate("localhost")
        let second = try FileServer(certificate) { [data] in try $0.file(data) }
        defer { second.close() }
        let first = try FileServer(certificate) { try $0.head(302, ["Location": second.address("/a", "127.0.0.1"), "Content-Length": 0]) }
        defer { first.close() }
        let host = try XCTUnwrap(UntrustedHost.find(first.address("/")))
        XCTAssertEqual(host.host, "localhost")
        XCTAssertFalse(try loads(first.address("/"), host))
        XCTAssertEqual(second.requests.count, 0)
        // The problem is behind a redirection from a server without encryption.
        let plain = try FileServer { try $0.head(302, ["Location": second.address("/a", "127.0.0.1"), "Content-Length": 0]) }
        defer { plain.close() }
        let other = try XCTUnwrap(UntrustedHost.find(plain.address("/")))
        XCTAssertEqual(other.host, "127.0.0.1")
        XCTAssertTrue(try loads(plain.address("/"), other))
    }

    func testNeverLeavesTheEncryptedForm() throws {
        let plain = try FileServer { [data] in try $0.file(data) }
        defer { plain.close() }
        let server = try FileServer(TestCertificate("localhost")) { try $0.head(302, ["Location": plain.address("/a"), "Content-Length": 0]) }
        defer { server.close() }
        let host = try XCTUnwrap(UntrustedHost.find(server.address("/")))
        do {
            try Web.open(server.address("/"), client: host.client).close()
            XCTFail("The redirection leads to an address without encryption.")
        } catch let error as IOException {
            XCTAssertEqual(error.message, "The server leads to an address without encryption.")
        }
        XCTAssertEqual(plain.requests.count, 0)
    }

    func testFindsNoProblemOnOtherServers() throws {
        let server = try FileServer { [data] in try $0.file(data) }
        defer { server.close() }
        XCTAssertNil(try UntrustedHost.find(server.address("/")))
        // This server does not speak the encrypted form at all.
        do {
            _ = try UntrustedHost.find(server.address("/").replacingOccurrences(of: "http:", with: "https:"))
            XCTFail("An error was expected.")
        } catch let error as IOException {
            XCTAssertFalse(UntrustedHost.isCertificateProblem(error), "\(error)")
        }
    }
}
