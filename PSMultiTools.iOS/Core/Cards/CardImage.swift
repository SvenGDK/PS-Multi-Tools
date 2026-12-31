import Foundation

/// The file system of a PS2 memory card in an image file: PCSX2 (.ps2), Open PS2 Loader (VMC), PS3 (.vm2) and images saved from a real card.
/// Only the parts that are needed are read. The file is not changed before ``commit()``.
final class CardImage {
    static let pageSize = 512
    static let pagesPerBlock = 16
    static let pagesPerCluster = 2
    static let clusterSize = pageSize * pagesPerCluster
    static let clustersPerBlock = pagesPerBlock / pagesPerCluster
    static let numbersPerPage = pageSize / 4
    static let erased: UInt8 = 0xFF
    static let magic = "Sony PS2 Memory Card Format "
    static let lastCluster = 0xFFFF_FFFF
    static let freeCluster = 0x7FFF_FFFF
    private static let inUse = 0x8000_0000
    private static let numbersPerCluster = clusterSize / 4
    private static let nameSize = 32
    private static let ps1Size = 128 << 10

    /// Clusters that are read or written together.
    private static let mostClusters = 256

    // Attributes of an entry.
    private static let exists = 0x8000
    private static let folder = 0x0020
    static let newFolder = 0x8427
    private static let newFile = 0x8497
    static let rootParent = 0xA426

    private let file: RandomSource
    private let pages: CardPages
    private let firstData: Int
    private let clusterCount: Int
    private let indirect: [Int]
    private var searchFrom = 0

    private init(_ file: RandomSource, _ pages: CardPages) throws {
        self.file = file
        self.pages = pages
        let head = try pages.read(0)
        if head.u16le(40) != Self.pageSize || head.u16le(42) != Self.pagesPerCluster { throw UserException(t("Memory cards with this page size are not supported.")) }
        let clusters = min(head.u32le(48), pages.count / Self.pagesPerCluster)
        firstData = head.u32le(52)
        indirect = (0..<32).map { head.u32le(80 + 4 * $0) }
        if firstData <= 0 || firstData >= clusters { throw UserException(t("The memory card image is damaged.")) }

        // The console uses only 1000 of every 1024 clusters, one more for the root folder. Blocks with errors are left out.
        let badBlocks = Set((0..<32).map { head.u32le(208 + 4 * $0) })
        let wanted = clusters / 1000 * 1000 + 1
        var end = firstData
        var found = 0
        while found < wanted && end < clusters {
            if !badBlocks.contains(end / Self.clustersPerBlock) { found += 1 }
            end += 1
        }
        clusterCount = min(end - firstData, head.u32le(56))
    }

    static func open(_ source: RandomSource, _ name: String) throws -> CardImage {
        let head = try source.readUpTo(0, pageSize)
        if source.size >= ps1Size && head.hasAt(0, "MC") { throw UserException(t("{0} is an image of a PS1 memory card. Only PS2 cards can be opened.", name)) }
        if !(1 << 20...512 << 20).contains(source.size) { throw UserException(t("{0} is not an image of a PS2 memory card.", name)) }
        if !head.hasAt(0, magic) { throw UserException(t("{0} is not an image of a PS2 memory card, or the card is not formatted.", name)) }
        // The card itself tells its size. The rest of a larger file is the error correction data.
        let wanted = head.u32le(48) * pagesPerCluster
        let hasEcc = source.size >= wanted * (pageSize + CardEcc.size)
        let count = hasEcc ? wanted : source.size / pageSize
        do {
            if count == 0 { throw UserException(t("The memory card image is damaged.")) }
            return try CardImage(source, CardPages(source, hasEcc, count))
        } catch let error as UserException {
            throw UserException(Texts.titled(name, error.message), cause: error)
        }
    }

    /// True when the file also stores the error correction data of the pages (528 instead of 512 bytes).
    var hasEcc: Bool { pages.hasEcc }

    /// Size of the card without error correction data.
    var size: Int { hasEcc ? pages.count * Self.pageSize : file.size }

    /// Size of a page in the file.
    var stride: Int { pages.stride }

    var pageCount: Int { pages.count }

    /// Free space in bytes.
    func freeSpace() throws -> Int { try freeClusters() * Self.clusterSize }

    /// Files and folders of a folder. "" is the root.
    func list(_ folder: String) throws -> [CardEntry] {
        guard let (parent, prefix) = try locate(folder), parent.isFolder else { throw Self.missingFolder(folder) }
        return try content(parent).map { CardEntry(path: CardPath.join(prefix, $0.name), isFolder: $0.isFolder, size: $0.isFolder ? nil : $0.length, modified: $0.modified) }
    }

