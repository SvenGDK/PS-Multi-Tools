import Foundation

/// Title ID of a PS2 game, "" when it is not known, and the CRC that emulators calculate from its program.
struct Ps2Program: Hashable {
    let id: String
    let crc: Int
}

/// Values that emulators and cheat devices calculate from the program of a PS2 game.
enum Ps2Elf {
    private static let maxSize = 256 << 20
    private static let bufferSize = 1 << 20

    /// The CRC that PCSX2 shows: all complete 32-bit words of the program combined with XOR.
    static func crc(_ elf: RandomSource, operation: Operation? = nil) throws -> Int {
        let end = min(elf.size, maxSize) / 4 * 4
        var buffer = bytes(min(bufferSize, end))
        var crc: UInt32 = 0
        var done = 0
        while done < end {
            let count = min(buffer.count, end - done)
            try elf.readFully(done, &buffer, offset: 0, count: count)
            buffer.withUnsafeBytes { data in
                var sum: UInt32 = 0
                for i in stride(from: 0, to: count, by: 4) { sum ^= data.loadUnaligned(fromByteOffset: i, as: UInt32.self) }
                crc ^= UInt32(littleEndian: sum)
            }
            done += count
            try operation?.report(done, end)
        }
        return Int(crc)
    }

    /// Title ID and CRC of a PS2 disc image.
    /// - Parameter near: The files next to the image. Only a CUE sheet needs them.
    static func ofDisc(_ file: StorageFile, near: Neighbours = .none, operation: Operation? = nil) throws -> Ps2Program {
        let disc = try DiscImage.open(file, near: near)
        defer { disc.close() }
        guard try DiscIds.isPs2(disc), let boot = try DiscIds.bootFile(disc) else { throw UserException(t("{0} is not a PS2 disc image.", file.name)) }
        guard let program = try disc.openFile(boot) else { throw UserException(t("The program {0} is missing from {1}.", boot, file.name)) }
        return Ps2Program(id: try DiscIds.read(disc) ?? "", crc: try crc(program, operation: operation))
    }
}
