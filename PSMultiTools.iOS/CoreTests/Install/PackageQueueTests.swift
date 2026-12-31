import XCTest
@testable import Core

final class PackageQueueTests: XCTestCase {
    private static let id = "UP0000-CUSA00001_00-GAME000000000000"
    private static let otherId = "UP0000-CUSA00002_00-GAME000000000000"

    private func content(_ title: String, size: Int = 2_000_000, order: Int = 0, contentId: String = id, hasFile: Bool = true) -> SendPackage {
        SendPackage(
            title: title, fileName: "\(title).pkg", key: title, size: size, contentId: contentId, order: order,
            address: hasFile ? nil : "http://example.invalid/\(title).pkg", open: hasFile ? { MemorySource(Self.data(title, size)) } : nil)
    }

    private static func data(_ title: String, _ size: Int) -> [UInt8] {
        let first = title.utf8.reduce(0) { $0 * 31 + Int($1) }
        return (0..<size).map { UInt8(truncatingIfNeeded: $0 * 7 + first) }
    }

    private func waitUntil(_ condition: () -> Bool) {
        let end = uptime + 20_000
        while !condition() && uptime < end { Thread.sleep(forTimeInterval: 0.02) }
        XCTAssertTrue(condition(), "Nothing happened in time.")
    }

    /// A PS4 with the Remote Package Installer that really loads the packages.
    private final class Ps4: @unchecked Sendable {
        let loaded = Atomic<[Int: [UInt8]]>([:])
        let order = Atomic<[String]>([])
        let calls = Atomic<[String]>([])
        private let tasks = Atomic(0)
        private let stopAfter: Int
        private(set) var server: TestHttpServer!

        var installer: FoundInstaller { FoundInstaller(kind: .remoteInstaller, port: server.port) }

        init(stopAfter: Int = .max) throws {
            self.stopAfter = stopAfter
            server = try TestHttpServer { [unowned self] request in
                calls.run { $0.append(request.path) }
                switch request.path {
                case "/api/install":
                    let url = JsonText.objectOf(request.text)?.list("packages").first?.asText ?? ""
                    let id = tasks.add(1)
                    order.run { $0.append(url) }
                    startThread("PS4") { quietly { try self.load(id, url) } }
                    return TestAnswer(status: 200, text: "{ \"status\": \"success\", \"task_id\": \(id), \"title\": \"x\" }")
                case "/api/get_task_progress":
                    let done = hex(loaded.value[tasks.value]?.count ?? 0)
                    let state = "\"bits\": 0x0, \"error\": 0, \"length_total\": 0x1E8480, \"transferred_total\": 0x\(done), \"rest_sec_total\": 1"
                    return TestAnswer(status: 200, text: "{ \"status\": \"success\", \(state) }")
                default: return TestAnswer(status: 200, text: "{ \"status\": \"success\" }")
                }
            }
        }

        private func load(_ id: Int, _ url: String) throws {
            let address = URL(string: url)!
            func ask(_ method: String, _ range: String?) throws -> HttpAnswer {
                try ConsoleHttp.send(address.host!, address.port!, method, address.path, Operation(), headers: range.map { ["Range": $0] } ?? [:]).requireSuccess()
            }
            let size = Int(try ask("HEAD", nil).headers["content-length"]!)!
            var data: [UInt8] = []
            while data.count < min(size, stopAfter) {
                data += try ask("GET", "bytes=\(data.count)-\(min(size, data.count + 700_000) - 1)").body
                loaded.run { $0[id] = data }
            }
        }
    }

    func testSendsTheGameBeforeItsUpdateAndAddOn() throws {
        let console = try Ps4()
        defer { console.server.close() }
        let queue = PackageQueue()
        queue.add([content("Add-on", order: 2), content("Other", contentId: Self.otherId), content("Game"), content("Update", order: 1)])
        XCTAssertEqual(queue.items.value.map(\.content.title), ["Game", "Update", "Add-on", "Other"])
        XCTAssertTrue(queue.add([content("Game")]).isEmpty)
        let operation = Operation()
        startThread("Test") {
            // The queue is done, only the server waits for late requests.
            self.waitUntil { queue.items.value.allSatisfy { $0.progress.value.state == .done } }
            operation.cancel()
        }
        XCTAssertEqual(try queue.run("127.0.0.1", console.installer, "127.0.0.1", 0, operation), Set(queue.items.value))
        XCTAssertEqual(console.order.value.count, 4)
        XCTAssertTrue(console.loaded.value[1] == Self.data("Game", 2_000_000))
        XCTAssertTrue(console.loaded.value[4] == Self.data("Other", 2_000_000))
        XCTAssertTrue(queue.items.value.allSatisfy { $0.progress.value.fraction == 1 })
        queue.clearFinished()
        XCTAssertTrue(queue.items.value.isEmpty)
    }