    func readFile(_ path: String, _ output: ByteOutput, _ operation: Operation) throws {
        guard let entry = try find(path), !entry.isFolder else { throw UserException(t("The file {0} is not on the memory card.", path)) }
        let needed = clustersOf(entry.length)
        let clusters = try chain(entry.cluster, most: needed + 1)
        if clusters.count < needed { throw UserException(t("The file {0} on the memory card is damaged.", path)) }
        let clusterStride = Self.pagesPerCluster * pages.stride
        var buffer = bytes(min(Self.mostClusters, max(1, needed)) * clusterStride)
        var left = entry.length
        var i = 0
        while i < needed {
            try operation.throwIfCancelled()
            // Neighbours are read together.
            var count = 1
            while count < Self.mostClusters && i + count < needed && clusters[i + count] == clusters[i] + count { count += 1 }
            try file.readFully(pageOf(clusters[i]) * pages.stride, &buffer, offset: 0, count: count * clusterStride)
            for page in 0..<count * Self.pagesPerCluster {
                let part = min(left, Self.pageSize)
                try output.write(buffer, page * pages.stride, part)
                left -= part
            }
            i += count
        }
    }

    /// Has to be called before the first change.
    func begin(_ change: CardJournal.Change) { pages.change = change }

    /// Writes a file into a folder that exists. A file with the same name is replaced.
    func writeFile(_ path: String, _ content: RandomSource, _ time: Date, _ operation: Operation) throws {
        let (folder, name) = CardPath.split(path)
        try CardPath.checkName(name)
        let existing = try find(path)
        if let existing, existing.isFolder { throw UserException(t("{0} is already a folder on the memory card.", name)) }
        let size = content.size
        let clusters = clustersOf(size)
        let freed = try existing.map { try onlyIn($0).clusters.count } ?? 0
        // The folder itself may need one more cluster for its list.
        if try clusters + 1 > freeClusters() + freed {
            throw UserException(t("The memory card does not have enough space for {0}. Needed: {1}, free: {2}.", name, ByteSize.format(size), ByteSize.format(try freeSpace())))
        }
        if let existing { try remove(existing) }
        let first = try writeContent(content, size, clusters, operation)
        _ = try addEntry(requireFolder(folder), name, Self.newFile, size, first, time)
    }

    /// Returns the first cluster of the content.
    private func writeContent(_ content: RandomSource, _ size: Int, _ clusters: Int, _ operation: Operation) throws -> Int {
        var buffer = bytes(min(Self.mostClusters, max(1, clusters)) * Self.clusterSize)
        var page = bytes(pages.stride)
        var first = Self.lastCluster
        var before = -1
        for i in 0..<clusters {
            let inside = i % Self.mostClusters * Self.clusterSize
            if inside == 0 {
                try operation.throwIfCancelled()
                let position = i * Self.clusterSize
                let count = min(buffer.count, size - position)
                try content.readFully(position, &buffer, offset: 0, count: count)
                for k in count..<buffer.count { buffer[k] = 0 }
            }
            let cluster = try allocate()
            for half in 0..<Self.pagesPerCluster {
                page.put(0, buffer, from: inside + half * Self.pageSize, count: Self.pageSize)
                if hasEcc { CardEcc.update(&page, 0) }
                try pages.write(pageOf(cluster) + half, page)
            }
            if before < 0 { first = cluster } else { try setFat(before, cluster | Self.inUse) }
            before = cluster
        }
        return first
    }

    func createFolder(_ path: String, _ time: Date) throws {
        let (folder, name) = CardPath.split(path)
        try CardPath.checkName(name)
        if try find(path) != nil { throw UserException(t("{0} is already on the memory card.", name)) }
        if try freeClusters() < 2 { throw UserException(t("The memory card is full.")) }
        // The folder above is searched afterwards. On a damaged card it can be lost now, because its cluster was marked as free.
        let cluster = try allocateEmpty()
        let parent = try requireFolder(folder)
        let index = try addEntry(parent, name, Self.newFolder, 2, cluster, time)
        // "." points to the entry of the folder, ".." to the entry of the folder above.
        guard let above = try firstEntry(parent) else { throw UserException(t("The memory card image is damaged.")) }
        try pages.edit(pageOf(cluster)) { Self.writeEntry(&$0, ".", Self.newFolder, 0, parent.cluster, index, time) }
        try pages.edit(pageOf(cluster) + 1) { Self.writeEntry(&$0, "..", Self.newFolder, 0, above.cluster, above.parent, time) }
    }

