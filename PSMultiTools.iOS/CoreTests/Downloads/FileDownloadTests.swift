import XCTest
@testable import Core

final class FileDownloadTests: XCTestCase {
    private var folder: DiskFolder!
    private let data = noise(700_000)
    private let download = FileDownload(accepted: nil, firstWait: 1, patience: 500)

    override func setUpWithError() throws { folder = try temporaryFolder() }

    private func names() throws -> [String] { try folder.list().map(\.name).sorted() }

    private func contentOf(_ name: String) throws -> [UInt8] { try XCTUnwrap(folder.fileAt(name)).readAll() }

    private func write(_ name: String, _ data: [UInt8]) throws { try Data(data).write(to: URL(fileURLWithPath: folder.path + "/" + name)) }

    /// Expects an error of the connection and returns it.
    @discardableResult
    private func failure<R>(file: StaticString = #filePath, line: UInt = #line, _ work: () throws -> R) -> IOException {
        do {
            _ = try work()
            XCTFail("An error was expected.", file: file, line: line)
        } catch let error as IOException {
            return error
        } catch {
            XCTFail("An error of the connection was expected, not \(error).", file: file, line: line)
        }
        return IOException()
    }

    func testDownloadsAFileAndShowsTheProgress() throws {
        let server = try FileServer { [data] in try $0.file(data) }
        defer { server.close() }
        let operation = Operation()
        let file = try download.download(server.address("/a.bin"), folder, "a.bin", operation, sha256: sha256(data).toHex().lowercased())
        XCTAssertEqual(file.name, "a.bin")
        XCTAssertEqual(try contentOf("a.bin"), data)
        XCTAssertEqual(try names(), ["a.bin"])
        XCTAssertEqual(operation.progress.value.fraction, 1)
        XCTAssertEqual(server.requests.count, 1)
        let headers = server.requests[0].headers
        XCTAssertEqual(headers["accept-encoding"], "identity")
        XCTAssertTrue(try XCTUnwrap(headers["user-agent"]).hasPrefix("PSMultiTools"))
        XCTAssertNil(headers["range"])
    }

    func testAsksForNameAndSize() throws {
        let server = try FileServer { [data] request in
            switch request.path {
            case "/with-name": try request.file(data, headers: ["Content-Disposition": "attachment; filename=\"a \\\"b\\\".zip\"; filename*=UTF-8''K%C3%A4se%20%5B1%5D.zip"])
            case "/plain": try request.file(data, headers: ["Content-Disposition": "attachment; filename=plain.zip"])
            case "/no-range%20(1).zip?x=/y": try request.head(200, ["Content-Length": 5])
            case "/no-size/": try request.head(200)
            default: try request.head(204)
            }
        }
        defer { server.close() }
        XCTAssertEqual(try download.probe(server.address("/with-name")), RemoteFile(url: server.address("/with-name"), fileName: "Käse [1].zip", size: 700_000, canResume: true))
        XCTAssertEqual(try download.probe(server.address("/plain")).fileName, "plain.zip")
        let address = server.address("/no-range (1).zip?x=/y")
        XCTAssertEqual(try download.probe(address), RemoteFile(url: address, fileName: "no-range (1).zip", size: 5, canResume: false))
        XCTAssertEqual(try download.probe(server.address("/no-size/")), RemoteFile(url: server.address("/no-size/"), fileName: "no-size", size: nil, canResume: false))
        XCTAssertEqual(try download.probe(server.address("")).fileName, "download")
    }

    func testContinuesAfterALostConnection() throws {
        let count = Atomic(0)
        let server = try FileServer { [data] in try $0.file(data, cutAfter: count.add(1) < 4 ? 150_000 : nil) }
        defer { server.close() }
        try download.download(server.address("/a.bin"), folder, "a.bin", Operation(), sha256: sha256(data).toHex())
        XCTAssertEqual(try contentOf("a.bin"), data)
        XCTAssertEqual(try names(), ["a.bin"])
        XCTAssertEqual(server.requests.map { $0.headers["range"] }, [nil, "bytes=150000-", "bytes=300000-", "bytes=450000-"])
        XCTAssertEqual(server.requests.map { $0.headers["if-range"] }, [nil, "\"1\"", "\"1\"", "\"1\""])
    }

