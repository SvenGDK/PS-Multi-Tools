import Foundation

/// Extracts ZIP, 7z and TAR archives and single files that are packed with GZ, BZ2 or XZ. RAR has no free reader, so its archives are left to other apps.
enum ArchiveExtractor {
    private static let blockSize = 1 << 17
    private static let tars = [".tar", ".tgz", ".tbz2", ".txz", ".tar.gz", ".tar.bz2", ".tar.xz"]
    private static let packed = [".gz", ".bz2", ".xz"]

    /// 1980 is the first year of the ZIP format. It stands for "not known".
    private static let oldestTime = 347_155_200_000

    static func isArchive(_ name: String) -> Bool { endingOf(name) != nil }

    /// The name without the ending of the archive, for the folder of its files.
    static func folderName(_ name: String) -> String {
        let stem = String(name.dropLast(endingOf(name)?.count ?? 0))
        return stem.isBlank ? name : stem
    }

    private static func endingOf(_ name: String) -> String? { (tars + [".zip", ".7z"] + packed).filter { name.hasSuffixIgnoreCase($0) }.max { $0.count < $1.count } }

    /// Extracts everything. Entries that point outside of the folder are refused, links are left out.
    /// - Returns: Number of extracted files.
    @discardableResult
    static func extract(_ archive: StorageFile, _ folder: StorageFolder, _ operation: Operation) throws -> Int {
        try operation.begin(t("Opening {0}", archive.name))
        guard let ending = endingOf(archive.name) else { throw UserException(t("{0} is not a readable archive.", archive.name)) }
        let output = Output(folder, operation)
        do {
            let source = try archive.open()
            try operation.guarded(CloseAction { source.close() }) { _ in
                switch ending {
                case ".zip": try unzip(source, output)
                case ".7z": try unpackSevenZip(source, output)
                case _ where tars.contains(ending): try untar(try decompressed(output.progress(source), ending), output)
                default: try output.write(folderName(archive.name), decompressed(output.progress(source), ending), archive.modified)
                }
            }
        } catch let problem as SavingProblem {
            throw problem.reason
        } catch let error where error is DataFormatException || error is EOFException {
            throw UserException(t("{0} is damaged or uses an unknown compression method.", archive.name), cause: error)
        }
        try operation.report(1, 1)
        return output.count
    }

    private static func passwordError() -> UserException { UserException(t("The archive is protected by a password. Extract it with an archive program.")) }

    private static func unzip(_ source: RandomSource, _ output: Output) throws {
        let archive = try ZipArchive(source)
        if archive.entries.contains(where: \.isEncrypted) { throw passwordError() }
        try output.prepare(archive.entries.map(\.size))
        for entry in archive.entries {
            if entry.isFolder {
                try output.folder(entry.name)
            } else if entry.isLink {
                output.skipLink(entry.name)
            } else {
                try use(archive.open(entry)) { try output.write(entry.name, $0, entry.time) }
            }
        }
    }

    private static func unpackSevenZip(_ source: RandomSource, _ output: Output) throws {
        let archive = try SevenZipArchive(source)
        if archive.isEncrypted { throw passwordError() }
        try output.prepare(archive.entries.map(\.size))
        while let (entry, content) = try archive.next() {
            if entry.isDeletion { continue }
            if entry.isFolder {
                try output.folder(entry.name)
            } else if entry.isLink {
                output.skipLink(entry.name)
            } else {
                try output.write(entry.name, content, entry.time)
            }
        }
    }

    private static func untar(_ stream: ByteInput, _ output: Output) throws {
        let input = BufferedInput(stream)
        let archive = TarInput(input)
        defer { archive.close() }
        while let entry = try archive.next() {
            switch entry.kind {
            case .folder: try output.folder(entry.name)
            case .link: output.skipLink(entry.name)
            case .file: try output.write(entry.name, archive, entry.time)
            case .other: continue
            }
        }
        // The checksum of a packed archive stands behind everything.
        _ = try input.skip(Int.max)
    }

    /// The content of a file with one of the endings for packed files, also ".tgz".
    private static func decompressed(_ stream: ByteInput, _ ending: String) throws -> ByteInput {
        if ending.hasSuffix("gz") { return try GzipInput(stream) }
        if ending.hasSuffix("bz2") { return try Bzip2Input(stream) }
        if ending.hasSuffix("xz") { return try XzInput(stream) }
        return stream
    }

    /// An error of the drive that takes the files. It is no fault of the archive.
    private struct SavingProblem: Error {
        let reason: Error
    }

    /// Reports how much of the archive was read.
    private final class ProgressInput: ByteInput {
        private let input: SourceInput
        private let total: Int
        private let operation: Operation

        init(_ source: RandomSource, _ operation: Operation) {
            input = source.asInput()
            total = source.size
            self.operation = operation
        }

        override func read(_ target: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
            let read = try input.read(target, count)
            try operation.report(input.position, total)
            return read
        }
    }

    private final class Output {
        private let target: StorageFolder
        private let writer: FolderWriter
        private let operation: Operation
        private var buffer = bytes(ArchiveExtractor.blockSize)
        private var total = 0
        private var done = 0

        /// True when the sizes of the entries give the progress.
        private var isMeasured = false
        private(set) var count = 0

        init(_ target: StorageFolder, _ operation: Operation) {
            self.target = target
            self.operation = operation
            writer = FolderWriter(target)
        }

        /// Looks for enough space.
        func prepare(_ sizes: [Int]) throws {
            for size in sizes {
                let (sum, isTooLarge) = total.addingReportingOverflow(size)
                if isTooLarge { throw DataFormatException("The sizes of the files are damaged.") }
                total = sum
            }
            isMeasured = true
            try target.requireSpace(total)
        }

        /// The complete archive as stream. These formats do not tell how much they contain, so the progress is the place in the archive.
        func progress(_ source: RandomSource) -> ByteInput { ProgressInput(source, operation) }

        func folder(_ name: String) throws { try autoreleasepool { _ = try saving { try writer.folder(Self.pathOf(name)) } } }

        func skipLink(_ name: String) { operation.log(t("{0} is a link and was left out.", name)) }

        func write(_ name: String, _ content: ByteInput, _ time: Int) throws {
            // Without a pool the temporary objects of the system would stay in memory until all files are extracted.
            try autoreleasepool { try writeFile(name, content, time) }
        }

        private func writeFile(_ name: String, _ content: ByteInput, _ time: Int) throws {
            let path = Self.pathOf(name)
            try operation.begin(t("Extracting {0}", FileNames.clean(path.substringAfterLast("/"))))
            let file = try saving { try writer.create(path) }
            defer { file.close() }
            var position = 0
            while true {
                try operation.throwIfCancelled()
                let read = try content.read(&buffer)
                if read < 0 { break }
                try saving { try file.target.write(position, buffer, offset: 0, count: read) }
                position += read
                done += read
                if isMeasured { try operation.report(done, max(1, total)) }
            }
            let saved = try saving { try file.commit() }
            if time > ArchiveExtractor.oldestTime { saved.setModified(time) }
            count += 1
        }

        /// TAR archives often begin their names with "./".
        private static func pathOf(_ name: String) -> String {
            name.replacingOccurrences(of: "\\", with: "/").components(separatedBy: "/").filter { $0 != "." }.joined(separator: "/")
        }

        @discardableResult
        private func saving<R>(_ block: () throws -> R) throws -> R {
            do {
                return try block()
            } catch let error as CancellationException {
                throw error
            } catch {
                throw SavingProblem(reason: error)
            }
        }
    }
}
