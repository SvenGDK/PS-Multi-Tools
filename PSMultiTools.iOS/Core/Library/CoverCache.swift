import Foundation

extension DispatchSemaphore {
    /// Runs a block when a place is free. Waiting ends when the job is cancelled.
    func hold<T>(_ operation: Operation?, _ block: () throws -> T) throws -> T {
        while wait(timeout: .now() + .milliseconds(200)) == .timedOut { try operation?.throwIfCancelled() }
        defer { signal() }
        return try block()
    }
}

/// Loads cover pictures from the internet once and keeps them. Can be used from several threads.
final class CoverCache: @unchecked Sendable {
    private static let maxSize = 16 << 20
    /// Two weeks in milliseconds.
    private static let retryMissing = 14 * 24 * 60 * 60 * 1000

    private let folder: StorageFolder
    private let now: () -> Int
    private let read: (String, Operation?) throws -> [UInt8]?
    private let slots = DispatchSemaphore(value: 6)

    /// Two entries can have the same cover. The second one waits for the first.
    private let places = (0..<32).map { _ in DispatchSemaphore(value: 1) }

    /// The files of the folder by their names, nil until somebody asks for a cover.
    private let files = Atomic<[String: StorageFile]?>(nil)

    /// - Parameters:
    ///   - folder: A folder of the app for them. Its content can be deleted at any time.
    ///   - read: Loads a picture from an address, nil when it does not exist.
    init(
        folder: StorageFolder, now: @escaping () -> Int = { currentTime },
        read: @escaping (String, Operation?) throws -> [UInt8]? = { try Web.bytes($0, operation: $1, maxSize: CoverCache.maxSize) }
    ) {
        self.folder = folder
        self.now = now
        self.read = read
    }

    /// The first picture that exists, or nil. Addresses that gave nothing are not asked again for two weeks. Only fails when the job is cancelled.
    func find(_ addresses: [String], operation: Operation? = nil) throws -> [UInt8]? {
        for address in addresses {
            let hash = sha256(address.utf8Bytes)
            if let picture = try places[hash.u8(0) % places.count].hold(operation, { try load(address, hash.toHex(0, 16), operation) }) { return picture }
        }
        return nil
    }

    private func change<R>(_ block: (inout [String: StorageFile]) -> R) -> R {
        files.run {
            var known = $0 ?? Dictionary(((try? folder.list()) ?? []).compactMap { ($0 as? StorageFile).map { ($0.name, $0) } }) { $1 }
            defer { $0 = known }
            return block(&known)
        }
    }

    private func load(_ address: String, _ name: String, _ operation: Operation?) throws -> [UInt8]? {
        if let known = change({ $0[name] }) {
            if let data = try? known.readAll(maxSize: Self.maxSize) {
                if !data.isEmpty { return data }
                if (0..<Self.retryMissing).contains(now() - known.modified) { return nil }
            } else {
                // The system has deleted it.
                change { $0[name] = nil }
            }
        }
        do {
            let data = try slots.hold(operation) { try read(address, operation) }
            // It can be shown even when the storage is full.
            quietly {
                let file = try folder.write(name, data ?? [])
                change { $0[name] = file }
            }
            return data?.isEmpty == false ? data : nil
        } catch {
            if error is CancellationException { throw error }
            try operation?.throwIfCancelled()
            return nil
        }
    }
}
