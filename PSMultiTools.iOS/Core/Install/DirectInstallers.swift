import Foundation

/// The console opens the package before it answers, which can take a while.
private let answerTime = 120_000

/// Direct Package Installer V2 of etaHEN: a web form.
final class EtaHenInstaller: PackageInstaller {
    private static let boundary = "----DirectPackageInstallerBoundary"
    private let host: String
    private let port: Int

    init(host: String, port: Int) {
        self.host = host
        self.port = port
    }

    func install(_ request: InstallRequest, _ operation: Operation) throws -> InstallTask? {
        try operation.begin(t("Asking the console to install the package"))
        let answer: String
        do {
            let type = "multipart/form-data; boundary=\"\(Self.boundary)\""
            answer = try ConsoleHttp.send(host, port, "POST", "/upload", operation, body: Self.formBody(request.url), contentType: type, answerTime: answerTime).text.trim()
        } catch let error as SocketTimeoutException {
            throw UserException(t("etaHEN did not answer in time. Look at the download list of the console."), cause: error)
        } catch let error as IOException {
            throw UserException(t("No connection to {0}:{1}. Turn on the Direct Package Installer V2 in the etaHEN toolbox under Services.", host.trim(), port), cause: error)
        }
        operation.log("etaHEN: \(answer)")
        if answer.contains("SUCCESS:") { return nil }
        if answer.isEmpty { throw UserException(t("The console did not install the package and gave no reason.")) }
        throw UserException(t("The console did not install the package. etaHEN: {0}", String(answer.prefix(300))))
    }

    /// etaHEN takes the address from the field "url", the empty field "file" belongs to its form.
    static func formBody(_ url: String) -> [UInt8] {
        let form = "--\(boundary)\r\nContent-Type: text/plain; charset=utf-8\r\n"
            + "Content-Disposition: form-data; name=\"file\"; filename=\"\"; filename*=utf-8''%22%22\r\n\r\n\r\n"
            + "--\(boundary)\r\nContent-Disposition: form-data; name=\"url\"\r\n\r\n\(url)\r\n--\(boundary)--\r\n"
        return form.utf8Bytes
    }
}

/// Direct Package Installer of etaHEN, version 1: a JSON message of at most 1024 bytes.
final class EtaHenMessageInstaller: PackageInstaller {
    private let host: String
    private let port: Int

    init(host: String, port: Int) {
        self.host = host
        self.port = port
    }

    func install(_ request: InstallRequest, _ operation: Operation) throws -> InstallTask? {
        try operation.begin(t("Asking the console to install the package"))
        let message = "{\"url\":\(JsonText.quote(request.url))}".utf8Bytes
        if message.count > 1000 { throw UserException(t("The address is too long for version 1 of the installer. Use version 2.")) }
        let answer = try exchange(host, port, message, operation, isComplete: { $0.contains("}") }) {
            UserException(t("No connection to {0}:{1}. Turn on the Direct Package Installer in the etaHEN toolbox under Services.", host.trim(), port), cause: $0)
        }
        operation.log("etaHEN: \(answer)")
        if let code = JsonText.objectOf(answer)?.int("res") {
            if code == 0 { return nil }
            throw InstallErrors.failure(code)
        }
        if answer.isEmpty { throw UserException(t("etaHEN closed the connection without an answer. Look at the messages on the console.")) }
        throw UserException(t("etaHEN sent an unknown answer: {0}", String(answer.prefix(300))))
    }
}

/// The package installer of ezRemote: the address as text, the answer is a number.
final class EzRemoteInstaller: PackageInstaller {
    private static let number = Pattern("-?[0-9]+")
    private let host: String
    private let port: Int

    init(host: String, port: Int) {
        self.host = host
        self.port = port
    }