    func testTheNextCallContinuesAFailedDownload() throws {
        let cut = Atomic<Int?>(100_000)
        let server = try FileServer { [data] in try $0.file(data, cutAfter: cut.value) }
        defer { server.close() }
        let url = server.address("/a.bin")
        XCTAssertEqual(failure { try download.download(url, folder, "a.bin", Operation()) }.message, "The connection ended before the file was complete.")
        XCTAssertEqual(server.requests.count, 5)
        XCTAssertEqual(try names(), ["a.bin.part", "a.bin.part.id"])
        XCTAssertEqual(try contentOf("a.bin.part"), Array(data[0..<500_000]))
        cut.value = nil
        try download.download(url, folder, "a.bin", Operation())
        XCTAssertEqual(server.requests.last?.headers["range"], "bytes=500000-")
        XCTAssertEqual(try contentOf("a.bin"), data)
        XCTAssertEqual(try names(), ["a.bin"])
    }

    func testStartsAgainWhenTheFileOnTheServerHasChanged() throws {
        let changed = noise(400_000, seed: 2)
        let isChanged = Atomic(false)
        let server = try FileServer { [data] in if isChanged.value { try $0.file(changed, tag: "\"2\"") } else { try $0.file(data, cutAfter: 60_000) } }
        defer { server.close() }
        failure { try download.download(server.address("/a.bin"), folder, "a.bin", Operation()) }
        isChanged.value = true
        try download.download(server.address("/a.bin"), folder, "a.bin", Operation())
        XCTAssertEqual(try contentOf("a.bin"), changed)
        XCTAssertEqual(server.requests.count, 6)
    }

    func testDoesNotMixVersionsWhenTheServerIgnoresTheMark() throws {
        let changed = noise(700_000, seed: 2)
        let isChanged = Atomic(false)
        // This server sends a part of the new file although the client asked for the old one.
        let server = try FileServer { [data] request in
            if !isChanged.value { return try request.file(data, cutAfter: 60_000) }
            let from = request.from ?? 0
            let range = request.from == nil ? nil : "bytes \(from)-\(changed.count - 1)/\(changed.count)"
            try request.head(range == nil ? 200 : 206, ["ETag": "\"2\"", "Content-Length": changed.count - from, "Content-Range": range])
            try request.output.write(changed, from, changed.count - from)
        }
        defer { server.close() }
        failure { try download.download(server.address("/a.bin"), folder, "a.bin", Operation()) }
        isChanged.value = true
        try download.download(server.address("/a.bin"), folder, "a.bin", Operation())
        XCTAssertEqual(try contentOf("a.bin"), changed)
    }

    func testStartsAgainWithoutAMarkOrWithOneOfAnotherAddress() throws {
        let server = try FileServer { [data] in try $0.file(data, tag: $0.path == "/tag" ? "\"1\"" : nil) }
        defer { server.close() }
        try write("a.bin.part", bytes(1000))
        try write("a.bin.part.id", "\(server.address("/other"))\n\"1\"\n".utf8Bytes)
        try download.download(server.address("/tag"), folder, "a.bin", Operation())
        XCTAssertEqual(try contentOf("a.bin"), data)
        try write("b.bin.part", bytes(900_000))
        try download.download(server.address("/b"), folder, "b.bin", Operation())
        XCTAssertEqual(try contentOf("b.bin"), data)
        for mark in ["", "\n\n", server.address("/c"), "\(server.address("/c"))\n", String(repeating: "x", count: 100_000)] {
            try write("c.bin.part", bytes(1000))
            try write("c.bin.part.id", mark.utf8Bytes)
            try download.download(server.address("/c"), folder, "c.bin", Operation())
            XCTAssertEqual(try contentOf("c.bin"), data)
        }
        XCTAssertTrue(server.requests.allSatisfy { $0.headers["range"] == nil })
        XCTAssertEqual(try names(), ["a.bin", "b.bin", "c.bin"])
    }

    func testFinishesAPartialFileThatIsCompleteAlready() throws {
        let server = try FileServer { [data] in try $0.file(data) }
        defer { server.close() }
        try write("a.bin.part", data)
        try write("a.bin.part.id", "\(server.address("/a"))\n\"1\"\n".utf8Bytes)
        try download.download(server.address("/a"), folder, "a.bin", Operation())
        XCTAssertEqual(try contentOf("a.bin"), data)
        XCTAssertEqual(server.requests.count, 1)
        // A partial file that is longer than the one on the server belongs to another version.
        try write("b.bin.part", bytes(800_000))
        try write("b.bin.part.id", "\(server.address("/b"))\n\"1\"\n".utf8Bytes)
        try download.download(server.address("/b"), folder, "b.bin", Operation())
        XCTAssertEqual(try contentOf("b.bin"), data)
        XCTAssertEqual(try names(), ["a.bin", "b.bin"])
    }

