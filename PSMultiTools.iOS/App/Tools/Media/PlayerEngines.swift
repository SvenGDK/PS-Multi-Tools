import AVFoundation
import UIKit

/// Plays one sound or video. The main thread calls it, and its events arrive there.
@MainActor
protocol PlayerEngine: AnyObject {
    /// The place that is heard now, in milliseconds.
    var position: Int { get }

    func play()

    func pause()

    func seek(_ position: Int)

    func `repeat`(_ isOn: Bool)

    /// Ends the sound and closes the file.
    func close()
}

@MainActor
protocol PlayerEvents: AnyObject {
    /// - Parameter duration: Length in milliseconds, 0 when it is not known.
    func onReady(_ engine: PlayerEngine, _ duration: Int, _ info: SoundInfo?)

    func onVideoSize(_ engine: PlayerEngine, _ size: CGSize)

    /// The device cannot decode the picture of a video, only its sound.
    func onNoPicture(_ engine: PlayerEngine)

    func onEnd(_ engine: PlayerEngine)

    /// iOS has stopped a video by itself, for example for a call.
    func onStopped(_ engine: PlayerEngine)

    /// A video goes on by itself after ``onStopped(_:)``.
    func onContinued(_ engine: PlayerEngine)

    func onFailure(_ engine: PlayerEngine, _ error: Error)
}

/// Another app does not give the loudspeaker away, for example during a call.
final class SoundTakenException: UserException, @unchecked Sendable {
    init(_ cause: Error) { super.init(t("Another app uses the loudspeaker. Try again when it has finished."), cause: cause) }
}

/// The loudspeaker belongs to the app only while something plays, so the music of another app goes on afterwards.
enum SoundSession {
    private static let worker = DispatchQueue(label: "sound session", qos: .userInitiated)
    /// Changes with every sound that starts or stops.
    private static let turn = Atomic(0)

    /// Gets the loudspeaker. This can take a moment, so it belongs on a worker thread.
    static func take() throws {
        turn.add(1)
        try worker.sync {
            let session = AVAudioSession.sharedInstance()
            do {
                if session.category != .playback { try session.setCategory(.playback) }
                try session.setActive(true)
            } catch {
                throw SoundTakenException(error)
            }
        }
    }

    /// Gives the loudspeaker back.
    static func give() {
        let own = turn.add(1)
        // The next sound of a list begins right after the one before. The music of another app must not start in between.
        worker.asyncAfter(deadline: .now() + 0.7) {
            if turn.value != own { return }
            let session = AVAudioSession.sharedInstance()
            do {
                try session.setActive(false, options: .notifyOthersOnDeactivation)
                try session.setCategory(.soloAmbient)
            } catch {
                AppLog.info("Player", "The sound output is still in use", error)
            }
        }
    }
}

/// Stops the sound for calls, other apps and unplugged headphones, and goes on after a call.
@MainActor
final class SoundFocus {
    private let onPause: () -> Void
    private let onContinue: () -> Void
    private let onReset: () -> Void
    private var watchers: [NSObjectProtocol] = []
    /// True while a call or a short sound of another app interrupts this one.
    private var isInterrupted = false
    /// True when WebKit has caused the interruption and no other app.
    private var isFalseAlarm = false
    /// The times of the last interruptions by WebKit, in milliseconds since the start of the device.
    private var falseAlarms: [Int] = []

    init(onPause: @escaping () -> Void, onContinue: @escaping () -> Void, onReset: @escaping () -> Void) {
        self.onPause = onPause
        self.onContinue = onContinue
        self.onReset = onReset
    }