    func testCancelsAPackageOnTheConsoleAndGoesOn() throws {
        let console = try Ps4(stopAfter: 700_000)
        defer { console.server.close() }
        let queue = PackageQueue()
        let items = queue.add([content("One"), content("Two", contentId: Self.otherId)])
        let (first, second) = (items[0], items[1])
        let operation = Operation()
        startThread("Test") {
            self.waitUntil { first.progress.value.loaded > 0 }
            XCTAssertTrue(first.canPause)
            quietly { try queue.pause(first, Operation()) }
            XCTAssertEqual(first.progress.value.state, .paused)
            quietly { try queue.resume(first, Operation()) }
            XCTAssertEqual(first.progress.value.state, .loading)
            queue.remove(first)
            self.waitUntil { second.progress.value.loaded > 0 }
            operation.cancel()
        }
        assertThrows(CancellationException.self) { try queue.run("127.0.0.1", console.installer, "127.0.0.1", 0, operation) }
        XCTAssertEqual(first.progress.value.state, .cancelled)
        XCTAssertEqual(second.progress.value.state, .cancelled)
        XCTAssertFalse(first.canPause)
        XCTAssertEqual(console.calls.value.filter { $0.contains("pause") || $0.contains("resume") }, ["/api/pause_task", "/api/resume_task"])
        XCTAssertEqual(console.calls.value.filter { $0 == "/api/unregister_task" }.count, 2)
        queue.retry(first)
        XCTAssertEqual(queue.items.value, [first, second])
        XCTAssertEqual(first.progress.value.state, .waiting)
    }

    func testCancelsAPackageBeforeTheInstallerHasAnswered() throws {
        let hasAsked = CountDown()
        let isOver = CountDown()
        let server = try TestHttpServer { request in
            if request.text.contains("One") {
                hasAsked.countDown()
                _ = isOver.wait(milliseconds: 20_000)
            }
            return TestAnswer(status: 200, text: "SUCCESS: ok")
        }
        defer { server.close() }
        let queue = PackageQueue()
        let items = queue.add([content("One", hasFile: false), content("Two", order: 1, hasFile: false)])
        startThread("Test") {
            hasAsked.wait()
            queue.remove(items[0])
        }
        let start = uptime
        let handled = try queue.run("127.0.0.1", FoundInstaller(kind: .etaHen2, port: server.port), "127.0.0.1", 0, Operation())
        let time = uptime - start
        isOver.countDown()
        XCTAssertEqual(handled, Set(items))
        XCTAssertEqual(items[0].progress.value.state, .cancelled)
        XCTAssertEqual(items[1].progress.value.state, .done)
        XCTAssertLessThan(time, 10_000)
    }

    func testStopsWhenTheInstallerIsNotRunning() throws {
        let closed = try TcpServer(port: 0).port
        let queue = PackageQueue()
        let items = queue.add([content("One"), content("Two", order: 1)])
        userMessage { try queue.run("127.0.0.1", FoundInstaller(kind: .etaHen2, port: closed), "127.0.0.1", 0, Operation()) }
        XCTAssertEqual(items[0].progress.value.state, .failed)
        XCTAssertFalse(items[0].progress.value.message.isEmpty)
        XCTAssertEqual(items[1].progress.value.state, .waiting)
    }

    func testARefusedPackageDoesNotStopTheOthers() throws {
        let server = try TestHttpServer { TestAnswer(status: 200, text: $0.text.contains("Bad") ? "ERROR" : "SUCCESS: ok") }
        defer { server.close() }
        let queue = PackageQueue()
        let items = queue.add([content("Bad", hasFile: false), content("Good", order: 1, hasFile: false)])
        try queue.run("127.0.0.1", FoundInstaller(kind: .etaHen2, port: server.port), "127.0.0.1", 0, Operation())
        XCTAssertEqual(items[0].progress.value.state, .failed)
        XCTAssertEqual(items[1].progress.value.state, .done)
        XCTAssertTrue(try XCTUnwrap(server.requests.last).text.contains("example.invalid/Good.pkg"))
    }

