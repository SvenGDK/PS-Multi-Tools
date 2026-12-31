import SwiftUI

/// Loads the pictures of games from the PS3 when they become visible. The last ones stay in the memory.
@MainActor @Observable
final class GamePictures {
    private enum Answer {
        case found(CGImage)
        /// There is no picture, so nobody has to ask again.
        case missing
        /// The console does not answer, or nobody waits for the picture any more.
        case later
    }

    /// Pixels of the longer side.
    private nonisolated static let size = 640
    private nonisolated static let mostBytes = 4 << 20

    @ObservationIgnored private let client: WebManClient
    @ObservationIgnored private let known = NSCache<NSString, CGImage>()
    @ObservationIgnored private var missing: Set<String> = []
    @ObservationIgnored private let requests = OperationQueue()
    /// True after an error, so the other pictures do not wait for a console that is gone.
    @ObservationIgnored private let isDown = Atomic(false)

    /// Tells the tiles to ask again for the pictures that they do not have.
    private(set) var round = 0

    init(_ client: WebManClient) {
        self.client = client
        known.totalCostLimit = 64 << 20
        // webMAN MOD answers only a few requests at the same time.
        requests.maxConcurrentOperationCount = 2
        requests.qualityOfService = .userInitiated
    }

    /// The console answers again.
    func retry() {
        if !isDown.value { return }
        isDown.value = false
        round += 1
    }

    /// The list of the games is new. Games that had no picture can have one now.
    func readAgain() {
        missing = []
        isDown.value = false
        round += 1
    }

    /// The picture of a game when it is in the memory.
    func find(_ game: ConsoleGame) -> CGImage? { known.object(forKey: game.picture as NSString) }

    /// The picture of a game, nil when it has none or when it cannot be loaded at the moment.
    func load(_ game: ConsoleGame) async -> CGImage? {
        if let picture = find(game) { return picture }
        let address = game.picture
        if address.isEmpty || missing.contains(address) { return nil }
        let operation = Operation(), client = client, isDown = isDown, loadsCovers = AppHost.shared.settings.current.loadsCovers
        let answer = await withTaskCancellationHandler {
            await withCheckedContinuation { next in
                requests.addOperation { next.resume(returning: Self.read(address, client, isDown, loadsCovers, operation)) }
            }
        } onCancel: {
            DispatchQueue.global().async { operation.cancel() }
        }
        switch answer {
        case let .found(picture):
            known.setObject(picture, forKey: address as NSString, cost: picture.bytesPerRow * picture.height)
            return picture
        case .missing:
            missing.insert(address)
            return nil
        case .later: return nil
        }
    }

    private nonisolated static func read(_ address: String, _ client: WebManClient, _ isDown: Atomic<Bool>, _ loadsCovers: Bool, _ operation: Operation) -> Answer {
        let isOnConsole = !Web.isAddress(address)
        if operation.isCancelled || (isOnConsole ? isDown.value : !loadsCovers) { return .later }
        do {
            let data = isOnConsole ? try readFromConsole(address, client, operation) : try Web.bytes(address, operation: operation, maxSize: mostBytes)
            return data.flatMap { Bitmaps.decode($0, size) }.map(Answer.found) ?? .missing
        } catch {
            if operation.isCancelled { return .later }
            if !isOnConsole { return .missing }
            isDown.value = true
            return .later
        }
    }

    private nonisolated static func readFromConsole(_ path: String, _ client: WebManClient, _ operation: Operation) throws -> [UInt8]? {
        // Pictures of the system and of webMAN MOD only show the kind of a backup. The symbols of the app do that better.
        let isGeneral = !path.hasPrefix("/dev_") || path.hasPrefix("/dev_flash") || path.hasPrefixIgnoreCase("/dev_hdd0/xmlhost/") || path.containsIgnoreCase("/icon_wm_")
        return isGeneral ? nil : try client.get(WebManPath.escape(WebManPath.unescape(path)), mostBytes, operation)
    }
}