    func install(_ request: InstallRequest, _ operation: Operation) throws -> InstallTask? {
        try operation.begin(t("Asking the console to install the package"))
        let answer = try exchange(host, port, request.url.utf8Bytes, operation, isComplete: { _ in false }) {
            UserException(t("No connection to {0}:{1}. Start the package installer of ezRemote on the PS5.", host.trim(), port), cause: $0)
        }
        operation.log("ezRemote: \(answer)")
        if let code = Self.number.find(answer).flatMap({ Int($0.value) }) {
            if code == 0 { return nil }
            throw InstallErrors.failure(code)
        }
        if answer.isEmpty { throw UserException(t("The console closed the connection without an answer. Look at its messages.")) }
        throw UserException(t("The console sent an unknown answer: {0}", String(answer.prefix(300))))
    }
}

/// The receiver of the project pkg-sender, a payload for the PS5.
final class ReceiverInstaller: PackageInstaller {
    private static let running = -998
    private static let nothingYet = -999
    private let host: String
    private let port: Int

    init(host: String, port: Int) {
        self.host = host
        self.port = port
    }

    func install(_ request: InstallRequest, _ operation: Operation) throws -> InstallTask? {
        try operation.begin(t("Asking the console to install the package"))
        let icon = request.iconUrl.map { ",\"icon_url\":\(JsonText.quote($0))" } ?? ""
        let address = JsonText.quote(request.url.replacingOccurrences(of: "%", with: "%25"))
        let message = "{\"type\":\"direct\",\"packages\":[\(address)],\"name\":\(JsonText.quote(String(request.name.prefix(100))))\(icon)}"
        let answer: String
        do {
            answer = try ConsoleHttp.postJson(host, port, "/api/install", message, operation, answerTime: answerTime).text.trim()
        } catch let error as SocketTimeoutException {
            throw UserException(t("The receiver on the PS5 did not answer in time. Look at the messages on the console."), cause: error)
        } catch let error as IOException {
            throw UserException(t("No connection to {0}:{1}. Start pkg-receiver.elf on the PS5.", host.trim(), port), cause: error)
        }
        operation.log("pkg-sender: \(answer)")
        guard let values = JsonText.objectOf(answer) else { throw UserException(t("The console sent an unknown answer: {0}", String(answer.prefix(200)))) }
        if values.text("status") != "success" {
            if let code = values.int("error_code") { throw InstallErrors.failure(code) }
            throw InstallErrors.refusal(values.text("error"))
        }
        try checkResult(operation)
        return nil
    }

    /// The receiver accepts the job first and starts the installation afterwards. Its result follows within a few seconds.
    private func checkResult(_ operation: Operation) throws {
        for _ in 0..<20 {
            try operation.sleep(500)
            var state: JsonObject?
            do {
                state = JsonText.objectOf(try ConsoleHttp.get(host, port, "/api/version", operation, answerTime: 5000).text)
            } catch is IOException {}
            // Older versions do not report a result.
            guard let code = state?.int("last_install_rc"), code != 0 else { return }
            if ![Self.running, Self.nothingYet].contains(Int(Int32(truncatingIfNeeded: code))) { throw InstallErrors.failure(code) }
        }
    }
}

/// Sends a message over a plain connection and reads until the service closes it or `isComplete` is satisfied.
private func exchange(
    _ host: String, _ port: Int, _ message: [UInt8], _ operation: Operation, isComplete: (String) -> Bool, noService: (IOException) -> UserException
) throws -> String {
    let socket: TcpSocket
    do {
        socket = try operation.connect(host, port)
    } catch let error as IOException {
        try operation.throwIfCancelled()
        throw noService(error)
    }
    return try operation.guarded(socket) { _ in
        var answer = [UInt8]()
        do {
            try socket.write(message)
            operation.log(t("Sent: {0}", Counts.bytes(message.count)))
            socket.timeout = answerTime
            var buffer = bytes(1024)
            while answer.count < 4096 && !isComplete(answer.text()) {
                let read = try buffer.withUnsafeMutableBytes { try socket.read($0.baseAddress!, $0.count) }
                if read < 0 { break }
                answer.append(contentsOf: buffer[0..<read])
            }
        } catch let error as IOException {
            try operation.throwIfCancelled()
            if answer.isEmpty { throw UserException(t("The console did not answer. Look at its messages."), cause: error) }
        }
        return answer.text().trimmingCharacters(in: CharacterSet(charactersIn: "\u{0} \r\n"))
    }
}
