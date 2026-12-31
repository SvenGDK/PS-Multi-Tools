import Foundation

/// A file on a web server that is read in parts, so a package can be opened without downloading it. The server has to support ranges.
/// Reading on from the last position uses the same connection. Several threads can read at different places.
final class HttpSource: RandomSource, @unchecked Sendable {
    private final class Part {
        let answer: WebAnswer
        let stream: ByteInput
        var position: Int

        init(_ answer: WebAnswer, _ position: Int) {
            self.answer = answer
            self.position = position
            stream = answer.stream()
        }
    }

    private static let attempts = 4
    private static let mostIdle = 4

    let url: String
    let size: Int
    private let tag: String?
    private let idle = Atomic<[Part]>([])
    /// Lasts as long as the file is open. Its end also ends the reads that wait.
    private let life = Operation()

    private init(_ url: String, _ size: Int, _ tag: String?) {
        self.url = url
        self.size = size
        self.tag = tag
    }

    deinit { close() }

    /// File name of the address, "" when it has none.
    var name: String { Self.nameOf(url) }

    func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        if position >= size { return -1 }
        if count == 0 { return 0 }
        var attempt = 1
        while true {
            var part: Part?
            do {
                let current = try take(position) ?? open(position)
                part = current
                let read = try life.watch(current.answer) { _ in try current.stream.read(buffer, min(count, size - position)) }
                if read < 0 { throw IOException("The server ended the connection.") }
                current.position += read
                give(current)
                return read
            } catch is CancellationException {
                throw IOException("The file is closed.")
            } catch let error as IOException {
                part?.answer.close()
                attempt += 1
                if attempt > Self.attempts { throw error }
                quietly { try life.sleep(300 * attempt) }
            }
        }
    }

    func close() {
        life.cancel()
        let open = idle.run { parts in
            defer { parts = [] }
            return parts
        }
        open.forEach { $0.answer.close() }
    }

    private func take(_ position: Int) -> Part? { idle.run { parts in parts.firstIndex { $0.position == position }.map { parts.remove(at: $0) } } }

    private func give(_ part: Part) {
        let old = idle.run { parts in
            parts.append(part)
            return life.isCancelled || parts.count > Self.mostIdle ? parts.removeFirst() : nil
        }
        old?.answer.close()
    }

    private func open(_ position: Int) throws -> Part {
        let answer = try Web.open(url, operation: life) {
            $0.setValue("bytes=\(position)-", forHTTPHeaderField: "Range")
            if let tag { $0.setValue(tag, forHTTPHeaderField: "If-Range") }
        }
        if answer.status != 206 {
            answer.close()
            if (200...299).contains(answer.status) { throw UserException(t("The file on the server has changed. Start again.")) }
            throw HttpStatusException(answer.status)
        }
        return Part(answer, position)
    }

    /// Checks the address and reads the size of the file.
    static func open(_ url: String) throws -> HttpSource {
        if !Web.isAddress(url) { throw UserException(t("The address has to start with http:// or https://.")) }
        let address = url.trim()
        let answer = try Web.open(address) { $0.setValue("bytes=0-0", forHTTPHeaderField: "Range") }
        defer { answer.close() }
        if answer.status == 404 { throw UserException(t("Nothing found at {0}.", address)) }
        if !(200...299).contains(answer.status) { throw HttpStatusException(answer.status) }
        guard answer.status == 206, let size = answer.header("Content-Range").flatMap({ HttpHead.sizeOf($0.substringAfter("/")) }) else {
            throw UserException(t("The server cannot send a part of a file. Download the package first."))
        }
        // A weak mark is no proof that the bytes are the same.
        return HttpSource(answer.url, size, answer.header("ETag").flatMap { $0.hasPrefix("\"") ? $0 : nil } ?? answer.header("Last-Modified"))
    }

    static func nameOf(_ url: String) -> String {
        let path = url.substringBefore("#").substringBefore("?").substringAfter("://")
        return path.contains("/") ? WebAddress.decode(path.substringAfterLast("/")) : ""
    }
}
