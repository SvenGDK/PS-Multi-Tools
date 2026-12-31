import Foundation

/// Remote Package Installer, an app of the PS4. It takes addresses, registers downloads and reports their progress.
final class RemoteInstaller: PackageInstaller {
    /// Port of newer versions that can run next to another installer.
    static let secondPort = 12801
    /// The app opens the package before it answers, which can take a while.
    private static let answerTime = 120_000
    private let host: String
    private let port: Int

    init(host: String, port: Int) {
        self.host = host
        self.port = port
    }

    func install(_ request: InstallRequest, _ operation: Operation) throws -> InstallTask? { try install([request.url], operation) }

    /// Installs a package that is one file or several parts in the right order.
    func install(_ addresses: [String], _ operation: Operation) throws -> InstallTask? {
        try operation.begin(t("Asking the console to install the package"))
        // The app decodes the address once.
        let list = addresses.map { JsonText.quote($0.replacingOccurrences(of: "%", with: "%25")) }.joined(separator: ",")
        let answer = try call("/api/install", "{\"type\":\"direct\",\"packages\":[\(list)]}", operation, Self.answerTime)
        guard let task = answer.int("task_id") else { return nil }
        // This number is the only sign that the console has the same package already.
        if task < 0 { throw UserException(t("The console has this package already.")) }
        return Task(self, task)
    }

    /// True when the console has an app with this title ID.
    func isInstalled(_ titleId: String, _ operation: Operation) throws -> Bool {
        try call("/api/is_exists", "{\"title_id\":\(JsonText.quote(titleId))}", operation).text("exists") == "true"
    }

    /// Deletes a game with its data on the console.
    func uninstall(_ titleId: String, _ operation: Operation) throws {
        try call("/api/uninstall_game", "{\"title_id\":\(JsonText.quote(titleId))}", operation, Self.answerTime)
    }

    private final class Task: InstallTask {
        private let installer: RemoteInstaller
        private let body: String

        init(_ installer: RemoteInstaller, _ id: Int) {
            self.installer = installer
            body = "{\"task_id\":\(id)}"
        }

        func read(_ operation: Operation) throws -> TaskState {
            let state = try installer.call("/api/get_task_progress", body, operation)
            let total = state.int("length_total") ?? 0
            let done = state.int("transferred_total") ?? 0
            let isFinished = total > 0 && total <= done
            return TaskState(done: done, total: total, secondsLeft: state.int("rest_sec_total") ?? 0, isFinished: isFinished, error: state.int("error") ?? 0)
        }

        func pause(_ operation: Operation) throws { try installer.call("/api/pause_task", body, operation) }

        func resume(_ operation: Operation) throws { try installer.call("/api/resume_task", body, operation) }

        func remove(_ operation: Operation) throws {
            try installer.call("/api/stop_task", body, operation)
            try installer.call("/api/unregister_task", body, operation)
        }
    }

    @discardableResult
    private func call(_ path: String, _ json: String, _ operation: Operation, _ answerTime: Int = 30_000) throws -> JsonObject {
        let answer: HttpAnswer
        do {
            answer = try ConsoleHttp.postJson(host, port, path, json, operation, answerTime: answerTime)
        } catch let error as SocketTimeoutException {
            throw UserException(t("The app on the PS4 did not answer in time. Look at the messages on the console."), cause: error)
        } catch let error as IOException {
            throw UserException(t("No connection to {0}:{1}. Open the app Remote Package Installer on the PS4 and keep it open.", host.trim(), port), cause: error)
        }
        if path != "/api/get_task_progress" { operation.log("\(InstallerKind.remoteInstaller.label): \(answer.text.trim())") }
        return try check(answer)
    }

    private func check(_ answer: HttpAnswer) throws -> JsonObject {
        guard let values = JsonText.objectOf(answer.text) else { throw UserException(t("The console sent an unknown answer: {0}", String(answer.text.trim().prefix(200)))) }
        if values.text("status") == "success" { return values }
        if let code = values.int("error_code") { throw InstallErrors.failure(code) }
        throw InstallErrors.refusal(values.text("error"))
    }
}
