import Foundation

/// A folder that a console reads as a disc image, see ``DiscLayout``. Nothing is written, only the tables are in memory. For several threads.
final class FolderDisc: RandomSource, @unchecked Sendable {
    private static let maxHead = 32 << 20
    private static let mostOpen = 12

    /// Everything in front of the first file.
    private let head: [UInt8]
    private let files: [DiscLayout.SourceFile]
    let size: Int
    private let lock = Lock()

    /// Files that were read last, by their number. Games read from a few large files at the same time.
    private var open = LastUsed<Int, RandomSource>(most: mostOpen)

    private init(_ layout: DiscLayout) throws {
        if layout.firstFileSector * DiscLayout.sectorSize > Self.maxHead { throw DiscLayout.tooLarge() }
        var head: [UInt8] = []
        head.reserveCapacity(layout.firstFileSector * DiscLayout.sectorSize)
        try layout.writeHead { head += $0 }
        self.head = head
        files = layout.files
        size = layout.sectorCount * DiscLayout.sectorSize
    }

    /// Reads the names and sizes of all files and calculates their places. The same folder always gives the same image, so a console that connects again reads the same data.
    /// - Parameters:
    ///   - folders: The folder of the disc, several when lists join them.
    ///   - isGame: True for a PS3 game, false for a plain data disc, nil when the content decides.
    static func create(_ folders: [StorageFolder], _ name: String, _ isGame: Bool?, operation: Operation = Operation()) throws -> FolderDisc {
        let times = DiscLayout.Times(image: DiscTime(milliseconds: folders.map(\.modified).max() ?? 0), unknown: DiscTime(milliseconds: 0))
        if isGame != false {
            for folder in folders {
                guard let id = try Ps3GameFolder.titleId(folder) else { continue }
                let game = DiscLayout.Game(titleId: id, keyData: (0..<14).flatMap { sha256("\(id) \($0)".utf8Bytes) })
                return try FolderDisc(DiscLayout(folders, label: Ps3GameFolder.discLabel, game: game, times: times, operation))
            }
            if isGame == true { throw UserException(t("{0} is not a disc game. Choose the folder that contains PS3_GAME with the file PARAM.SFO.", name)) }
        }
        return try FolderDisc(DiscLayout(folders, label: String(decoding: name.utf16.prefix(16), as: UTF16.self), game: nil, times: times, operation))
    }

    func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        if position >= size { return -1 }
        if position < head.count {
            let part = min(count, head.count - position)
            head.withUnsafeBytes { buffer.copyMemory(from: $0.baseAddress! + position, byteCount: part) }
            return part
        }
        let number = fileAt(position / DiscLayout.sectorSize)
        let file = files[number]
        let inside = position - file.sector * DiscLayout.sectorSize
        if inside < file.size {
            let read = try lock.run { try source(number).read(inside, buffer, min(count, file.size - inside)) }
            if read <= 0 { throw EOFException() }
            return read
        }
        // The rest of the last sector of a file.
        let part = min(count, file.paddedSize - inside)
        memset(buffer, 0, part)
        return part
    }

    private func source(_ number: Int) throws -> RandomSource {
        if let source = open.get(number) { return source }
        let source = try files[number].parts.openJoined()
        open.put(number, source)?.close()
        return source
    }

    /// The number of the file with a sector. Empty files have the same sector as the next one.
    private func fileAt(_ sector: Int) -> Int {
        var low = 0
        var high = files.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if files[middle].sector <= sector { low = middle } else { high = middle - 1 }
        }
        return low
    }

    /// Closes all files. The next read opens them again.
    func close() { lock.run { open.removeAll().forEach { $0.close() } } }
}