    /// Deletes a file, or a folder with everything inside.
    func delete(_ path: String) throws {
        if CardPath.clean(path).isEmpty { throw UserException(t("The root folder cannot be deleted.")) }
        guard let entry = try find(path) else { throw UserException(t("{0} is not on the memory card.", path)) }
        try remove(entry)
    }

    /// Writes the changes into the file.
    func commit() throws { try pages.commit() }

    /// Size of an image of this card.
    func imageSize(_ withEcc: Bool) -> Int { withEcc == hasEcc ? usedSize : pages.count * CardPages.strideOf(withEcc) }

    /// Size of this image without data behind its last page.
    private var usedSize: Int { hasEcc ? pages.count * pages.stride : file.size }

    /// Writes the complete card with or without error correction data.
    func writeImage(_ output: ByteOutput, _ withEcc: Bool, _ operation: Operation) throws {
        if withEcc == hasEcc { return try file.copyTo(output, operation, position: 0, count: usedSize) }
        var source = bytes(Self.mostClusters * Self.pagesPerCluster * pages.stride)
        var page = bytes(Self.pageSize + CardEcc.size)
        var number = 0
        while number < pages.count {
            try operation.report(number * pages.stride, pages.count * pages.stride)
            let count = min(Self.mostClusters * Self.pagesPerCluster, pages.count - number)
            try file.readFully(number * pages.stride, &source, offset: 0, count: count * pages.stride)
            for i in 0..<count {
                page.put(0, source, from: i * pages.stride, count: Self.pageSize)
                if withEcc { CardEcc.updateUnlessErased(&page, 0) }
                try output.write(page, 0, CardPages.strideOf(withEcc))
            }
            number += count
        }
    }

    // MARK: Entries

    private struct Entry {
        let name: String
        let mode: Int
        let length: Int
        let cluster: Int
        let parent: Int
        /// The eight bytes for the time of the last change.
        let time: Int
        /// Number of the page that holds the entry.
        let page: Int

        var isUsed: Bool { mode & CardImage.exists != 0 }
        var isFolder: Bool { mode & CardImage.folder != 0 }
        var modified: Date? { CardImage.dateOf(time) }
    }

    /// The root folder. Its own entry "." holds the number of its entries.
    private func root() throws -> Entry { try readEntry(pageOf(0), cluster: 0) }

    private func find(_ path: String) throws -> Entry? { try locate(path)?.entry }

    /// The entry at a path, and the path with the upper and lower case letters that are on the card.
    private func locate(_ path: String) throws -> (entry: Entry, path: String)? {
        var current = try root()
        var real = ""
        for part in CardPath.parts(path) {
            if !current.isFolder { return nil }
            // The console tells "a" and "A" apart. So the same name counts first, and then one with other letters.
            var next: Entry?
            try visitContent(current) { entry in
                if entry.name == part {
                    next = entry
                    return false
                }
                if next == nil && entry.name.equalsIgnoreCase(part) { next = entry }
                return true
            }
            guard let next else { return nil }
            current = next
            real = CardPath.join(real, next.name)
        }
        return (current, real)
    }

    private func requireFolder(_ path: String) throws -> Entry {
        guard let entry = try find(path), entry.isFolder else { throw Self.missingFolder(path) }
        return entry
    }

    private static func missingFolder(_ path: String) -> UserException { UserException(t("The folder {0} is not on the memory card.", path)) }

    /// Goes through the entries of a folder until the block returns false. The allocation table is only read as far as that needs it.
    private func visitEntries(_ folder: Entry, _ block: (Entry) throws -> Bool) throws {
        var cluster = folder.cluster
        var index = 0
        while cluster < clusterCount && index < clusterCount * Self.pagesPerCluster {
            for half in 0..<Self.pagesPerCluster {
                if index >= folder.length { return }
                index += 1
                if try !block(readEntry(pageOf(cluster) + half)) { return }
            }
            cluster = try next(cluster)
        }
    }

    /// Goes through the files and folders in a folder. The first two entries are the folder itself and the one above.
    private func visitContent(_ folder: Entry, _ block: (Entry) throws -> Bool) throws {
        var index = 0
        try visitEntries(folder) { entry in
            index += 1
            return try index <= 2 || !entry.isUsed || block(entry)
        }
    }

