import Foundation

/// What a server says about a file before the transfer.
struct RemoteFile: Hashable {
    let url: String
    let fileName: String
    /// Nil when the server does not tell it.
    let size: Int?
    let canResume: Bool
}

/// Trouble with the server. The transfer can go on after a temporary one.
private struct ConnectionProblem: Error {
    let error: IOException
    var isTemporary = true
}

/// Downloads one file, continues partial downloads and checks the size and an optional SHA-256 value.
final class FileDownload {
    private static let mostAttempts = 5
    private static let block = 1 << 18

    private let accepted: UntrustedHost?
    private let firstWait: Int
    private let patience: Int

    /// - Parameter accepted: A server with an unknown certificate that the user has accepted.
    convenience init(accepted: UntrustedHost? = nil) { self.init(accepted: accepted, firstWait: 1000, patience: 45_000) }

    /// - Parameters:
    ///   - firstWait: Pause after the first lost connection in milliseconds. It doubles every time.
    ///   - patience: Longest pause between two pieces of the file in milliseconds.
    init(accepted: UntrustedHost?, firstWait: Int, patience: Int) {
        self.accepted = accepted
        self.firstWait = firstWait
        self.patience = patience
    }

    /// Asks the server for name and size.
    func probe(_ url: String, operation: Operation = Operation()) throws -> RemoteFile {
        do {
            // A request for the first byte also works on servers that refuse HEAD, and tells whether a transfer can be continued.
            let answer = try request(url, operation, 25_000) { $0.setValue("bytes=0-0", forHTTPHeaderField: "Range") }
            defer { answer.close() }
            let size = ContentRange.of(answer)?.total ?? (answer.status == 200 && answer.length >= 0 ? answer.length : nil)
            return RemoteFile(url: url, fileName: Self.nameOf(answer, url), size: size, canResume: answer.status == 206)
        } catch let problem as ConnectionProblem {
            throw problem.error
        }
    }

    /// Transfers the file into a folder. An existing file with this name is replaced at the end. While it runs, the data is in "name.part".
    /// After a failure the next call continues there, as long as the server still offers the same file. A cancelled download leaves nothing behind.
    /// - Parameter sha256: The expected value, nil when it is not known.
    @discardableResult
    func download(_ url: String, _ folder: StorageFolder, _ name: String, _ operation: Operation, sha256: String? = nil) throws -> StorageFile {
        let fileName = FileNames.clean(name, fallback: "download")
        let part = try PartialFile(folder, fileName, url)
        do {
            var attempt = 0
            while true {
                do {
                    try transfer(url, folder, part, operation)
                    break
                } catch let problem as ConnectionProblem {
                    try operation.throwIfCancelled()
                    if !problem.isTemporary || attempt == Self.mostAttempts - 1 { throw problem.error }
                    try operation.sleep(firstWait << attempt)
                    attempt += 1
                }
            }
            if let sha256, sha256.count == 64, try !use(part.open(), { try sha256Of($0, fileName, operation) }).equalsIgnoreCase(sha256) {
                part.discard()
                throw UserException(t("The checksum of the downloaded file is wrong. The file was deleted. Try again."))
            }
        } catch {
            // Without any data there is nothing to continue.
            if error is CancellationException || (try? use(part.open()) { $0.size }) == 0 { part.discard() }
            throw error
        }
        return try part.finish()
    }

    private func transfer(_ url: String, _ folder: StorageFolder, _ part: PartialFile, _ operation: Operation) throws {
        let target = try part.open()
        defer { target.close() }
        let known = part.version
        let have = known == nil ? 0 : target.size
        let answer = try request(url, operation, patience, isRangeErrorFine: have > 0) {
            guard have > 0 else { return }
            $0.setValue("bytes=\(have)-", forHTTPHeaderField: "Range")
            // With this header the server sends the whole file when it has changed.
            $0.setValue(known, forHTTPHeaderField: "If-Range")
        }
        try operation.guarded(answer) { answer in
            let range = ContentRange.of(answer)
            // The partial file is complete already.
            if answer.status == 416 && range?.total == have { return }
            let version = Self.versionOf(answer)
            let isResumed = have > 0 && answer.status == 206 && range?.from == have && (version == nil || version == known)
            if !isResumed && (answer.status == 416 || (answer.status == 206 && range?.from != 0)) {
                part.forgetVersion()
                throw ConnectionProblem(error: IOException(t("The partial download no longer matches the file on the server.")))
            }
            let start = isResumed ? have : 0
            if !isResumed {
                try target.truncate(0)
                try part.rememberVersion(version)
            }
            let total = answer.length >= 0 ? start + answer.length : nil
            if let total { try folder.requireSpace(total - start) }
            let done = try copy(answer.stream(), target, start, total, operation)
            if let total, done != total { throw ConnectionProblem(error: IOException(t("The connection ended before the file was complete."))) }
        }
    }

