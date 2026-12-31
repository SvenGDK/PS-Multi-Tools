import SwiftUI

/// Loads the covers of the library when they become visible. The last ones stay in the memory, all of them in the caches of the app.
@MainActor @Observable
final class CoverLoader {
    /// Pixels of the longer side. This is enough for a tile on every screen.
    private nonisolated static let side = 512

    /// Changes when the visible tiles have to look for their covers again.
    private(set) var version = 0
    @ObservationIgnored private let covers: LibraryCovers
    /// The setting for other threads.
    @ObservationIgnored private let usesInternet: Atomic<Bool>
    @ObservationIgnored private let queue = OperationQueue()
    @ObservationIgnored private let pictures = NSCache<NSString, CGImage>()
    @ObservationIgnored private var withoutPicture: Set<NSString> = []

    init(_ scanner: LibraryScanner, _ folder: DiskFolder) {
        let usesInternet = Atomic(true)
        self.usesInternet = usesInternet
        covers = LibraryCovers(scanner: scanner, cache: CoverCache(folder: folder)) { usesInternet.value }
        queue.maxConcurrentOperationCount = 4
        queue.qualityOfService = .userInitiated
        pictures.totalCostLimit = Int(min(ProcessInfo.processInfo.physicalMemory / 24, 256 << 20))
    }

    /// What decides about the cover. More than the place, because another game can take the place of a file.
    private static func keyOf(_ entry: LibraryEntry) -> NSString { [entry.key, entry.id, entry.title, entry.data?.coverUrl ?? ""].joined(separator: "\n") as NSString }

    /// The cover when it is in the memory.
    func known(_ entry: LibraryEntry) -> CGImage? { pictures.object(forKey: Self.keyOf(entry)) }

    /// Looks for all covers again, for example after the network was away.
    func reset() {
        withoutPicture = []
        version += 1
    }

    /// Nil when there is no cover, and when the user has scrolled on. The place in the queue belongs to the covers that are visible now.
    func load(_ entry: LibraryEntry) async -> CGImage? {
        let isOnline = AppHost.shared.settings.current.loadsCovers
        if isOnline != usesInternet.value {
            usesInternet.value = isOnline
            withoutPicture = []
        }
        let key = Self.keyOf(entry)
        if let known = pictures.object(forKey: key) { return known }
        if withoutPicture.contains(key) { return nil }
        let covers = covers, queue = queue, operation = Operation()
        let result: Result<CGImage?, Error> = await withTaskCancellationHandler {
            await withCheckedContinuation { next in
                queue.addOperation {
                    next.resume(returning: Result {
                        try operation.throwIfCancelled()
                        return try covers.find(entry, operation: operation).flatMap { Bitmaps.decode($0, Self.side) }
                    })
                }
            }
        } onCancel: {
            operation.cancel()
        }
        guard case let .success(picture) = result else { return nil }
        if let picture { pictures.setObject(picture, forKey: key, cost: picture.bytesPerRow * picture.height) } else { withoutPicture.insert(key) }
        return picture
    }
}

/// The cover on a plate, or the first letters of the title.
struct CoverView: View {
    private let covers: CoverLoader
    private let entry: LibraryEntry
    @State private var picture: CGImage?

    init(_ covers: CoverLoader, _ entry: LibraryEntry) {
        self.covers = covers
        self.entry = entry
        _picture = State(initialValue: covers.known(entry))
    }

    /// The task starts again for another entry and when the covers are looked for again.
    private struct Wanted: Equatable {
        let entry: LibraryEntry
        let version: Int
    }

    var body: some View {
        ZStack {
            palette.plate
            if let picture {
                Image(decorative: picture, scale: 1).resizable().interpolation(.high).scaledToFit()
            } else {
                Text(entry.initials).font(.title2.weight(.semibold)).foregroundStyle(palette.fgMuted)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(.rect(cornerRadius: Metrics.controlCorner))
        .accessibilityHidden(true)
        .task(id: Wanted(entry: entry, version: covers.version)) {
            let found = await covers.load(entry)
            if !Task.isCancelled { picture = found }
        }
    }
}