    private func entries(_ folder: Entry) throws -> [Entry] {
        var all: [Entry] = []
        try visitEntries(folder) {
            all.append($0)
            return true
        }
        return all
    }

    private func content(_ folder: Entry) throws -> [Entry] { try entries(folder).dropFirst(2).filter(\.isUsed) }

    private func firstEntry(_ folder: Entry) throws -> Entry? {
        var first: Entry?
        try visitEntries(folder) {
            first = $0
            return false
        }
        return first
    }

    private func pageOf(_ cluster: Int) -> Int { (firstData + cluster) * Self.pagesPerCluster }

    private func readEntry(_ page: Int, cluster: Int? = nil) throws -> Entry {
        let data = try pages.read(page)
        let name = data.zeroTerminated(64, Self.nameSize, encoding: .isoLatin1)
        let length = min(data.u32le(4), Int(Int32.max))
        return Entry(name: name, mode: data.u16le(0), length: length, cluster: cluster ?? data.u32le(16), parent: data.u32le(20), time: data.i64le(24), page: page)
    }

    /// Uses a free entry of the folder or makes the folder longer. Returns the number of the entry in the folder.
    private func addEntry(_ folder: Entry, _ name: String, _ mode: Int, _ length: Int, _ cluster: Int, _ time: Date) throws -> Int {
        let entries = try entries(folder)
        if entries.count < 2 { throw UserException(t("The memory card image is damaged.")) }
        // The length of a folder is in its entry in the folder above. The root keeps it in its own first entry.
        let index = entries.indices.first { $0 >= 2 && !entries[$0].isUsed } ?? entries.count
        let page = index < entries.count ? entries[index].page : try lengthen(folder, index)
        pages.replace(page) { Self.writeEntry(&$0, name, mode, length, cluster, 0, time) }
        try pages.edit(folder.page) { Self.writeTime(&$0, 24, time) }
        return index
    }

    /// Makes room for one more entry and returns its page.
    private func lengthen(_ folder: Entry, _ index: Int) throws -> Int {
        let clusters = try chain(folder.cluster)
        let cluster: Int
        if index / Self.pagesPerCluster < clusters.count {
            cluster = clusters[index / Self.pagesPerCluster]
        } else {
            cluster = try allocateEmpty()
            try setFat(clusters.last!, cluster | Self.inUse)
        }
        try pages.edit(folder.page) { $0.putI32le(4, index + 1) }
        return pageOf(cluster) + index % Self.pagesPerCluster
    }

    private func remove(_ entry: Entry) throws {
        let lost = try onlyIn(entry)
        for gone in lost.entries + [entry] { try pages.edit(gone.page) { $0.putU16le(0, gone.mode & ~Self.exists) } }
        for cluster in lost.clusters { try setFat(cluster, getFat(cluster) & ~Self.inUse) }
        searchFrom = 0
    }

    /// The clusters and entries that nobody reaches without this entry. Free MC Boot stores one program under several names, and on a damaged card two entries can
    /// lead to the same folder. The data has to stay until the last of them is deleted.
    private func onlyIn(_ entry: Entry) throws -> (clusters: [Int], entries: [Entry]) {
        var isKnown = [Bool](repeating: false, count: clusterCount)
        var knownPages: Set<Int> = [entry.page]
        _ = try follow(root(), &isKnown, &knownPages)
        return try follow(entry, &isKnown, &knownPages)
    }

    /// All clusters of a file, or of a folder with everything inside. What is known already is left out, so a folder that contains itself has an end, too.
    private func follow(_ start: Entry, _ isKnown: inout [Bool], _ knownPages: inout Set<Int>) throws -> (clusters: [Int], entries: [Entry]) {
        var clusters: [Int] = []
        var entries: [Entry] = []
        var waiting = [start]
        while let entry = waiting.popLast() {
            for cluster in try chain(entry.cluster) where !isKnown[cluster] {
                isKnown[cluster] = true
                clusters.append(cluster)
            }
            if !entry.isFolder { continue }
            for child in try content(entry) where knownPages.insert(child.page).inserted {
                entries.append(child)
                waiting.append(child)
            }
        }
        return (clusters, entries)
    }

    // MARK: Clusters

    private func clustersOf(_ size: Int) -> Int { (size + Self.clusterSize - 1) / Self.clusterSize }