    private func copy(_ stream: ByteInput, _ target: RandomTarget, _ start: Int, _ total: Int?, _ operation: Operation) throws -> Int {
        let progress = try DownloadProgress(operation, start, total)
        var buffer = bytes(Self.block)
        var position = start
        var filled = 0
        do {
            while true {
                // Data comes in small pieces. Collecting them saves many slow calls.
                let read = try network(operation) { try stream.read(&buffer, offset: filled, count: buffer.count - filled) }
                if read < 0 { break }
                filled += read
                try progress.add(read)
                if filled < buffer.count { continue }
                try target.write(position, buffer)
                position += filled
                filled = 0
            }
        } catch let problem as ConnectionProblem {
            // The next attempt continues behind these bytes.
            try target.write(position, buffer, offset: 0, count: filled)
            throw problem
        }
        try target.write(position, buffer, offset: 0, count: filled)
        try progress.end()
        return position + filled
    }

    private func request(_ url: String, _ operation: Operation, _ answerTime: Int, isRangeErrorFine: Bool = false, _ prepare: (inout URLRequest) -> Void) throws -> WebAnswer {
        guard let address = WebAddress.clean(url) else { throw UserException(t("The address has to start with http:// or https://.")) }
        let answer: WebAnswer
        do {
            answer = try Web.open(address, operation: operation, answerTime: answerTime, client: accepted?.client ?? .usual) {
                // Otherwise the server can send a packed answer, and its size would not be the one of the file.
                $0.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
                prepare(&$0)
            }
        } catch let error as IOException {
            throw ConnectionProblem(error: error, isTemporary: !UntrustedHost.isCertificateProblem(error))
        }
        if (200...299).contains(answer.status) || (isRangeErrorFine && answer.status == 416) { return answer }
        answer.close()
        if answer.status == 404 || answer.status == 410 { throw UserException(t("The file is no longer available on the server.")) }
        throw ConnectionProblem(error: HttpStatusException(answer.status), isTemporary: [429, 502, 503, 504].contains(answer.status))
    }

    /// Errors while the content is on its way always have the same reason, but the system describes them in different words.
    private func network<T>(_ operation: Operation, _ block: () throws -> T) throws -> T {
        do {
            try operation.throwIfCancelled()
            return try block()
        } catch let error as IOException {
            try operation.throwIfCancelled()
            let reason = error is SocketTimeoutException ? t("The server stopped sending data.") : t("The connection ended before the file was complete.")
            throw ConnectionProblem(error: IOException(reason, cause: error))
        }
    }

    private func sha256Of(_ source: RandomTarget, _ name: String, _ operation: Operation) throws -> String {
        try operation.begin(t("Checking {0}", name))
        let digest = Digests.sha256()
        var buffer = bytes(Self.block)
        var done = 0
        while true {
            let read = try source.read(done, &buffer)
            if read <= 0 { return digest.digest().toHex() }
            digest.update(buffer, offset: 0, count: read)
            done += read
            try operation.report(done, source.size)
        }
    }

    /// The version of a file as the server names it: a mark or a date. Nil when it does not name one.
    private static func versionOf(_ answer: WebAnswer) -> String? {
        // A weak mark is no proof that the bytes are the same.
        if let mark = answer.header("ETag")?.trim(), mark.count > 2, mark.hasPrefix("\""), mark.hasSuffix("\"") { return mark }
        return answer.header("Last-Modified")?.trim().nilIfEmpty
    }

    /// The name the server sends, else the last part of the address.
    private static func nameOf(_ answer: WebAnswer, _ url: String) -> String {
        FileNames.clean(ContentDisposition.nameIn(answer.header("Content-Disposition")) ?? WebAddress.fileNameOf(url), fallback: "download")
    }
}

/// Shows amount, speed and remaining time.
private final class DownloadProgress {
    private let operation: Operation
    private let total: Int?
    private let status: TransferSpeed
    private var lastTime = uptime
    private var window = 0

    init(_ operation: Operation, _ start: Int, _ total: Int?) throws {
        self.operation = operation
        self.total = total
        status = TransferSpeed(total: total ?? 0)
        status.done = start
        if let total { try operation.report(start, max(1, total), text: textOf(start), amount: "") } else { try operation.begin(textOf(start)) }
    }

