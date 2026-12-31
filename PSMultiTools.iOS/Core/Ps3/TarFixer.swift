import Foundation

/// Gives the entries of a TAR archive the owner and the checksums that PS3 firmware archives have, so the archive can go back into a firmware file.
///
/// The owner depends on the version of the firmware. The first entry that still has one of Sony tells which one the archive needs. Without such an entry it is the one of firmware 3.55.
/// The rights and times stay. They differ inside the archives of Sony, too.
enum TarFixer {
    private static let firmware355: [UInt8] = {
        var header = bytes(TarHeader.blockSize)
        header.put(0x6C, "0001752\u{0}0001274".latin1)
        header.put(0x101, "ustar  ".latin1)
        header.put(0x109, "pup_tool".latin1)
        header.put(0x129, "psnes".latin1)
        return header
    }()

    /// Changes archives. The files inside stay the same.
    /// - Parameter copies: Folder for a copy of each archive with .bak at the end of its name, nil for no copies.
    static func fix(_ archives: [StorageFile], _ copies: StorageFolder?, _ operation: Operation) throws -> Outcome {
        var entries = 0
        for (i, archive) in archives.enumerated() {
            let part = operation.part(Double(i) / Double(archives.count), Double(i + 1) / Double(archives.count))
            try part.begin(t("Fixing {0}", archive.name))
            if let copies {
                let copy = try use(archive.open()) { source in
                    try copies.write(copies.uniqueName(archive.name + ".bak")) { try source.copyTo($0, part, status: t("Copying {0}", archive.name)) }
                }
                operation.log(t("Copy: {0}", copy.location))
            }
            operation.log(archive.location)
            let names = try fix(archive, part)
            for name in names { operation.log("  \(name)") }
            entries += names.count
        }
        return Outcome(message: t(entries, "The header of {0} entry was fixed.", "The headers of {0} entries were fixed.", entries), files: archives)
    }

    /// Changes one archive in place and returns the names of all entries.
    static func fix(_ archive: StorageFile, _ operation: Operation) throws -> [String] {
        // Files that are no archives are only read.
        let entries = try use(archive.open()) { try readHeaders($0, operation) }
        if entries.isEmpty { throw UserException(t("{0} is not a TAR archive.", archive.name)) }
        let model = entries.first { hasOwnerOfSony($0.header) }?.header ?? firmware355
        return try use(archive.edit()) { file in
            try entries.map { entry in
                try operation.throwIfCancelled()
                var header = entry.header
                let name = header.zeroTerminated(0, 100)
                let before = ownerOf(header)
                fixHeader(&header, model)
                try file.write(entry.position, header)
                let after = ownerOf(header)
                operation.log(before == after ? name : t("{0}: {1} becomes {2}", name, before, after))
                return name
            }
        }
    }

    /// All headers and their positions. They are checked before the first one is changed.
    private static func readHeaders(_ file: RandomSource, _ operation: Operation) throws -> [(position: Int, header: [UInt8])] {
        var headers: [(position: Int, header: [UInt8])] = []
        var position = 0
        while position + TarHeader.blockSize <= file.size {
            try operation.report(position, file.size, text: t("Reading the archive"))
            let header = try file.readAt(position, TarHeader.blockSize)
            if header[0] == 0 { break }
            guard let size = TarHeader.octal(header, 0x7C, 12), TarHeader.isValid(header) else {
                if headers.isEmpty { return [] }
                throw UserException(t("The archive is damaged: there is no valid entry at position {0}. Nothing was changed.", position))
            }
            headers.append((position: position, header: header))
            position += TarHeader.blockSize + TarHeader.padded(size)
        }
        return headers
    }

    /// - Parameter model: A header with the owner that all entries get.
    private static func fixHeader(_ header: inout [UInt8], _ model: [UInt8]) {
        // The IDs of user and group. Further behind follow the word "ustar", the names of both and the number of the device.
        header.put(0x6C, model, from: 0x6C, count: 0x10)
        header.put(0x101, model, from: 0x101, count: 0x58)
        let sum = String(TarHeader.checksum(header), radix: 8).padStart(6, "0")
        header.put(0x94, (sum + "\u{0} ").latin1)
    }

    /// True for an owner from an archive of Sony.
    private static func hasOwnerOfSony(_ header: [UInt8]) -> Bool {
        if !header.hasAt(0x101, "ustar  \u{0}") { return false }
        let user = header.zeroTerminated(0x109, 32)
        let userId = TarHeader.octal(header, 0x6C, 8)
        let group = header.zeroTerminated(0x129, 32)
        let groupId = TarHeader.octal(header, 0x74, 8)
        // Firmware 3.42, 3.55 and later. Older programs wrote the rights 0644 (420) in the place of the user ID.
        if group == "psnes" && groupId == 700 { return userId != nil && userId != 420 }
        // All other versions, vsh.tar of every version, and the archives inside of firmware 4.46. Their rights also tell what an entry is, which the programs of today leave out.
        let rights = TarHeader.octal(header, 0x64, 8) ?? 0
        return rights >= 0x4000 && user == group && userId == groupId && ((user == "root" && userId == 0) || (user == "tetsu" && userId == 500))
    }

    private static func ownerOf(_ header: [UInt8]) -> String {
        "\(header.zeroTerminated(0x109, 32))(\(idOf(header, 0x6C))):\(header.zeroTerminated(0x129, 32))(\(idOf(header, 0x74)))"
    }

    private static func idOf(_ header: [UInt8], _ offset: Int) -> Int { TarHeader.octal(header, offset, 8) ?? 0 }
}
