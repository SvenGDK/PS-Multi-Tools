import Foundation

/// State of an image for ``EsrPatch``.
struct EsrState: Hashable {
    /// True when the image contains the patch.
    let isPatched: Bool
    /// False when the sectors that the patch uses contain data. Removing the patch cannot bring this data back.
    let isAreaFree: Bool
}

/// Adds the DVD video structure that ESR needs to a PS2 DVD image, and removes it. A few sectors at the start of the image change.
/// The result is the same as that of esrpatch and esrunpatch.
enum EsrPatch {
    private static let sectorSize = 2048

    // UDF describes the disc twice: the partition is in sector 34 and in its copy in sector 50. Both originals are kept in free sectors.
    private static let partition = 34
    private static let partitionCopy = 50
    private static let backup = 14
    private static let backupCopy = 15

    /// Sector of the video structure. The patched partition starts here.
    private static let video = 128
    private static let videoSectors = 12

    /// Checks whether an image can be patched and whether it is.
    static func check(_ file: StorageFile) throws -> EsrState { try use(file.open()) { try check(readStart($0, file.name), file.name) } }

    /// Adds the patch to the file itself.
    static func apply(_ file: StorageFile) throws { try use(file.edit()) { try apply($0, file.name) } }

    /// Removes the patch from the file itself.
    static func remove(_ file: StorageFile) throws { try use(file.edit()) { try remove($0, file.name) } }

    /// Writes a copy with or without the patch. The original stays as it is.
    static func copy(_ file: StorageFile, _ folder: StorageFolder, _ name: String, _ isPatched: Bool, _ operation: Operation) throws -> StorageFile {
        if try folder.wouldReplace(name, [file]) { throw UserException(t("The new files would have the same names as the source files. Choose another name or folder.")) }
        // Tells what is wrong before the image is copied for minutes.
        let state = try check(file)
        if isPatched && state.isPatched { throw UserException(t("{0} is already patched.", file.name)) }
        if !isPatched && !state.isPatched { throw UserException(t("{0} is not patched.", file.name)) }
        return try use(file.open()) { source in
            try folder.requireSpace(source.size)
            return try use(folder.create(name)) { target in
                let output = TargetOutput(target.target)
                try source.copyTo(output, operation, status: t("Copying {0}", file.name))
                try output.flush()
                if isPatched { try apply(target.target, file.name) } else { try remove(target.target, file.name) }
                return try target.commit()
            }
        }
    }

    private static func apply(_ image: RandomTarget, _ name: String) throws {
        let start = try readStart(image, name)
        if try check(start, name).isPatched { throw UserException(t("{0} is already patched.", name)) }
        let structure = try videoStructure()
        let first = sectors(start, partition)
        let second = sectors(start, partitionCopy)
        // The originals are stored first. When something goes wrong after that, removing the patch brings them back.
        try image.write(backup * sectorSize, first + second)
        try image.write(video * sectorSize, structure)
        try image.write(partition * sectorSize, redirect(first))
        try image.write(partitionCopy * sectorSize, redirect(second))
    }

    private static func remove(_ image: RandomTarget, _ name: String) throws {
        let start = try readStart(image, name)
        if try !check(start, name).isPatched { throw UserException(t("{0} is not patched.", name)) }
        try image.write(partition * sectorSize, sectors(start, backup))
        try image.write(partitionCopy * sectorSize, sectors(start, backupCopy))
        try image.write(backup * sectorSize, bytes(2 * sectorSize))
        try image.write(video * sectorSize, bytes(videoSectors * sectorSize))
    }

    /// All sectors that matter here.
    private static func readStart(_ image: RandomSource, _ name: String) throws -> [UInt8] {
        let count = (video + videoSectors) * sectorSize
        if image.size < count { throw UserException(t("{0} is too small for a PS2 DVD image.", name)) }
        return try image.readAt(0, count)
    }

    private static func check(_ start: [UInt8], _ name: String) throws -> EsrState {
        // The marks of the file systems are in the sectors from 17 on.
        if !(17..<80).contains(where: { start.hasAt($0 * sectorSize + 1, "NSR") }) {
            throw UserException(t("{0} has no UDF part. Only images of PS2 DVDs with 2048 bytes per sector can be patched, not CD games.", name))
        }
        let isPatched = isPartition(start, backup)
        if !isPartition(start, partition) || !isPartition(start, partitionCopy) {
            throw UserException(t("The UDF part of {0} is not built like that of a PS2 DVD. The image was not changed.", name))
        }
        let isFree = !sectors(start, backup, 2).contains { $0 != 0 } && !sectors(start, video, videoSectors).contains { $0 != 0 }
        return EsrState(isPatched: isPatched, isAreaFree: isPatched || isFree)
    }

    /// Lets the partition start at the video structure.
    private static func redirect(_ descriptor: [UInt8]) -> [UInt8] {
        var changed = descriptor
        changed.putU16le(188, video)
        changed.putU16le(8, crc16(changed, 16, min(changed.u16le(10), sectorSize - 16)))
        // The fifth byte is the sum of the other 15 bytes of the tag.
        changed[4] = 0
        changed[4] = changed[0..<16].reduce(0, &+)
        return changed
    }

    /// CRC-16 with the polynomial 0x1021, as UDF uses it.
    private static func crc16(_ data: [UInt8], _ offset: Int, _ count: Int) -> Int {
        var crc: UInt16 = 0
        for byte in data[offset..<offset + count] {
            crc ^= UInt16(byte) << 8
            for _ in 0..<8 { crc = crc & 0x8000 != 0 ? crc << 1 ^ 0x1021 : crc << 1 }
        }
        return Int(crc)
    }

    /// Partition descriptor of UDF: tag 5 with the content "+NSR02" or "+NSR03".
    private static func isPartition(_ start: [UInt8], _ sector: Int) -> Bool { start.u16le(sector * sectorSize) == 5 && start.hasAt(sector * sectorSize + 25, "+NSR") }

    private static func sectors(_ start: [UInt8], _ sector: Int, _ count: Int = 1) -> [UInt8] { start.part(sector * sectorSize, count * sectorSize) }

    /// A folder VIDEO_TS with an empty video, starting with its UDF structures.
    private static func videoStructure() throws -> [UInt8] {
        let data = try DiscFiles.load.value("esr-dvd-video.bin")
        if data.count != videoSectors * sectorSize { throw EOFException() }
        return data
    }
}