    func take() {
        isInterrupted = false
        if !watchers.isEmpty { return }
        watch(AVAudioSession.interruptionNotification) { focus, facts in focus.onInterruption(facts) }
        watch(AVAudioSession.routeChangeNotification) { focus, facts in
            // After a call, the sound must not go on through the loudspeaker.
            if facts[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue { focus.stop() }
        }
        watch(AVAudioSession.mediaServicesWereResetNotification) { focus, _ in focus.onReset() }
    }

    /// Also ends an interruption, because the user has stopped the sound or left the page.
    func giveUp() {
        isInterrupted = false
        if watchers.isEmpty { return }
        watchers.forEach(NotificationCenter.default.removeObserver)
        watchers = []
        SoundSession.give()
    }

    private func watch(_ name: Notification.Name, _ action: @escaping @MainActor (SoundFocus, [AnyHashable: Any]) -> Void) {
        watchers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
            let facts = note.userInfo ?? [:]
            MainActor.assumeIsolated { if let self { action(self, facts) } }
        })
    }

    private func onInterruption(_ facts: [AnyHashable: Any]) {
        guard let type = (facts[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init) else { return }
        AppLog.info("Player", "Interruption \(type == .began ? "begins" : "ends"), by WebKit: \(WebPlayer.wasActive)")
        if type == .began {
            isInterrupted = true
            isFalseAlarm = isByWebKit()
            onPause()
            if !isFalseAlarm { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                // The music of another app has the right of way, also right after a video.
                MainActor.assumeIsolated { if let self, self.isInterrupted, !AVAudioSession.sharedInstance().isOtherAudioPlaying { self.onContinue() } }
            }
        } else if isInterrupted {
            isInterrupted = false
            let options = AVAudioSession.InterruptionOptions(rawValue: facts[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            if options.contains(.shouldResume) || isFalseAlarm { onContinue() } else { giveUp() }
        }
    }

    /// WebKit has a loudspeaker of its own for its videos. When it takes it or gives it back, iOS reports an interruption to this app, although nobody else wants to be heard. During a call the next try ends with
    /// a message.
    private func isByWebKit() -> Bool {
        let now = uptime
        falseAlarms = falseAlarms.filter { now - $0 < 10_000 }
        if !WebPlayer.wasActive || falseAlarms.count >= 4 { return false }
        falseAlarms.append(now)
        return true
    }

    private func stop() {
        onPause()
        giveUp()
    }
}

/// Plays everything that iOS itself knows: videos, and sounds in other formats.
@MainActor
final class SystemEngine: PlayerEngine {
    private let player = AVPlayer()
    /// The object keeps the permission for the file.
    private let item: Playable
    private let screen: VideoScreen
    private weak var events: PlayerEvents?
    private var repeats: Bool
    private var loading: Task<Void, Never>?
    private var watchers: [NSKeyValueObservation] = []
    private var endWatchers: [NSObjectProtocol] = []
    private var isReady = false
    private var isPlaying = false
    private var isClosed = false
    /// Where a jump goes that has not ended yet.
    private var target: Int?

    init(_ item: Playable, _ start: Int, _ repeats: Bool, _ screen: VideoScreen, _ events: PlayerEvents) {
        self.item = item
        self.screen = screen
        self.events = events
        self.repeats = repeats
        target = start
        player.actionAtItemEnd = repeats ? .none : .pause
        if item.isVideo {
            let view = PlayerLayerView()
            view.player = player
            screen.show(view)
            watchers.append(view.picture.observe(\.isReadyForDisplay) { [weak screen] layer, _ in
                let isThere = layer.isReadyForDisplay
                DispatchQueue.main.async { MainActor.assumeIsolated { if isThere { screen?.drawn(view) } } }
            })
        }
        loading = Task { [weak self] in
            do {
                let file = try await Self.read(item)
                self?.show(file)
            } catch {
                self?.fail(error)
            }
        }
    }

    var position: Int {
        if let target { return target }
        let time = player.currentTime()
        return time.isNumeric ? max(0, Int(time.seconds * 1000)) : 0
    }

    private struct File {
        let asset: AVURLAsset
        let duration: Int
        var size: CGSize?
        var hasPicture = true
    }

    private nonisolated static func read(_ item: Playable) async throws -> File {
        guard let address = item.address() else { throw UserException(t("{0} could not be played.", item.name)) }
        if !FileManager.default.isReadableFile(atPath: address.path) { throw FileNotFoundException(address.path) }
        let asset = AVURLAsset(url: address)
        let (isPlayable, duration) = try await asset.load(.isPlayable, .duration)
        if !isPlayable { throw UserException(t("{0} could not be played.", item.name)) }
        var file = File(asset: asset, duration: duration.isNumeric ? Int(duration.seconds * 1000) : 0)
        if !item.isVideo { return file }
        file.hasPicture = false
        for track in try await asset.loadTracks(withMediaType: .video) {
            let (size, turn, isDecodable) = try await track.load(.naturalSize, .preferredTransform, .isDecodable)
            if file.size == nil { file.size = CGRect(origin: .zero, size: size).applying(turn).size }
            if isDecodable { file.hasPicture = true }
        }
        return file
    }

    private func show(_ file: File) {
        if isClosed { return }
        let shown = AVPlayerItem(asset: file.asset)
        endWatchers = [
            NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: shown, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.onEnd() } },
            // The end of a cut file is missing. Without this, the player would go on in silence and without a picture.
            NotificationCenter.default.addObserver(forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: shown, queue: .main) { [weak self] note in
                let error = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
                MainActor.assumeIsolated { self?.onBroken(error) }
            },
        ]
        watchers.append(shown.observe(\.status) { [weak self] shown, _ in
            let status = shown.status, error = shown.error
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.onStatus(status, error, file) } }
        })
        if let size = file.size, size.width > 0, size.height > 0 { events?.onVideoSize(self, size) }
        player.replaceCurrentItem(with: shown)
    }

    private func onStatus(_ status: AVPlayerItem.Status, _ error: Error?, _ file: File) {
        if isClosed || isReady && status == .readyToPlay { return }
        if status == .failed { return fail(error) }
        if status != .readyToPlay { return }
        isReady = true
        events?.onReady(self, file.duration, nil)
        if !file.hasPicture { events?.onNoPicture(self) }
        if let target, target > 0 { seek(target) } else { target = nil }
        if isPlaying { startSound() }
    }

    private func fail(_ error: Error?) {
        if isClosed { return }
        isReady = false
        if let error { AppLog.info("Player", item.name, error) }
        var reason: Error = error is UserException || error is IOException ? error! : UserException(t("{0} could not be played.", item.name), cause: error)
        // Older versions do not know this format at all, so the file is not damaged.
        if FileNames.ending(item.name) == ".ogg", !(reason is IOException) { if #unavailable(iOS 18.4) { reason = WebVideo.tooOld("18.4") } }
        events?.onFailure(self, reason)
    }

    private func onBroken(_ error: Error?) {
        // After a restart of the sound service of iOS, the player opens the file again.
        if (error as? AVError)?.code != .mediaServicesWereReset { fail(error) }
    }

    private func onEnd() {
        if isClosed { return }
        if repeats {
            seek(0)
            return
        }
        isPlaying = false
        events?.onEnd(self)
    }

    func play() {
        isPlaying = true
        if isReady { startSound() }
    }

    private func startSound() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try SoundSession.take() }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, !self.isClosed, self.isPlaying else { return }
                    if case let .failure(error) = result { self.events?.onFailure(self, error) } else { self.player.play() }
                }
            }
        }
    }

    func pause() {
        isPlaying = false
        player.pause()
    }

    func seek(_ position: Int) {
        target = position
        if !isReady { return }
        player.seek(to: CMTime(value: CMTimeValue(position), timescale: 1000), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] isDone in
            // A newer jump has taken the place of this one otherwise.
            if isDone { DispatchQueue.main.async { MainActor.assumeIsolated { if self?.target == position { self?.target = nil } } } }
        }
    }

    func `repeat`(_ isOn: Bool) {
        repeats = isOn
        player.actionAtItemEnd = isOn ? .none : .pause
    }

    func close() {
        if isClosed { return }
        isClosed = true
        loading?.cancel()
        watchers.forEach { $0.invalidate() }
        watchers = []
        endWatchers.forEach(NotificationCenter.default.removeObserver)
        player.pause()
        player.replaceCurrentItem(with: nil)
    }
}

/// A view that iOS draws a video into.
private final class PlayerLayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }

    var picture: AVPlayerLayer { layer as! AVPlayerLayer }

    var player: AVPlayer? {
        get { picture.player }
        set {
            // The page gives the view the shape of the video.
            picture.videoGravity = .resize
            picture.player = newValue
        }
    }
}
