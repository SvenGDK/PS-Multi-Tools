import Foundation

/// Builds a PS3 disc image from a game folder, see ``DiscLayout``.
final class Ps3IsoBuilder {
    private static let smallFile = 1 << 20
    private let layout: DiscLayout

    private init(_ layout: DiscLayout) { self.layout = layout }

    /// Creates the image and returns the new files.
    /// - Parameters:
    ///   - gameFolder: Folder that contains PS3_GAME.
    ///   - name: Name of the new file. In parts it gets the endings .0, .1 ...
    ///   - split: Splits images over 4 GB for FAT32 drives.
    static func create(_ gameFolder: StorageFolder, _ folder: StorageFolder, _ name: String, _ split: Bool, _ operation: Operation) throws -> [StorageFile] {
        try read(gameFolder, operation).write(folder, name, split, operation)
    }

    /// Reads the names and sizes of all files and calculates their places.
    static func read(_ gameFolder: StorageFolder, _ operation: Operation) throws -> Ps3IsoBuilder {
        try operation.begin(t("Reading the game folder"))
        guard let id = try Ps3GameFolder.titleId(gameFolder) else { throw Ps3GameFolder.notGame(gameFolder) }
        let game = DiscLayout.Game(titleId: id, keyData: (0..<DiscLayout.Game.keyDataSize).map { _ in UInt8.random(in: 0...255) })
        let now = DiscTime(milliseconds: currentTime)
        return Ps3IsoBuilder(try DiscLayout([gameFolder], label: Ps3GameFolder.discLabel, game: game, times: DiscLayout.Times(image: now, unknown: now), operation))
    }

    /// Everything in front of the first file.
    func writeHead(_ write: ([UInt8]) throws -> Void) throws { try layout.writeHead(write) }

    private func write(_ folder: StorageFolder, _ name: String, _ split: Bool, _ operation: Operation) throws -> [StorageFile] {
        let size = layout.sectorCount * DiscLayout.sectorSize
        return try use(SplitWriter(folder: folder, name: name, size: size, split: split)) { target in
            try writeHead { try target.write($0) }
            var done = layout.firstFileSector * DiscLayout.sectorSize
            var next = 0
            func read(_ piece: FilePiece) -> Bool {
                guard next < layout.files.count else { return false }
                piece.file = layout.files[next]
                next += 1
                return true
            }
            func write(_ piece: FilePiece) throws {
                guard let file = piece.file else { return }
                operation.log(t("{0}, sector {1}, {2}", file.name, file.sector, ByteSize.format(file.size)))
                try operation.report(done, size, text: t("Adding {0}", file.name))
                if piece.isLoaded {
                    try target.write(piece.buffer, 0, file.size)
                } else {
                    try piece.withSource { try $0.copyTo(target, operation, count: file.size, doneBefore: done, total: size) }
                }
                try target.writeZeros(file.paddedSize - file.size)
                done += file.paddedSize
            }
            // Opening a file takes longer than reading a small one, so several small files are read at the same time.
            try OrderedWork.process(operation, { FilePiece() }, read, { try $0.load() }, write)
            try operation.report(size, size)
            return try target.commit()
        }
    }

    /// A file on its way into the image. Small ones are loaded, the others are copied when it is their turn.
    private final class FilePiece {
        var file: DiscLayout.SourceFile?
        private(set) var buffer: [UInt8] = []
        private(set) var isLoaded = false

        func load() throws {
            guard let file else { return }
            isLoaded = file.size <= Ps3IsoBuilder.smallFile
            if !isLoaded || file.size == 0 { return }
            if buffer.count < file.size { buffer = bytes(file.size) }
            try withSource { try $0.readFully(0, &buffer, count: file.size) }
        }

        func withSource(_ block: (RandomSource) throws -> Void) throws {
            guard let file else { return }
            try use(file.parts.openJoined()) { source in
                if source.size < file.size { throw UserException(t("{0} changed while the image was being created.", file.parts[0].location)) }
                try block(source)
            }
        }
    }
}