    func testNoticesAWrongSize() throws {
        let server = try FileServer { [data] in
            try $0.head(200, ["Content-Length": data.count + 10])
            try $0.output.write(data)
        }
        defer { server.close() }
        XCTAssertEqual(failure { try download.download(server.address("/a"), folder, "a.bin", Operation()) }.message, "The connection ended before the file was complete.")
        XCTAssertEqual(try names(), ["a.bin.part"])
        XCTAssertEqual(server.requests.count, 5)
    }

    func testAcceptsAFileWithoutSize() throws {
        let server = try FileServer { [data] in
            try $0.head(200)
            try $0.output.write(data)
        }
        defer { server.close() }
        let operation = Operation()
        try download.download(server.address("/a"), folder, "a.bin", operation)
        XCTAssertEqual(try contentOf("a.bin"), data)
        XCTAssertEqual(operation.progress.value.status, "684 KB")
    }

    func testDeletesAFileWithAWrongChecksum() throws {
        let server = try FileServer { [data] in try $0.file(data) }
        defer { server.close() }
        XCTAssertEqual(
            userMessage { try download.download(server.address("/a"), folder, "a.bin", Operation(), sha256: String(repeating: "0", count: 64)) },
            "The checksum of the downloaded file is wrong. The file was deleted. Try again."
        )
        XCTAssertEqual(try names(), [])
        // Values of another length are no SHA-256.
        try download.download(server.address("/a"), folder, "a.bin", Operation(), sha256: "0123")
        XCTAssertEqual(try names(), ["a.bin"])
    }

    func testFollowsRedirections() throws {
        let server = try FileServer { [data] request in
            switch request.path {
            case "/start": try request.head(302, ["Location": "/second?a=b%20c", "Content-Length": 0])
            case "/second?a=b%20c": try request.head(307, ["Location": "/files/a%5B1%5D.bin", "Content-Length": 0])
            case "/files/a%5B1%5D.bin": try request.file(data)
            default: try request.head(301, ["Location": request.path, "Content-Length": 0])
            }
        }
        defer { server.close() }
        let remote = try download.probe(server.address("/start"))
        XCTAssertEqual(remote.size, 700_000)
        // The name comes from the address in the list, because the last one is often only a number.
        XCTAssertEqual(remote.fileName, "start")
        try download.download(server.address("/start"), folder, "a.bin", Operation())
        XCTAssertEqual(try contentOf("a.bin"), data)
        try download.download(server.address("/files/a[1].bin"), folder, "b.bin", Operation())
        XCTAssertEqual(try contentOf("b.bin"), data)
        failure { try download.probe(server.address("/endless")) }
    }

    func testTellsWhyAServerRefusesAFile() throws {
        let status = Atomic(0)
        let server = try FileServer { if $0.from == nil { try $0.head(status.value, ["Content-Length": 0]) } else { try $0.head(status.value) } }
        defer { server.close() }
        func attempt(_ code: Int) -> (error: Error?, count: Int) {
            status.value = code
            server.requests = []
            do {
                try download.download(server.address("/a"), folder, "a.bin", Operation())
                return (nil, server.requests.count)
            } catch {
                return (error, server.requests.count)
            }
        }
        for code in [404, 410] {
            let (error, count) = attempt(code)
            XCTAssertEqual((error as? UserException)?.message, "The file is no longer available on the server.")
            XCTAssertEqual(count, 1)
        }
        for (code, requests) in [(400, 1), (403, 1), (500, 1), (429, 5), (502, 5), (503, 5), (504, 5)] {
            let (error, count) = attempt(code)
            XCTAssertEqual((error as? HttpStatusException)?.status, code)
            XCTAssertEqual(count, requests, "\(code)")
        }
        XCTAssertEqual(try names(), [], "An empty file is of no use for the next try.")
        userMessage { try download.download("ftp://localhost/a", folder, "a.bin", Operation()) }
        userMessage { try download.probe("no address") }
    }

