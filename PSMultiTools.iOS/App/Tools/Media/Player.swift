import SwiftUI

/// A sound or video that a ``Player`` can open.
final class Playable: @unchecked Sendable {
    /// Tells sounds with the same name apart.
    let key: String
    let name: String
    let isVideo: Bool
    /// Opens an AT9 or WAV sound. Nil for everything that iOS plays itself.
    let samples: (() throws -> PcmReader)?
    /// The file for iOS, nil when it is part of another file.
    let address: () -> URL?

    init(key: String, name: String, isVideo: Bool, samples: (() throws -> PcmReader)?, address: @escaping () -> URL?) {
        self.key = key
        self.name = name
        self.isVideo = isVideo
        self.samples = samples
        self.address = address
    }

    /// WebKit plays the file and also handles calls and unplugged headphones.
    var isForWebKit: Bool { samples == nil && WebVideo.plays(name) }
}

/// Plays one sound or video at a time. It belongs to a tool and not to its page, so nothing stops when the user folds or turns the device.
@MainActor @Observable
final class Player: PlayerEvents {
    @ObservationIgnored private let onEnd: () -> Void
    @ObservationIgnored private let hasWave: Bool
    @ObservationIgnored private let onFailed: () -> Void
    @ObservationIgnored private lazy var focus = SoundFocus(onPause: { [weak self] in self?.interrupt() }, onContinue: { [weak self] in self?.play() }, onReset: { [weak self] in self?.restart() })
    @ObservationIgnored private var engine: PlayerEngine?
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var painter: Closeable?
    @ObservationIgnored private var isReady = false
    /// Why the own reader could not open the sound. iOS gets the file then.
    @ObservationIgnored private var firstError: Error?

    private(set) var item: Playable?
    /// Format of an AT9 or WAV sound, nil for all others.
    private(set) var info: SoundInfo?
    /// Loudness of equal parts of the sound from 0 to 1, nil when it is not known.
    private(set) var wave: [Float]?
    private(set) var isPlaying = false
    /// The place that is heard, in milliseconds.
    private(set) var position = 0
    /// Length in milliseconds, 0 until it is known.
    private(set) var duration = 0
    private(set) var error: String?
    /// True plays the loop of the file, or the whole sound, over and over.
    private(set) var repeats = false
    /// True while a finger moves the place. The controls stay on the screen then.
    var isHeld = false
    private(set) var videoSize: CGSize?
    /// True when this device plays only the sound of a video.
    private(set) var isWithoutPicture = false
    /// The place for videos.
    @ObservationIgnored let screen = VideoScreen()

    /// - Parameters:
    ///   - onEnd: Runs at the end of a sound without repetition.
    ///   - hasWave: False for a page that does not show ``wave``.
    ///   - onFailed: Runs when the app cannot play a file. ``error`` has the reason.
    init(onEnd: @escaping () -> Void = {}, hasWave: Bool = true, onFailed: @escaping () -> Void = {}) {
        self.onEnd = onEnd
        self.hasWave = hasWave
        self.onFailed = onFailed
    }

    /// Opens a file and closes the one before.
    func open(_ value: Playable, plays: Bool = false) {
        close()
        item = value
        if plays { play() } else { start() }
        guard hasWave, let samples = value.samples else { return }
        let isCancelled = Atomic(false)
        painter = CloseAction { isCancelled.value = true }
        DispatchQueue.global(qos: .utility).async {
            do {
                let wave = try use(samples()) { try SoundWave.read($0, isCancelled) }
                DispatchQueue.main.async { MainActor.assumeIsolated { if !isCancelled.value { self.wave = wave } } }
            } catch {
                // The player itself tells the user what is wrong with the file.
                AppLog.warn("Player", "No wave for \(value.name)", error)
            }
        }
    }

    func close() {
        release()
        painter?.close()
        painter = nil
        item = nil
        info = nil
        wave = nil
        position = 0
        duration = 0
        error = nil
        firstError = nil
        videoSize = nil
        isWithoutPicture = false
    }

    func toggle() { if isPlaying { pause() } else { play() } }