    /// A console that has everything can read parts of a package again, so the web server stays until nothing was asked for some time.
    func testTheServerStaysForLateRequests() throws {
        let address = Atomic("")
        let server = try TestHttpServer { request in
            let place = request.text.substringAfter("name=\"url\"\r\n\r\n").substringBefore("\r\n")
            address.value = place
            startThread("PS5") { _ = try? Web.bytes(place) }
            return TestAnswer(status: 200, text: "SUCCESS: ok")
        }
        defer { server.close() }
        let queue = PackageQueue()
        let item = queue.add([content("One")])[0]
        let operation = Operation()
        let late = Atomic<Int?>(nil)
        startThread("Test") {
            self.waitUntil { item.progress.value.state == .done && operation.progress.value.status.hasPrefix("The console has loaded everything.") }
            // iOS can have closed the port, which the app cannot see.
            queue.restartIfNeeded()
            late.value = (try? Web.bytes(address.value))?.count
            operation.cancel()
        }
        XCTAssertEqual(try queue.run("127.0.0.1", FoundInstaller(kind: .etaHen2, port: server.port), "127.0.0.1", 0, operation), [item])
        XCTAssertEqual(late.value, 2_000_000)
        XCTAssertThrowsError(try Web.bytes(address.value))
        // Without a transfer there is nothing to do.
        queue.restartIfNeeded()
    }

    /// The web server waits a moment at the end. What the user adds or tries again in this time has its turn, too.
    func testSendsPackagesThatArriveWhileTheServerWaits() throws {
        let asked = Atomic<[String]>([])
        let server = try TestHttpServer { request in
            let place = request.text.substringAfter("name=\"url\"\r\n\r\n").substringBefore("\r\n")
            let count = asked.run {
                $0.append(place)
                return $0.count
            }
            // The first package only works with the second try.
            if count == 1 { return TestAnswer(status: 200, text: "ERROR") }
            startThread("PS5") { _ = try? Web.bytes(place) }
            return TestAnswer(status: 200, text: "SUCCESS: ok")
        }
        defer { server.close() }
        let queue = PackageQueue()
        let items = queue.add([content("One"), content("Two", order: 1)])
        let operation = Operation()
        let isWaiting = { operation.progress.value.status.hasPrefix("The console has loaded everything.") }
        startThread("Test") {
            self.waitUntil { isWaiting() && items[1].progress.value.state == .done }
            XCTAssertEqual(items[0].progress.value.state, .failed)
            queue.retry(items[0])
            self.waitUntil { isWaiting() && items[0].progress.value.state == .done }
            let third = queue.add([self.content("Three", order: 2)])[0]
            self.waitUntil { isWaiting() && third.progress.value.state == .done }
            // The console has everything, so "Stop" only ends the wait. It also ends the turn of packages that come later.
            operation.cancel()
            queue.add([self.content("Four", order: 3)])
        }
        let handled = try queue.run("127.0.0.1", FoundInstaller(kind: .etaHen2, port: server.port), "127.0.0.1", 0, operation)
        waitUntil { queue.items.value.count == 4 }
        XCTAssertEqual(queue.items.value.map(\.progress.value.state), [.done, .done, .done, .waiting])
        XCTAssertEqual(handled, Set(queue.items.value.prefix(3)))
        XCTAssertEqual(asked.value.count, 4)
    }

    func testTheUserCanChangeTheOrder() {
        let queue = PackageQueue()
        let items = queue.add(["a", "b", "c"].enumerated().map { content($1, order: $0) })
        let (a, b, c) = (items[0], items[1], items[2])
        queue.move(c, false)
        XCTAssertEqual(queue.items.value, [a, c, b])
        queue.move(a, false)
        queue.move(a, true)
        XCTAssertEqual(queue.items.value, [c, a, b])
        queue.remove(a)
        XCTAssertEqual(queue.items.value, [c, b])
    }

    func testDescribesTheProgress() {
        XCTAssertEqual(SendProgress(loaded: 1 << 30, total: 4 << 30, speed: 40 * 1_048_576, secondsLeft: 80).describe(), "1.00 GB of 4.00 GB, 40.0 MB/s, 1 min 20 s left")
        XCTAssertEqual(SendProgress(loaded: 1536, speed: 100).describe(), "1.50 KB")
        XCTAssertNil(SendProgress().fraction)
    }
}
