import Foundation

/// A repository on GitHub that builds payloads with GitHub Actions.
struct PayloadRepository: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    private static let pattern = Pattern("(?:https?://(?:www\\.)?github\\.com/)?([A-Za-z0-9][A-Za-z0-9-]{0,38})/([A-Za-z0-9._-]{1,100}?)(?:\\.git)?/?")

    /// Owner and name, for example "someone/ps5-payloads".
    let name: String
    let branch: String
    /// Access token of the user with the rights for contents and actions. It is only sent to GitHub, never written or shown.
    fileprivate let token: String

    init(name: String, branch: String, token: String) {
        self.name = name
        self.branch = branch
        self.token = token
    }

    /// Hides the token when the repository is written somewhere by mistake.
    var description: String { "\(name) (\(branch))" }

    var debugDescription: String { description }

    var customMirror: Mirror { Mirror(self, children: ["name": name, "branch": branch]) }

    /// Accepts "owner/name" and the address of the repository. Nil when the text is neither.
    static func parseName(_ text: String) -> String? { pattern.matchEntire(text.trim()).map { "\($0[1])/\($0[2])" } }
}

/// The build failed. The log is on GitHub.
final class PayloadBuildException: UserException, @unchecked Sendable {
    let logAddress: String

    init(_ message: String, _ logAddress: String) {
        self.logAddress = logAddress
        super.init(message)
    }
}

/// Builds a payload in a repository: writes the settings into the source, starts the workflow, waits for the end and downloads the result.
/// The file slot.txt in the repository tells other users that a build is running. Repositories without this file work as well.
final class PayloadBuild {
    private struct Run {
        let id: Int
        let address: String
    }

    private struct SourceFile {
        let text: String
        let sha: String
    }

    private static let slotFile = "slot.txt"
    private static let mostFailures = 10
    private let repository: PayloadRepository
    private let root: String
    private let server: URLComponents?
    private let pause: Int
    private let limit: Int

    /// - Parameters:
    ///   - pause: Milliseconds between two questions for the state.
    ///   - limit: A build that takes longer is given up. In milliseconds.
    init(repository: PayloadRepository, server: String = "https://api.github.com/", pause: Int = 8_000, limit: Int = 30 * 60_000) {
        self.repository = repository
        self.pause = pause
        self.limit = limit
        self.server = URLComponents(string: server)
        root = "\(server)repos/\(repository.name)/"
    }

    /// Returns the downloaded ZIP file. An existing file with this name is replaced.
    func run(_ payload: PayloadSource, _ folder: StorageFolder, _ name: String, _ operation: Operation) throws -> StorageFile {
        do {
            return try build(payload, folder, name, operation)
        } catch let error as SocketTimeoutException {
            throw UserException(t("GitHub does not answer. Check the internet connection."), cause: error)
        }
    }

    private func build(_ payload: PayloadSource, _ folder: StorageFolder, _ name: String, _ operation: Operation) throws -> StorageFile {
        try operation.begin(t("Checking the repository"))
        let branch = ConsoleHttp.encode(repository.branch)
        let workflow = "actions/workflows/\(payload.workflow)"
        let running = try get("\(workflow)/runs?branch=\(branch)&status=in_progress&per_page=1", operation, file: ".github/workflows/\(payload.workflow)")
        let slot = try readFile(Self.slotFile, operation)
        var isBusy = !runs(running).isEmpty
        if !isBusy && slot?.text.trim() == "reserved" { isBusy = try !runs(get("actions/runs?branch=\(branch)&status=in_progress&per_page=1", operation)).isEmpty }
        if isBusy { throw UserException(t("A payload is being built in this repository. Try again in a few minutes.")) }

        if let slot { try writeFile(Self.slotFile, "reserved", slot.sha, operation) }
        defer { if slot != nil { freeSlot() } }
        try operation.begin(t("Writing the settings"))
        guard let source = try readFile(payload.sourcePath, operation) else {
            throw UserException(t("The file {0} does not exist in {1}, branch {2}.", payload.sourcePath, repository.name, repository.branch))
        }
        let changed = try payload.apply(source.text)
        if changed.utf8Bytes == source.text.utf8Bytes {
            operation.log(t("The source already has these settings."))
        } else {
            try writeFile(payload.sourcePath, changed, source.sha, operation)
            operation.log(t("{0} was changed.", payload.sourcePath))
        }
        let run = try start(workflow, branch, operation)
        try finish(run, operation)
        return try download(run, folder, name, operation)
    }

