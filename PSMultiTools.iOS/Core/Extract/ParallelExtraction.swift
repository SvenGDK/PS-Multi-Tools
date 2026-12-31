import Foundation

/// A file in a package. The path has "/" between the folders, for example "sce_sys/param.json".
struct PackedFile: Hashable {
    let path: String
    let size: Int
}

/// A file that was packed in a way that nobody can read any more. The other files of the package are fine.
struct UnreadableFileException: Error {}

/// A file that can be extracted.
struct PackedSource {
    let path: String

    /// Nil when only `open` can tell it.
    let size: Int?

    /// Place in the image. Files are read in this order, because the next bytes of a drive are the fastest ones.
    let place: Int

    /// Gives its content. It is called in one of the threads that read.
    let open: () throws -> RandomSource
}

extension Sequence where Element == Int {
    /// The sum of sizes that are not negative. Sizes from damaged files can be anything, so a sum that is too large stays at the largest number.
    func sumOfSizes() -> Int { reduce(0) { $1 > Int.max - $0 ? Int.max : $0 + $1 } }
}

/// Extracts files. Up to eight threads read them, because this means to decrypt and decompress, which takes longer than writing. The calling thread writes
/// everything in the right order. An error ends the extraction at its file, and all files in front of it are complete. One object is for one list of files.
final class ParallelExtraction {
    private static let mostThreads = 8
    private static let groupSize = 1 << 20

    /// Without a limit a million empty files would be one group.
    private static let mostParts = 1024

    /// A file from its first part to its last one.
    private final class OpenFile: @unchecked Sendable {
        let file: PackedSource
        private let lock = NSLock()
        private var opened: RandomSource?

        /// Only for the calling thread.
        var isUnreadable = false

        init(_ file: PackedSource) { self.file = file }

        /// The first thread that needs the content opens the file.
        func source() throws -> RandomSource {
            lock.lock()
            defer { lock.unlock() }
            if let opened { return opened }
            let source = try file.open()
            opened = source
            return source
        }

        func size() throws -> Int { try file.size ?? source().size }

        func close() {
            lock.lock()
            let old = opened
            lock.unlock()
            old?.close()
        }
    }

    private struct Part {
        let file: OpenFile
        let position: Int
        let count: Int
        let isLast: Bool
        var error: Error?

        /// Bytes of a file that nobody can read. They count as finished with this part.
        var skipped = 0

        /// Place in the memory of the group.
        var offset = 0
    }

    /// Cuts files into parts. Large files have several ones, which start at a multiple of the part size, like the packed blocks.
    private struct Parts {
        private let files: [PackedSource]
        private var next = 0
        private var open: OpenFile?
        private var size = 0
        private var position = 0

        init(_ files: [PackedSource]) { self.files = files }

        mutating func take() -> Part? {
            if open == nil {
                if next == files.count { return nil }
                let file = OpenFile(files[next])
                next += 1
                do {
                    size = try max(0, file.size())
                } catch {
                    // The files in front of this one have to be written first.
                    return Part(file: file, position: 0, count: 0, isLast: true, error: error)
                }
                position = 0
                open = file
            }
            guard let file = open else { return nil }
            // A damaged size can be far too large, so the rest of a file that nobody can read is left out.
            let count = file.isUnreadable ? 0 : min(ParallelExtraction.groupSize, size - position)
            let isLast = file.isUnreadable || size - position <= count
            let part = Part(file: file, position: position, count: count, isLast: isLast, skipped: file.isUnreadable ? size - position : 0)
            position += count
            if isLast { open = nil }
            return part
        }
    }

    /// The work for one thread: a part of a large file or some small files.
    private final class Group: @unchecked Sendable {
        let data = Memory(ParallelExtraction.groupSize)
        var parts: [Part] = []
        fileprivate var isDone = false
    }

    /// The groups that wait for a thread, and the threads.
    private final class Line: @unchecked Sendable {
        private let condition = NSCondition()
        private let most: Int
        private var waiting: [Group] = []
        private var threads = 0
        private var isOver = false

        init(_ most: Int) { self.most = most }

        var isStopped: Bool {
            condition.lock()
            defer { condition.unlock() }
            return isOver
        }

        /// Gives a group to the next free thread.
        func add(_ group: Group, _ work: @escaping (Group) -> Void) {
            condition.lock()
            group.isDone = false
            waiting.append(group)
            let isNew = threads < most
            if isNew { threads += 1 }
            condition.broadcast()
            condition.unlock()
            if isNew { startThread("Extraction") { self.run(work) } }
        }

