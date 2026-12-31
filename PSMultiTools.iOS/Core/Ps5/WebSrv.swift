import Foundation

/// Starts programs and titles on the console through the payload websrv, which listens on port 8080.
enum WebSrv {
    static let port = 8080

    /// Path of the page that starts homebrew and games.
    static let startPage = "/"

    /// Path of the page that shows the files of the PS5, read-only.
    static let fileBrowser = "/fs/"
    private static let checkTime = 4000

    /// Starts a homebrew with the same request as the page of websrv. A program with a picture ends the running game.
    static func start(_ host: String, _ command: HomebrewCommand, _ operation: Operation, port: Int = WebSrv.port) throws {
        let failure = t("{0} could not be started. Check that the file is on the console and not already running.", RemotePath.nameOf(command.program))
        try send(host, port, startPath(command), failure, operation)
    }

    /// Starts a title that is registered on the console.
    static func launch(_ host: String, _ titleId: String, _ operation: Operation, port: Int = WebSrv.port) throws {
        try send(host, port, launchPath(titleId), t("The console could not start {0}. Check that it is installed.", titleId), operation)
    }

    /// Address of a page for the web browser of this device. Fails with a message for the user when websrv does not answer.
    static func pageAddress(_ host: String, _ path: String, port: Int = WebSrv.port) throws -> String {
        let name = host.trim()
        let isOpen: Bool
        do {
            isOpen = Connections.isOpen(try Connections.resolve(name), port, checkTime)
        } catch is IOException {
            isOpen = false
        }
        if !isOpen { throw noAnswer(name, port, nil) }
        return "http://\(name):\(port)\(path)"
    }

    static func startPath(_ command: HomebrewCommand) -> String {
        var values = [("pipe", "0"), ("daemon", command.isBackground ? "1" : "0"), ("path", command.program)]
        if !command.arguments.isEmpty { values.append(("args", command.arguments.map(escape).joined(separator: " "))) }
        if !command.environment.isEmpty { values.append(("env", command.environment.map { escape("\($0.name)=\($0.value)") }.joined(separator: " "))) }
        if let folder = command.folder { values.append(("cwd", folder)) }
        return "/hbldr?" + values.map { "\($0.0)=\(ConsoleHttp.encode($0.1))" }.joined(separator: "&")
    }

    static func launchPath(_ titleId: String) -> String { "/launch?titleId=\(ConsoleHttp.encode(titleId))" }

    /// The payload splits the arguments at spaces. A backslash keeps the next letter.
    private static func escape(_ argument: String) -> String { argument.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: " ", with: "\\ ") }

    private static func send(_ host: String, _ port: Int, _ path: String, _ failure: String, _ operation: Operation) throws {
        let name = host.trim()
        if !HostNames.isValid(name) { throw UserException(t("{0} is not a valid IP address.", name)) }
        let answer: HttpAnswer
        do {
            answer = try ConsoleHttp.get(name, port, path, operation)
        } catch let error as IOException {
            try operation.throwIfCancelled()
            throw noAnswer(name, port, error)
        }
        if answer.isSuccess { return }
        switch answer.status {
        case 503: throw UserException(failure)
        case 404: throw UserException(t("The program that answers is not websrv, or its version is too old."))
        default: throw UserException(t("websrv answered with error {0}.", answer.status))
        }
    }

    private static func noAnswer(_ host: String, _ port: Int, _ reason: Error?) -> UserException {
        UserException(t("websrv does not answer at {0}:{1}. Send the websrv payload to the PS5 first.", host, port), cause: reason)
    }
}
