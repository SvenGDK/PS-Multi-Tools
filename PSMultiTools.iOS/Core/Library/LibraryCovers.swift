import Foundation

/// Finds a picture for the entries of a library: the icon in the backup or a cover from the internet. It can be used from several threads.
final class LibraryCovers: @unchecked Sendable {
    private let scanner: LibraryScanner
    private let cache: CoverCache
    private let ps5: Ps5Covers
    private let usesInternet: () -> Bool

    /// - Parameter usesInternet: Asked every time, because the user can switch it off.
    init(scanner: LibraryScanner, cache: CoverCache, ps5: Ps5Covers = Ps5Covers(), usesInternet: @escaping () -> Bool) {
        self.scanner = scanner
        self.cache = cache
        self.ps5 = ps5
        self.usesInternet = usesInternet
    }

    /// The picture as PNG, JPG or WebP, nil when there is none. Only fails when the job is cancelled.
    func find(_ entry: LibraryEntry, operation: Operation? = nil) throws -> [UInt8]? {
        let isOnline = usesInternet()
        let isOnlineBetter = entry.prefersOnlineCover
        if isOnline && isOnlineBetter, let picture = try online(entry.covers, operation) { return picture }
        if let picture = icon(entry) { return picture }
        if !isOnline { return nil }
        if !isOnlineBetter, let picture = try online(entry.covers, operation) { return picture }
        guard entry.console == .ps5, let address = try ps5.find(entry.id, operation: operation) else { return nil }
        return try online([address], operation)
    }

    /// Some servers send a page instead of an error, so not everything is a picture.
    private func online(_ addresses: [String], _ operation: Operation?) throws -> [UInt8]? {
        try cache.find(addresses, operation: operation).flatMap { try? Pictures.toDisplayable($0) }
    }

    private func icon(_ entry: LibraryEntry) -> [UInt8]? { try? scanner.readIcon(entry).map { try Pictures.toDisplayable($0) } }
}