    func play() {
        guard let item, !isPlaying else { return }
        error = nil
        isPlaying = true
        if !item.isForWebKit { focus.take() }
        start()
        clock = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if let engine, engine.position != position { position = engine.position }
                try? await Task.sleep(for: .milliseconds(40))
            }
        }
    }

    func pause() {
        focus.giveUp()
        interrupt()
    }

    func seek(_ value: Int) {
        position = min(max(value, 0), duration)
        engine?.seek(position)
    }

    func `repeat`(_ isOn: Bool) {
        repeats = isOn
        engine?.repeat(isOn)
    }

    /// Frees the loudspeaker and closes the file when the page is no longer visible. The place stays, so the user can go on later.
    func release() {
        if isPlaying, let engine { position = engine.position }
        pause()
        engine?.close()
        engine = nil
        isReady = false
        screen.clear()
    }

    private func interrupt() {
        if !isPlaying { return }
        showStopped()
        engine?.pause()
    }

    private func showStopped() {
        isPlaying = false
        clock?.cancel()
        clock = nil
    }

    /// The sound output of iOS has gone away, for example after a restart of its service. A new engine goes on at the same place.
    private func restart() {
        if engine == nil { return }
        let plays = isPlaying
        release()
        if plays { play() } else { start() }
    }

    /// Opens the file if necessary, and plays it if the user wants that.
    private func start() {
        guard let item else { return }
        if engine == nil {
            if let samples = item.samples {
                engine = SampleEngine(item.name, samples, position, repeats, self)
            } else if item.isForWebKit {
                engine = WebEngine(item, position, repeats, screen, self)
            } else {
                engine = SystemEngine(item, position, repeats, screen, self)
            }
        }
        if isPlaying { engine?.play() }
    }

    func onReady(_ engine: PlayerEngine, _ duration: Int, _ info: SoundInfo?) {
        if engine !== self.engine { return }
        isReady = true
        firstError = nil
        self.duration = duration
        self.info = info
    }

    func onVideoSize(_ engine: PlayerEngine, _ size: CGSize) {
        if engine !== self.engine { return }
        videoSize = size
    }

    func onNoPicture(_ engine: PlayerEngine) { if engine === self.engine { isWithoutPicture = true } }

    func onEnd(_ engine: PlayerEngine) {
        if engine !== self.engine { return }
        pause()
        position = 0
        engine.seek(0)
        onEnd()
    }

    func onStopped(_ engine: PlayerEngine) {
        // The engine must not get an order to stop, otherwise iOS does not let it go on after a call.
        if engine === self.engine { showStopped() }
    }

    func onContinued(_ engine: PlayerEngine) { if engine === self.engine { play() } }

    func onFailure(_ engine: PlayerEngine, _ error: Error) {
        guard engine === self.engine, let item else { return }
        if error is SoundTakenException {
            // The file is fine, so the user can try it again.
            pause()
            self.error = describe(error)
            return
        }
        if engine is SampleEngine, !isReady, item.address() != nil {
            // WAV files can contain formats that only iOS knows.
            engine.close()
            firstError = error
            self.engine = SystemEngine(item, position, repeats, screen, self)
            if isPlaying { self.engine?.play() }
            return
        }
        AppLog.warn("Player", "\(item.name) cannot be played", error)
        let reason = firstError ?? error
        firstError = nil
        release()
        self.error = describe(reason)
        onFailed()
    }
}

/// The picture of a sound.
private enum SoundWave {
    /// Number of values in the picture.
    private static let parts = 160
    private static let block = 2048

    /// The loudest sample of equal parts of a sound. This reads only some parts of long sounds, so it takes less than a second.
    static func read(_ reader: PcmReader, _ isCancelled: Atomic<Bool>) throws -> [Float]? {
        if reader.length == 0 { return nil }
        var samples = [Int16](repeating: 0, count: block * reader.channels)
        var wave = [Float](repeating: 0, count: parts)
        for part in 0..<parts {
            if isCancelled.value { return nil }
            let first = reader.length * part / parts
            let count = min(max(reader.length * (part + 1) / parts - first, 1), block)
            reader.seek(first)
            let read = try reader.read(&samples, count: count * reader.channels)
            if read > 0 { wave[part] = Float(samples[0..<read].reduce(0) { max($0, abs(Int($1))) }) / 32768 }
        }
        let loudest = wave.max() ?? 0
        // The root keeps quiet parts visible.
        return loudest > 0 ? wave.map { ($0 / loudest).squareRoot() } : wave
    }
}

/// Minutes and seconds, for example "1:24". Sounds of a few seconds also need tenths.
func clockText(_ time: Int, _ duration: Int) -> String {
    let seconds = time / 1000
    let end = String(seconds % 60).padStart(2, "0")
    let text = seconds >= 3600 ? "\(seconds / 3600):" + String(seconds / 60 % 60).padStart(2, "0") + ":" + end : "\(seconds / 60):" + end
    return (1..<10_000).contains(duration) ? text + ".\(time % 1000 / 100)" : text
}