        private func run(_ work: (Group) -> Void) {
            condition.lock()
            while true {
                while waiting.isEmpty && !isOver { condition.wait() }
                if isOver { break }
                let group = waiting.removeFirst()
                condition.unlock()
                autoreleasepool { work(group) }
                condition.lock()
                group.isDone = true
                condition.broadcast()
            }
            threads -= 1
            condition.broadcast()
            condition.unlock()
        }

        /// False when the group is not finished after a tenth of a second.
        func wait(_ group: Group) -> Bool {
            let end = Date(timeIntervalSinceNow: 0.1)
            condition.lock()
            defer { condition.unlock() }
            while !group.isDone { if !condition.wait(until: end) { return group.isDone } }
            return true
        }

        /// Lets the threads end after the block they are working on. A drive that does not answer cannot hold up the job, so the result can be false: some of them
        /// are still working then.
        func stop() -> Bool {
            let end = Date(timeIntervalSinceNow: 1)
            condition.lock()
            defer { condition.unlock() }
            isOver = true
            waiting = []
            condition.broadcast()
            while threads > 0 { if !condition.wait(until: end) { return threads == 0 } }
            return true
        }
    }

    /// Bytes that are finished.
    private(set) var done = 0

    /// Number of written files.
    private(set) var written = 0

    /// The file that was written last.
    private(set) var lastFile: StorageFile?

    /// Paths of the files that nobody can read any more.
    private(set) var unreadable: [String] = []

    private let operation: Operation
    private let total: Int
    private let create: (PackedSource) throws -> PendingFile
    private var target: PendingFile?

    /// - Parameters:
    ///   - total: Bytes for the progress.
    ///   - create: Creates the target of a file.
    init(operation: Operation, total: Int, create: @escaping (PackedSource) throws -> PendingFile) {
        self.operation = operation
        self.total = total
        self.create = create
    }

    func run(_ files: [PackedSource]) throws {
        let threads = min(Self.mostThreads, max(1, ProcessInfo.processInfo.activeProcessorCount))
        let line = Line(threads)
        let operation = operation
        // One group is written while each thread works on one and has the next one waiting.
        var groups: [Group] = []
        let most = 2 * threads + 1
        var parts = Parts(files.sortedBy { $0.place })
        var next = parts.take()
        var started = 0
        var finished = 0
        defer {
            // After an error some files are still open.
            if line.stop() { for group in groups { group.parts.forEach { $0.file.close() } } }
            next?.file.close()
            target?.close()
        }
        while true {
            while next != nil && started - finished < most {
                if started < most { groups.append(Group()) }
                let group = groups[started % most]
                group.parts.removeAll(keepingCapacity: true)
                var used = 0
                while var part = next, part.count <= Self.groupSize - used, group.parts.count < Self.mostParts {
                    part.offset = used
                    used += part.count
                    group.parts.append(part)
                    next = parts.take()
                }
                line.add(group) { Self.read($0, line, operation) }
                started += 1
            }
            if finished == started { return }
            let group = groups[finished % most]
            while !line.wait(group) { try operation.throwIfCancelled() }
            try operation.throwIfCancelled()
            try autoreleasepool { for part in group.parts { try write(part, group.data) } }
            finished += 1
        }
    }

    private static func read(_ group: Group, _ line: Line, _ operation: Operation) {
        for i in group.parts.indices {
            let part = group.parts[i]
            // The calling thread looks at the same marks before it uses the data.
            if line.isStopped || operation.isCancelled { return }
            if part.error != nil || part.count == 0 { continue }
            do {
                try part.file.source().readFully(part.position, group.data.start + part.offset, part.count)
            } catch {
                group.parts[i].error = error
                if !(error is UnreadableFileException) { return }
            }
        }
    }

    private func write(_ part: Part, _ data: Memory) throws {
        let open = part.file
        if let error = part.error, !(error is UnreadableFileException) {
            throw error is EOFException ? UserException(t(mark("LibProsperoPkg", "{0} is not completely in the package."), open.file.path), cause: error) : error
        }
        if part.position == 0 { try operation.report(done, total, text: t("Extracting {0}", open.file.path)) }
        if part.error != nil && !open.isUnreadable {
            open.isUnreadable = true
            unreadable.append(open.file.path)
            target?.close()
            target = nil
        }
        if !open.isUnreadable {
            let file = try target ?? create(open.file)
            target = file
            if part.count > 0 { try file.target.write(part.position, data.start + part.offset, part.count) }
        }
        done = [done, part.count, part.skipped].sumOfSizes()
        try operation.report(done, total)
        if !part.isLast { return }
        open.close()
        if open.isUnreadable { return }
        lastFile = try target?.commit()
        target = nil
        written += 1
    }
}
