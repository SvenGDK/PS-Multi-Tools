import Foundation

/// Decrypts disc images with the key of the disc, see ``PlainRegions`` and ``SectorDecrypter``.
enum Ps3IsoDecryption {
    private static let pieceSize = 2 << 20

    /// Suggested name for the result: "Game.iso" becomes "Game_decrypted.iso".
    static func suggestName(_ name: String) -> String { FileNames.stem(SplitFiles.joinedName(name)) + "_decrypted.iso" }

    /// Stops when an image does not have to or cannot be decrypted. Returns the title ID of the game, or "".
    /// - Parameter near: The files next to it. Only a split image needs them.
    @discardableResult
    static func check(_ iso: StorageFile, near: Neighbours = .none) throws -> String {
        try use(Ps3Iso.open(iso, near: near)) { image in
            if !image.isPs3 { throw UserException(t("{0} is not a PS3 disc image. It has no folder PS3_GAME.", iso.name)) }
            if image.isEncrypted == false { throw UserException(t("{0} is already decrypted.", iso.name)) }
            if !image.isComplete { throw UserException(t("{0} is incomplete: {1} of {2}.", iso.name, ByteSize.format(image.data.size), ByteSize.format(image.expectedSize))) }
            return try image.readSfo()?.text("TITLE_ID") ?? ""
        }
    }

    /// True when the game files can be read with the key, false for a wrong key. Nil when the disc has no program that shows it.
    static func isRightKey(_ iso: StorageFile, _ near: Neighbours, _ key: String) throws -> Bool? {
        try use(SplitFiles.partsOf(iso, near: near).openJoined()) { source in try isRightKey(source, iso.name, bytesOf(key), regionsOf(source)) }
    }

    private static func isRightKey(_ source: RandomSource, _ name: String, _ key: [UInt8], _ regions: PlainRegions) throws -> Bool? {
        try Ps3Iso.open(name, EncryptedDisc(source: source.slice(0, source.size), key: key, regions: regions)).isEncrypted.map { !$0 }
    }

    /// Writes the decrypted image as one file. The original stays.
    /// - Parameters:
    ///   - near: The files next to the image. Only a split image needs them.
    ///   - key: 32 hex characters.
    ///   - name: Name of the new file. An existing file is replaced when everything worked.
    static func decrypt(_ iso: StorageFile, _ near: Neighbours, _ key: String, _ folder: StorageFolder, _ name: String, _ operation: Operation) throws -> StorageFile {
        try check(iso, near: near)
        let parts = try SplitFiles.partsOf(iso, near: near)
        if try folder.wouldReplace(name, parts) { throw UserException(t("The new files would have the same names as the source files. Choose another name or folder.")) }
        let key = try bytesOf(key)
        return try use(parts.openJoined()) { source in
            let regions = try regionsOf(source)
            // A wrong key gives a file without any error, so it is tried before the image is written.
            if try isRightKey(source, iso.name, key, regions) == false {
                throw UserException(t("The key does not belong to this image. The game files are still not readable after decrypting them."))
            }
            try folder.requireSpace(source.size)
            try operation.report(0, source.size, text: t("Decrypting {0}", iso.name))
            return try folder.write(name) { try decryptAll(source, key, regions, $0, operation) }
        }
    }

    private static func decryptAll(_ source: RandomSource, _ key: [UInt8], _ regions: PlainRegions, _ output: ByteOutput, _ operation: Operation) throws {
        let size = source.size
        var next = 0
        var done = 0
        func read(_ piece: Piece) throws -> Bool {
            piece.first = next / Ps3Iso.sectorSize
            piece.count = min(pieceSize, size - next)
            if piece.count <= 0 { return false }
            try source.readFully(next, piece.data, piece.count)
            next += piece.count
            return true
        }
        func write(_ piece: Piece) throws {
            try output.write(UnsafeRawPointer(piece.result), piece.count)
            done += piece.count
            try operation.report(done, size)
        }
        try OrderedWork.process(operation, { Piece(SectorDecrypter(key: key, regions: regions)) }, read, { $0.decrypt() }, write)
    }

    private static func bytesOf(_ key: String) throws -> [UInt8] { parseHex(try DiscKeys.fromInput(key))! }

    private static func regionsOf(_ source: RandomSource) throws -> PlainRegions {
        guard let regions = try PlainRegions.read(source) else { throw UserException(t("The image has no list of encrypted regions. It is not a complete copy of a PS3 disc.")) }
        return regions
    }

    /// A piece of the image on its way. Only one thread at a time works with it.
    private final class Piece {
        let data = UnsafeMutableRawPointer.allocate(byteCount: pieceSize, alignment: 16)
        let result = UnsafeMutableRawPointer.allocate(byteCount: pieceSize, alignment: 16)
        var first = 0
        var count = 0
        private let decrypter: SectorDecrypter

        init(_ decrypter: SectorDecrypter) { self.decrypter = decrypter }

        deinit {
            data.deallocate()
            result.deallocate()
        }

        func decrypt() { decrypter.process(first, data, result, count) }
    }
}
