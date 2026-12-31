import UIKit
import WebKit

/// Plays WebM videos in a web page. WebKit has the loudspeaker for itself then, so this does not use ``SoundSession``.
@MainActor
final class WebEngine: PlayerEngine {
    /// Smaller files come as a whole. For larger ones the page needs the list of their parts.
    private nonisolated static let small = 24 << 20
    /// After so many seconds without a movement the video gets a new page.
    private static let patience = 4

    /// The object keeps the permission for the file.
    private let item: Playable
    private let page: WebPlayer
    private let screen: VideoScreen
    private weak var events: PlayerEvents?
    private var repeats: Bool
    private var isPlaying = false
    private var isClosed = false
    /// The app knows the parts of the file.
    private var hasParts = false
    private var parts: [String: Any]?
    /// The page has the file.
    private var isOpen = false
    /// The page has shown a picture or played a sound of the file.
    private var isStarted = false
    private(set) var position: Int
    /// The time of the last jump, in milliseconds since the start of the device.
    private var lastJump = 0
    private var watch: Timer?
    /// Seconds without a movement.
    private var idle = 0

    init(_ item: Playable, _ start: Int, _ repeats: Bool, _ screen: VideoScreen, _ events: PlayerEvents) {
        self.item = item
        self.screen = screen
        self.events = events
        self.repeats = repeats
        position = start
        let owner = Owner()
        page = WebPlayer { owner.engine?.fail($0) }
        owner.engine = self
        guard WebVideo.isSupported, let path = item.address()?.path else {
            let error = WebVideo.isSupported ? cannotPlay : WebVideo.tooOld()
            DispatchQueue.main.async { MainActor.assumeIsolated { self.fail(error) } }
            return
        }
        page.onView = { [weak self] in self?.show($0) }
        page.onMessage = { [weak self] in self?.onMessage($0) }
        page.file.use { try withExtendedLifetime(item) { try FileTarget(path) } }
        page.open()
        readParts(path)
        watch = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
    }

    /// The page exists before the engine itself is complete.
    private final class Owner {
        weak var engine: WebEngine?
    }

    private var cannotPlay: UserException { UserException(t("{0} could not be played.", item.name)) }

    /// Shows the page. A new page needs the file again and goes on at the same place.
    private func show(_ web: WKWebView) {
        isOpen = false
        isStarted = false
        screen.show(web)
    }

    private func readParts(_ path: String) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var index: WebmIndex?
            var failure: Error?
            do { try use(FileTarget(path)) { if $0.size > Self.small { index = WebmIndex.read($0) } } } catch { failure = error }
            let parts = index.map { index -> [String: Any] in ["type": index.type, "duration": index.duration, "end": index.end, "parts": index.parts.map { [$0.time, Double($0.position)] }] }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, !self.isClosed else { return }
                    if let failure { return self.fail(failure) }
                    self.parts = parts
                    self.hasParts = true
                    self.openFile()
                }
            }
        }
    }

    private func openFile() {
        if isOpen || !page.isLoaded || !hasParts { return }
        isOpen = true
        idle = 0
        let options: [String: Any] = ["start": position, "plays": isPlaying, "repeats": repeats, "parts": parts ?? NSNull()]
        page.web.callAsyncJavaScript("player.open(file)", arguments: ["file": options], in: nil, in: .page)
    }

    /// WebKit now and then forgets a video: it neither asks for data nor plays what it has. A new page helps.
    private func look() {
        let isWaiting = !page.isLoaded || (isOpen && (isPlaying || !isStarted))
        idle = isWaiting && !page.file.isBusy ? idle + 1 : 0
        if idle >= Self.patience {
            idle = 0
            page.renew("\(item.name) does not move")
        }
    }

    private func run(_ command: String) { if isOpen && !isClosed { page.web.evaluateJavaScript("player.\(command); null") } }

    private func onMessage(_ message: PageMessage) {
        if isClosed { return }
        switch message.name {
        case "loaded": openFile()
        case "ready": events?.onReady(self, Int(message.number), nil)
        case "size":
            let size = message.value as? [String: Any]
            if let width = size?["width"] as? Double, let height = size?["height"] as? Double, width > 0, height > 0 { events?.onVideoSize(self, CGSize(width: width, height: height)) }
        case "picture":
            isStarted = true
            screen.drawn(page.web)
        case "blind":
            isStarted = true
            events?.onNoPicture(self)
        case "time": show(Int(message.number))
        case "end": if isPlaying { end() }
        case "stopped": if isPlaying { events?.onStopped(self) }
        case "continued": events?.onContinued(self)
        case "lost": fail(cannotPlay)
        case "error":
            AppLog.info("Player", "\(item.name): error \(message.value ?? "")")
            fail(cannotPlay)
        default: break
        }
    }

    private func show(_ time: Int) {
        // Messages from the time before a jump can still be on their way.
        if uptime - lastJump < 500 && abs(time - position) > 1000 { return }
        if time != position { idle = 0 }
        position = time
    }

    private func end() {
        isPlaying = false
        events?.onEnd(self)
    }

    private func fail(_ error: Error) { if !isClosed { events?.onFailure(self, error) } }

    func play() {
        isPlaying = true
        idle = 0
        run("play()")
    }

    func pause() {
        isPlaying = false
        run("pause()")
    }

    func seek(_ position: Int) {
        self.position = position
        lastJump = uptime
        idle = 0
        run("seek(\(position))")
    }

    func `repeat`(_ isOn: Bool) {
        repeats = isOn
        run("repeat(\(isOn))")
    }

    func close() {
        if isClosed { return }
        isClosed = true
        watch?.invalidate()
        page.close()
    }
}