    /// Starts the workflow and finds the run that belongs to this start.
    private func start(_ workflow: String, _ branch: String, _ operation: Operation) throws -> Run {
        try operation.begin(t("Starting the build"))
        let list = "\(workflow)/runs?branch=\(branch)&event=workflow_dispatch&per_page=30"
        let before = Set(runs(try get(list, operation)).map(\.id))
        let body: JsonObject = ["ref": .text(repository.branch)]
        try operation.guarded(send("POST", "\(workflow)/dispatches", operation, body: body)) { try check($0, t("The build could not be started.")) }
        var failures = 0
        for round in 0..<15 {
            try operation.sleep(round == 0 ? pause / 4 : pause)
            // The newest run comes first. The oldest new one belongs to this start.
            guard let answer = try ask(list, &failures, operation), let run = runs(answer).last(where: { !before.contains($0.id) }) else { continue }
            operation.log(t("Build {0} has started. {1}", String(run.id), run.address))
            return run
        }
        throw UserException(t("GitHub did not start the build. Check that GitHub Actions is enabled in the repository."))
    }

    /// Waits until the run has ended.
    private func finish(_ run: Run, _ operation: Operation) throws {
        try operation.begin(t("Building the payload"))
        var failures = 0
        let end = uptime + limit
        while uptime < end {
            if let state = try ask("actions/runs/\(run.id)", &failures, operation), state.text("status") == "completed" {
                let conclusion = state.text("conclusion")
                if conclusion != "success" { throw PayloadBuildException(t("The build on GitHub ended with \"{0}\". Its log shows the reason.", conclusion), run.address) }
                return
            }
            try operation.sleep(pause)
        }
        throw PayloadBuildException(t("The build is still not finished after {0} minutes.", limit / 60_000), run.address)
    }

    /// Asks for the state of a build. It goes on while this device changes its network or GitHub has a short disturbance, so some questions in a row may fail.
    private func ask(_ address: String, _ failures: inout Int, _ operation: Operation) throws -> JsonObject? {
        do {
            let answer = try get(address, operation)
            failures = 0
            return answer
        } catch where error is IOException || (error as? UserException)?.cause is HttpStatusException {
            failures += 1
            if failures >= Self.mostFailures { throw error }
            return nil
        }
    }

    private func download(_ run: Run, _ folder: StorageFolder, _ name: String, _ operation: Operation) throws -> StorageFile {
        try operation.begin(t("Downloading the payload"))
        guard let artifact = try get("actions/runs/\(run.id)/artifacts", operation).list("artifacts").first?.object, let id = artifact.int("id") else {
            throw UserException(t("The build is finished, but it has no payload to download."))
        }
        return try operation.guarded(send("GET", "actions/artifacts/\(id)/zip", operation)) { answer in
            try check(answer, t("The payload could not be downloaded."))
            return try folder.write(name) { output in
                let stream = answer.stream()
                var buffer = bytes(1 << 16)
                var done = 0
                while true {
                    let read = try stream.read(&buffer)
                    if read < 0 { break }
                    try output.write(buffer, 0, read)
                    done += read
                    try operation.report(done, answer.length, text: ByteSize.format(done))
                }
            }
        }
    }

    /// Also after a cancelled build, so it does not belong to the job.
    private func freeSlot() {
        quietly {
            let operation = Operation()
            if let slot = try readFile(Self.slotFile, operation) { try writeFile(Self.slotFile, "free", slot.sha, operation) }
        }
    }

