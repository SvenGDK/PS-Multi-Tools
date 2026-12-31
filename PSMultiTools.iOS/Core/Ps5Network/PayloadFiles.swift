import Foundation

/// Kinds of files that payload loaders on a console accept, and the ports they listen on.
enum PayloadFiles {
    /// Port of the network loader for the PS2 emulator exploit. It expects a header in front of each file.
    static let mast1corePort = 9045
    /// Port of the Remote JS loader of Y2JB.
    static let y2jbPort = 50000
    private static let jarPort = 9025
    private static let luaPort = 9026

    static func isPayload(_ name: String) -> Bool { [".elf", ".bin", ".jar", ".js", ".lua"].contains(FileNames.ending(name)) }

    /// The usual port for a file: JAR, JS and LUA have their own loaders, everything else goes to the payload port of the settings.
    static func defaultPort(_ name: String, _ payloadPort: Int) -> Int {
        switch FileNames.ending(name) {
        case ".jar": jarPort
        case ".js": y2jbPort
        case ".lua": luaPort
        default: payloadPort
        }
    }

    /// All payloads below a folder, newest first. Folders without access are left out.
    static func find(_ folder: StorageFolder, _ operation: Operation) throws -> [StorageFile] {
        var found: [StorageFile] = []
        var folders = [folder]
        while let folder = folders.popLast() {
            try operation.throwIfCancelled()
            var entries: [StorageEntry] = []
            quietly { entries = try folder.list() }
            for entry in entries {
                if let folder = entry as? StorageFolder { folders.append(folder) } else if let file = entry as? StorageFile, isPayload(file.name) { found.append(file) }
            }
        }
        return found.sortedBy { -$0.modified }
    }

    /// What the network loader of mast1c0re expects before the data: the magic number 0x0000EA6E and the size, both little-endian.
    static func mast1coreHeader(_ size: Int) -> [UInt8] {
        var header = bytes(12)
        header.putI32le(0, 0xEA6E)
        header.putI64le(4, size)
        return header
    }

    /// A hint for the user when a file does not look like the console can run it. Nil when nothing is wrong.
    static func warning(_ file: StorageFile, _ console: ConsoleId) throws -> String? {
        if FileNames.ending(file.name) != ".elf" { return nil }
        let head = try use(file.open()) { try $0.readUpTo(0, 20) }
        if head.count < 20 || head.u32be(0) != 0x7F45_4C46 { return t("The file has the extension .elf but is not an ELF file.") }
        // PS4 and PS5 use x86-64. A MIPS file is a program for the PS2 and belongs to mast1c0re.
        switch head.u16le(18) {
        case 0x3E: return nil
        case 0x08: return t("This is a program for the PS2. Send it to the mast1c0re loader on port 9045.")
        default: return t("This ELF file is not made for the {0}.", console.label)
        }
    }

    /// Sends a file to a loader. Its answer goes into the log.
    static func send(_ file: StorageFile, _ host: String, _ port: Int, _ operation: Operation, withHeader: Bool = false) throws {
        let answer = try use(file.open()) { try PayloadSender.send(host, port, file.name, $0, operation, header: withHeader ? mast1coreHeader($0.size) : []) }
        if !answer.isEmpty { operation.log(answer) }
    }
}

/// Sends PS2 games to the network game loader of mast1c0re, which runs on a PS4 or PS5.
enum Ps2GameSender {
    /// What the user has to do before.
    static var note: String {
        t("The console needs the network game loader first: send its ELF file on the Payloads page. Then send the game, and at the end the config file if the game needs one. Both go to port 9045.")
    }

    /// Question before ``sendGame(_:_:_:port:)``.
    static func question(_ game: StorageFile, _ console: ConsoleId, _ host: String) -> String {
        t("{0} ({1}) will be sent to the {2} at {3}. The network game loader has to be running there.", game.name, ByteSize.format(game.size), console.label, host)
    }

    /// Sends the disc image and returns a message for the user.
    static func sendGame(_ game: StorageFile, _ host: String, _ operation: Operation, port: Int = PayloadFiles.mast1corePort) throws -> String {
        try PayloadFiles.send(game, host, port, operation, withHeader: true)
        return t("The game was sent. Send the config file now if the game needs one.")
    }

    /// Sends the optional config file, which comes after the game, and returns a message for the user.
    static func sendConfig(_ config: StorageFile, _ host: String, _ operation: Operation, port: Int = PayloadFiles.mast1corePort) throws -> String {
        try PayloadFiles.send(config, host, port, operation, withHeader: true)
        return t("The config file was sent.")
    }
}
