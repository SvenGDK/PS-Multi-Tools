import Foundation

/// Makes a change of a card image complete or not at all. A file that the user has chosen in another app cannot be replaced by a complete new one, so the changed
/// pages are written into it. Before that they are saved in a private folder of the app. When the app ends in the middle, ``finish(_:)`` writes them again.
///
///     header   24 bytes  "PSMTCARD", size of the image (8), size of a page (4), number of pages (4)
///     pages              number (4), old content, new content
final class CardJournal {
    private static let magic = "PSMTCARD"
    private static let ending = ".card"
    private static let headerSize = 24

    /// Saved changes for images that never came back.
    private static let mostSaved = 10

    /// Folders that were looked through since the app was started.
    private static let cleaned = Atomic<Set<String>>([])

    private let folder: StorageFolder
    private let place: String

    /// - Parameter location: Place of the image in words. Two images can have the same one, because other apps only tell the name of a file.
    init(_ folder: StorageFolder, _ location: String) throws {
        self.folder = folder
        place = sha256(location.utf8Bytes).toHex(0, 8)
        // Files that were not complete when the app ended. At the first use in a run of the app nothing else can need them.
        if Self.cleaned.run({ $0.insert(folder.location).inserted }) {
            for entry in try folder.list() where entry.name.hasSuffix(".part") { quietly { try entry.delete() } }
        }
    }

    private static func recordSize(_ stride: Int) -> Int { 4 + 2 * stride }

    /// New content for pages of an image. It gets there with ``commit()``.
    final class Change: Closeable {
        private let image: RandomTarget
        private let stride: Int
        private let file: PendingFile
        private let output: TargetOutput
        private var record: [UInt8]
        private var numbers: [Int]
        private var count = 0

        /// - Parameter pageCount: Number of pages of the image.
        init(_ journal: CardJournal, _ image: RandomTarget, _ stride: Int, _ pageCount: Int) throws {
            self.image = image
            self.stride = stride
            file = try journal.folder.create("\(currentTime)-\(String(DispatchTime.now().uptimeNanoseconds, radix: 36))-\(journal.place)\(CardJournal.ending)")
            output = TargetOutput(file.target, start: CardJournal.headerSize)
            record = bytes(CardJournal.recordSize(stride))
            numbers = [Int](repeating: -1, count: pageCount)
        }

        private func positionOf(_ page: Int) -> Int { CardJournal.headerSize + numbers[page] * record.count }

        /// Saves the new content of a page. When the same page comes again, the last content counts.
        func put(_ page: Int, _ old: [UInt8], _ new: [UInt8]) throws {
            if numbers[page] < 0 {
                numbers[page] = count
                count += 1
            }
            if output.position != positionOf(page) { try output.seek(positionOf(page)) }
            record.putI32le(0, page)
            record.put(4, old, count: stride)
            record.put(4 + stride, new, count: stride)
            try output.write(record)
        }

        /// The saved content of a page, nil when there is none.
        func read(_ page: Int) throws -> [UInt8]? {
            if numbers[page] < 0 { return nil }
            try output.flush()
            return try file.target.readAt(positionOf(page) + 4 + stride, stride)
        }

        /// Writes all pages into the image.
        func commit() throws {
            if count == 0 { return }
            var header = bytes(CardJournal.headerSize)
            header.put(0, CardJournal.magic.latin1)
            header.putI64le(8, image.size)
            header.putI32le(16, stride)
            header.putI32le(20, count)
            try output.seek(0)
            try output.write(header)
            try output.flush()
            let saved = try file.commit()
            try use(saved.open()) { try Saved($0, image.size, stride, count).writeTo(image) }
            quietly { try saved.delete() }
        }

        func close() { file.close() }
    }

    /// Completes a change that was interrupted while it was written into the image.
    func finish(_ image: StorageFile) throws {
        let saved = try folder.list().filter { $0.name.hasSuffix(Self.ending) }.sorted { $0.name > $1.name }
        for (i, entry) in saved.enumerated() {
            guard i < Self.mostSaved, let file = entry as? StorageFile, try !isDone(file, image) else {
                quietly { try entry.delete() }
                continue
            }
        }
    }

    /// True when the saved change is not needed any more.
    private func isDone(_ file: StorageFile, _ image: StorageFile) throws -> Bool {
        try use(file.open()) { source in
            guard let saved = try Self.open(source) else { return true }
            switch try use(image.open(), { try saved.stateOf($0) }) {
            case .other: return false
            // Nothing was written yet. The card is as before the change and stays so. In a copy of the image nothing has to be done.
            case .before: return file.name.contains(place)
            case .begun:
                try use(image.edit()) { try saved.writeTo($0) }
                return true
            case .complete: return true
            }
        }
    }

    /// Nil for damaged files.
    private static func open(_ source: RandomSource) throws -> Saved? {
        let header = try source.readUpTo(0, headerSize)
        if header.count < headerSize || !header.hasAt(0, magic) { return nil }
        let stride = header.i32le(16)
        let count = header.i32le(20)
        if !(CardImage.pageSize...CardImage.pageSize + CardEcc.size).contains(stride) || source.size != headerSize + count * recordSize(stride) { return nil }
        return Saved(source, header.i64le(8), stride, count)
    }

    /// What an image has to do with a saved change.
    private enum State { case other, before, begun, complete }

    /// The pages of a complete file.
    private struct Saved {
        private let source: RandomSource
        private let imageSize: Int
        private let stride: Int
        private let count: Int

        init(_ source: RandomSource, _ imageSize: Int, _ stride: Int, _ count: Int) {
            self.source = source
            self.imageSize = imageSize
            self.stride = stride
            self.count = count
        }

        /// Goes through the pages until the block returns false.
        private func visit(_ block: (_ page: Int, _ record: [UInt8]) throws -> Bool) throws {
            let input = BufferedInput(source.asInput(position: CardJournal.headerSize), size: 1 << 18)
            var record = bytes(CardJournal.recordSize(stride))
            for _ in 0..<count {
                try input.readFully(&record)
                if try !block(record.i32le(0), record) { return }
            }
        }

        func writeTo(_ image: RandomTarget) throws {
            let writer = PageWriter(image, stride)
            try visit { page, record in
                let place = try writer.next(page)
                writer.buffer.put(place, record, from: 4 + stride, count: stride)
                return true
            }
            try writer.flush()
        }

        func stateOf(_ image: RandomSource) throws -> State {
            if image.size != imageSize { return .other }
            var isOther = false
            var isBegun = false
            var isComplete = true
            try visit { number, record in
                let page = try image.readUpTo(number * stride, stride)
                if page.count < stride {
                    isOther = true
                    return false
                }
                // The app can end in the middle of a page. Then its first part is new and the rest is old.
                let new = same(page, record, 4 + stride, 0)
                if new < stride { isComplete = false }
                if same(page, record, 4, 0) < stride {
                    isOther = same(page, record, 4, new) < stride
                    isBegun = true
                }
                return !isOther
            }
            return isOther ? .other : !isBegun ? .before : isComplete ? .complete : .begun
        }

        /// Compares from a position on and returns the position of the first difference.
        private func same(_ page: [UInt8], _ record: [UInt8], _ offset: Int, _ from: Int) -> Int {
            var i = from
            while i < page.count && page[i] == record[offset + i] { i += 1 }
            return i
        }
    }
}
