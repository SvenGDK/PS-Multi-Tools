import Foundation

/// Starts the receiver of the project pkg-sender on a PS5 that runs an ELF loader. With it, the PS5 installs packages without etaHEN.
enum ReceiverStarter {
    private static let program = "ps5-receiver.elf"
    private static let startTime = 20_000

    /// True when the ELF loader answers.
    static func canStart(_ host: String, loaderPort: Int = InstallerFinder.loaderPort) throws -> Bool {
        Connections.isOpen(try Connections.resolve(host), loaderPort, 2500)
    }

    /// Sends the receiver and waits until it answers.
    static func start(_ host: String, _ operation: Operation, loaderPort: Int = InstallerFinder.loaderPort, port: Int = InstallerKind.receiver.port) throws -> FoundInstaller {
        try operation.begin(t("Starting the receiver on the PS5"))
        // The loader only answers when it refuses the program.
        let answer = try PayloadSender.send(host, loaderPort, program, MemorySource(InstallFiles.load.value(program)), operation).trim()
        if !answer.isEmpty { operation.log(answer) }
        let end = uptime + startTime
        while uptime < end {
            if let found = try InstallerFinder.webService(host, port, operation), found.kind == .receiver { return found }
            try operation.sleep(500)
        }
        throw UserException(Texts.sentences(t("The receiver does not answer after its start. Look at the messages on the PS5 and try again."), answer.nilIfEmpty))
    }
}