    func testEndsWhenTheServerSendsNothingMore() throws {
        let end = CountDown()
        let server = try FileServer { [data] in
            try $0.head(200, ["Content-Length": data.count])
            try $0.output.write(data, 0, 1000)
            end.wait()
        }
        defer {
            end.countDown()
            server.close()
        }
        let start = uptime
        let error = failure { try FileDownload(accepted: nil, firstWait: 1, patience: 100).download(server.address("/a"), folder, "a.bin", Operation()) }
        XCTAssertEqual(error.message, "The server stopped sending data.")
        XCTAssertLessThan(uptime - start, 3000)
    }

    func testACancelledDownloadLeavesNothingBehind() throws {
        let operation = Operation()
        let server = try FileServer { request in
            try request.head(200, ["Content-Length": 100_000_000, "ETag": "\"1\""])
            for _ in 0..<500 {
                try request.output.write(bytes(10_000))
                Thread.sleep(forTimeInterval: 0.01)
            }
        }
        defer { server.close() }
        startThread("Test") {
            while operation.progress.value.done < 100_000 { Thread.sleep(forTimeInterval: 0.005) }
            operation.cancel()
        }
        assertThrows(CancellationException.self) { try FileDownload().download(server.address("/a"), folder, "a.bin", operation) }
        XCTAssertEqual(try names(), [])
    }

    func testReplacesAnExistingFileAtTheEndAndNeverAFolder() throws {
        let server = try FileServer { [data] in if $0.path == "/a" { try $0.file(data) } else { try $0.head(403) } }
        defer { server.close() }
        try write("A.bin", "old".utf8Bytes)
        failure { try download.download(server.address("/no"), folder, "a.bin", Operation()) }
        XCTAssertEqual(try contentOf("A.bin").text(), "old")
        try download.download(server.address("/a"), folder, "a.bin", Operation())
        XCTAssertEqual(try contentOf("a.bin"), data)
        XCTAssertEqual(try names().count, 1)
        try folder.folder("b.bin").write("content", "keep".utf8Bytes)
        userMessage { try download.download(server.address("/a"), folder, "b.bin", Operation()) }
        XCTAssertEqual(try contentOf("b.bin/content").text(), "keep")
        // A name from a server never leaves the folder.
        XCTAssertEqual(try download.download(server.address("/a"), folder, "../c/bin", Operation()).name, "..-c-bin")
    }

    func testDoesNotStartWhenTheAppCannotReplaceTheFile() throws {
        let server = try FileServer { [data] in try $0.file(data) }
        defer { server.close() }
        try write("a.bin", "other app".utf8Bytes)
        chmod(folder.path + "/a.bin", 0o444)
        userMessage { try download.download(server.address("/a.bin"), folder, "a.bin", Operation()) }
        XCTAssertEqual(try contentOf("a.bin").text(), "other app")
        XCTAssertEqual(try names(), ["a.bin"])
        XCTAssertEqual(server.requests.count, 0)
    }

    func testLeavesThePartialFileOfAnEarlierInstallationAlone() throws {
        let server = try FileServer { [data] in try $0.file(data) }
        defer { server.close() }
        try write("a.bin.part", "earlier".utf8Bytes)
        chmod(folder.path + "/a.bin.part", 0o444)
        try download.download(server.address("/a.bin"), folder, "a.bin", Operation())
        XCTAssertEqual(try contentOf("a.bin.part").text(), "earlier")
        XCTAssertEqual(try contentOf("a.bin"), data)
        XCTAssertEqual(try names(), ["a.bin", "a.bin.part"])
    }

    func testReadsTheNamesThatServersSend() {
        let names: [(String?, String?)] = [
            (nil, nil), ("inline", nil), ("attachment; filename=a.zip", "a.zip"), ("attachment;filename=\"a;b.zip\";size=5", "a;b.zip"), ("attachment; FileName = \"a\\\\b.zip\"", "a\\b.zip"),
            ("attachment; filename=\"\"", nil), ("attachment; filename*=UTF-8''a%20%E3%82%B2.zip", "a ゲ.zip"), ("attachment; filename*=ISO-8859-1''a%E4.zip; filename=b.zip", "b.zip"),
            ("attachment; filename*=utf-8'en'c.zip; filename=\"d.zip\"", "c.zip"),
        ]
        for (header, name) in names { XCTAssertEqual(ContentDisposition.nameIn(header), name, header ?? "nil") }
    }
}