    /// Nil when the file does not exist.
    private func readFile(_ path: String, _ operation: Operation) throws -> SourceFile? {
        try operation.guarded(send("GET", "contents/\(path)?ref=\(ConsoleHttp.encode(repository.branch))", operation)) { answer in
            if answer.status == 404 { return nil }
            try check(answer, t("{0} could not be read.", path))
            let file = try parse(answer)
            guard let content = Data(base64Encoded: file.text("content"), options: .ignoreUnknownCharacters) else { throw unreadable() }
            return SourceFile(text: String(decoding: content, as: UTF8.self), sha: file.text("sha"))
        }
    }

    private func writeFile(_ path: String, _ text: String, _ sha: String, _ operation: Operation) throws {
        let body: JsonObject = [
            "message": .text("Update using PS Multi Tools"), "content": .text(Data(text.utf8).base64EncodedString()), "sha": .text(sha), "branch": .text(repository.branch),
        ]
        try operation.guarded(send("PUT", "contents/\(path)", operation, body: body)) { try check($0, t("{0} could not be changed.", path)) }
    }

    /// - Parameter file: The file that is missing when GitHub does not find the address.
    private func get(_ path: String, _ operation: Operation, file: String? = nil) throws -> JsonObject {
        try operation.guarded(send("GET", path, operation)) { answer in
            if answer.status == 404, let file {
                throw UserException(t("The repository {0} or its file {1} does not exist, or the token has no access to it.", repository.name, file))
            }
            try check(answer, t("The request to GitHub failed."))
            return try parse(answer)
        }
    }

    private func send(_ method: String, _ path: String, _ operation: Operation, body: JsonObject? = nil) throws -> WebAnswer {
        try Web.open(root + path, operation: operation, method: method) { request in
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
            // Downloads lead to another server. The access token must not get there.
            if isGitHub(request.url) { request.setValue("Bearer \(repository.token)", forHTTPHeaderField: "Authorization") }
            if let body {
                request.httpBody = Data(Json.object(body).written.utf8)
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            }
        }
    }

    private func isGitHub(_ url: URL?) -> Bool {
        guard let server, let place = url.flatMap({ URLComponents(url: $0, resolvingAgainstBaseURL: true) }) else { return false }
        return place.scheme == server.scheme && place.host == server.host && place.port == server.port
    }

    /// Turns error codes into messages. The answers of GitHub never contain the token.
    private func check(_ answer: WebAnswer, _ what: String) throws {
        if (200...299).contains(answer.status) { return }
        // Not every error has a text.
        let reason = (try? parse(answer))?.text("message")
        switch answer.status {
        case 401: throw UserException(t("GitHub refused the access token. It is wrong or has expired."))
        case 403: throw UserException(Texts.sentences(what, t("The access token needs the rights to read and write contents and actions of {0}.", repository.name), reason))
        case 409: throw UserException(Texts.sentences(what, t("Another change was made at the same time. Try again.")))
        default:
            // From 500 on the fault is at the server.
            let cause = answer.status >= 500 ? HttpStatusException(answer.status) : nil
            throw UserException(Texts.sentences(what, t("GitHub answered with error {0}.", answer.status), reason), cause: cause)
        }
    }

    private func parse(_ answer: WebAnswer) throws -> JsonObject {
        let text = try answer.stream().readAll(maxSize: 64 << 20).text()
        if text.isBlank { throw UserException(t("GitHub sent an empty answer.")) }
        guard let object = JsonText.objectOf(text) else { throw unreadable() }
        return object
    }

    private func unreadable() -> UserException { UserException(t("GitHub sent an answer that cannot be read.")) }

    private func runs(_ answer: JsonObject) -> [Run] { answer.list("workflow_runs").compactMap(\.object).map { Run(id: $0.int("id") ?? 0, address: $0.text("html_url")) } }
}