    func add(_ bytes: Int) throws {
        if let total {
            let text = status.add(bytes)
            return try operation.report(min(status.done, total), max(1, total), text: text, amount: "")
        }
        let now = uptime
        status.skip(bytes)
        window += bytes
        if now - lastTime < 500 { return }
        try operation.begin(Texts.listOf([textOf(status.done), ByteSize.formatSpeed(Double(window) * 1000 / Double(now - lastTime))]))
        lastTime = now
        window = 0
    }

    func end() throws { try operation.report(1, 1, text: textOf(status.done), amount: "") }

    private func textOf(_ done: Int) -> String { total.map { t("{0} of {1}", ByteSize.format(done), ByteSize.format($0)) } ?? ByteSize.format(done) }
}

/// The data of a download that is not complete yet: "name.part" and, in "name.part.id", which file on the server it belongs to.
private final class PartialFile {
    private static let largestMark = 1 << 16

    private let folder: StorageFolder
    private let name: String
    private let url: String
    private let partName: String
    private let data: StorageFile
    private var mark: StorageFile?

    /// The version of the file on the server, nil when the data is not good for continuing.
    private(set) var version: String?

    init(_ folder: StorageFolder, _ name: String, _ url: String) throws {
        self.folder = folder
        self.name = name
        self.url = url
        // The app cannot write to a partial file that belongs to somebody else.
        var number = 1
        var partName = name + ".part"
        while folder.isLocked(partName) || folder.isLocked(partName + ".id") {
            number += 1
            partName = "\(name) (\(number)).part"
        }
        self.partName = partName
        let entries = try folder.list()
        func find(_ name: String) -> StorageEntry? { entries.first { $0.name == name } ?? entries.first { $0.name.equalsIgnoreCase(name) } }
        if find(name) is StorageFolder { throw UserException(t("{0} already exists.", name)) }
        try folder.requireUnlocked(name)
        let existing = find(partName) as? StorageFile
        mark = find(partName + ".id") as? StorageFile
        if existing != nil, let mark, (1...Self.largestMark).contains(mark.size) {
            let lines = try mark.readAll().text().lines()
            if lines.count >= 2 && lines[0] == url && !lines[1].isEmpty { version = lines[1] }
        }
        data = try existing ?? folder.write(partName, [])
    }

    func open() throws -> RandomTarget { try data.edit() }

    func rememberVersion(_ version: String?) throws {
        guard let version else { return forgetVersion() }
        mark = try folder.write(partName + ".id", "\(url)\n\(version)\n".utf8Bytes)
        self.version = version
    }

    func forgetVersion() {
        version = nil
        quietly { try mark?.delete() }
        mark = nil
    }

    func discard() {
        quietly { try data.delete() }
        quietly { try mark?.delete() }
    }

    func finish() throws -> StorageFile {
        switch try folder.find(name) {
        case let old as StorageFile: try old.delete()
        case is StorageFolder: throw UserException(t("{0} already exists.", name))
        default: break
        }
        let file = try data.rename(name) as! StorageFile
        quietly { try mark?.delete() }
        return file
    }
}

/// The header "Content-Range": bytes 100-199/200, or bytes with a star in place of an unknown value.
private struct ContentRange {
    private static let pattern = Pattern("bytes\\s+(?:([0-9]{1,18})-[0-9]{1,18}|\\*)/(?:([0-9]{1,18})|\\*)", ignoreCase: true)

    let from: Int?
    let total: Int?

    static func of(_ answer: WebAnswer) -> ContentRange? {
        answer.header("Content-Range").flatMap { pattern.matchEntire($0.trim()) }.map { ContentRange(from: Int($0[1]), total: Int($0[2])) }
    }
}

/// The header "Content-Disposition", which can have a file name in two forms.
enum ContentDisposition {
    private static let value = Pattern(";\\s*(filename\\*?)\\s*=\\s*(?:\"((?:[^\"\\\\]|\\\\.)*)\"|([^;]*))", ignoreCase: true)
    private static let escaped = Pattern("\\\\(.)")

    static func nameIn(_ header: String?) -> String? {
        guard let header else { return nil }
        var values: [String: String] = [:]
        for match in value.findAll(header) { values[match[1].lowercased()] = escaped.replace(match[2]) { $0[1] }.nilIfEmpty ?? match[3].trim() }
        // The form with a star has the letters that do not fit into the other one: UTF-8'en'name.
        let parts = (values["filename*"] ?? "").split(separator: "'", maxSplits: 2, omittingEmptySubsequences: false).map { String($0) }
        if parts.count == 3 && parts[0].equalsIgnoreCase("UTF-8"), let name = WebAddress.decode(parts[2]).nilIfBlank { return name }
        return values["filename"]?.nilIfBlank
    }
}