    /// The clusters of a file or folder, or only the first ones. A chain with an error ends early.
    private func chain(_ first: Int, most: Int = Int.max) throws -> [Int] {
        var clusters: [Int] = []
        var current = first
        while current < clusterCount && clusters.count < clusterCount {
            clusters.append(current)
            if clusters.count == most { break }
            current = try next(current)
        }
        return clusters
    }

    /// The cluster that follows in a file or folder. Its end and an error in the table lead to a number that no cluster has.
    private func next(_ cluster: Int) throws -> Int {
        let value = try getFat(cluster)
        return value == Self.lastCluster || value & Self.inUse == 0 ? Self.lastCluster : value & ~Self.inUse
    }

    /// Position of the value of a cluster in the allocation table.
    private func fatPlace(_ cluster: Int) throws -> Int {
        let table = cluster / Self.numbersPerCluster
        let place = indirect[table / Self.numbersPerCluster] * Self.clusterSize + 4 * (table % Self.numbersPerCluster)
        let end = pages.count * Self.pageSize
        let fat = place <= end - 4 ? try pages.read(place / Self.pageSize).u32le(place % Self.pageSize) : Int.max
        if fat >= end / Self.clusterSize { throw UserException(t("The allocation table of the memory card is damaged.")) }
        return fat * Self.clusterSize + 4 * (cluster % Self.numbersPerCluster)
    }

    private func getFat(_ cluster: Int) throws -> Int {
        let place = try fatPlace(cluster)
        return try pages.read(place / Self.pageSize).u32le(place % Self.pageSize)
    }

    private func setFat(_ cluster: Int, _ value: Int) throws {
        let place = try fatPlace(cluster)
        try pages.edit(place / Self.pageSize) { $0.putI32le(place % Self.pageSize, value) }
    }

    private func freeClusters() throws -> Int {
        var free = 0
        for start in Swift.stride(from: 0, to: clusterCount, by: Self.numbersPerPage) {
            // The values of neighbours are in the same page.
            let table = try pages.read(fatPlace(start) / Self.pageSize)
            for i in 0..<min(Self.numbersPerPage, clusterCount - start) where table[i * 4 + 3] < 0x80 { free += 1 }
        }
        return free
    }

    private func allocate() throws -> Int {
        for i in Swift.stride(from: searchFrom, to: clusterCount, by: 1) {
            if try getFat(i) & Self.inUse != 0 { continue }
            try setFat(i, Self.lastCluster)
            searchFrom = i + 1
            return i
        }
        throw UserException(t("The memory card is full."))
    }

    /// A cluster for the list of a folder.
    private func allocateEmpty() throws -> Int {
        let cluster = try allocate()
        for half in 0..<Self.pagesPerCluster { pages.replace(pageOf(cluster) + half) { _ in } }
        return cluster
    }

    // MARK: Content of a page

    /// The times on a card have no zone. The console and the adaptor store them in UTC.
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()

    /// Fills a page with an entry.
    static func writeEntry(_ page: inout [UInt8], _ name: String, _ mode: Int, _ length: Int, _ cluster: Int, _ parent: Int, _ time: Date) {
        for i in 0..<pageSize { page[i] = 0 }
        page.putU16le(0, mode)
        page.putI32le(4, length)
        writeTime(&page, 8, time)
        page.putI32le(16, cluster)
        page.putI32le(20, parent)
        writeTime(&page, 24, time)
        page.put(64, name.latin1)
    }

    /// Unused byte, second, minute, hour, day, month, year (two bytes).
    private static func dateOf(_ time: Int) -> Date? {
        func byte(_ number: Int) -> Int { time >> (number * 8) & 0xFF }
        let (year, month, day, hour, minute, second) = (time >> 48 & 0xFFFF, byte(5), byte(4), byte(3), byte(2), byte(1))
        if !(1971...2199).contains(year) || !(1...12).contains(month) || !(1...31).contains(day) || hour > 23 || minute > 59 || second > 59 { return nil }
        // The calendar makes the 1st March of the 30th February.
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)),
              calendar.component(.day, from: date) == day else { return nil }
        return date
    }

    private static func writeTime(_ data: inout [UInt8], _ offset: Int, _ time: Date) {
        let time = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: time)
        data[offset] = 0
        data[offset + 1] = UInt8(time.second!)
        data[offset + 2] = UInt8(time.minute!)
        data[offset + 3] = UInt8(time.hour!)
        data[offset + 4] = UInt8(time.day!)
        data[offset + 5] = UInt8(time.month!)
        data.putU16le(offset + 6, time.year!)
    }
}
