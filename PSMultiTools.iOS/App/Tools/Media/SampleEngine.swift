import AVFAudio

/// Plays AT9 and WAV sounds.
@MainActor
final class SampleEngine: PlayerEngine {
    private let worker: SampleWorker
    private weak var events: PlayerEvents?

    init(_ name: String, _ open: @escaping () throws -> PcmReader, _ start: Int, _ repeats: Bool, _ events: PlayerEvents) {
        self.events = events
        worker = SampleWorker(name, start)
        worker.open(open, start, repeats) { [weak self] event in DispatchQueue.main.async { MainActor.assumeIsolated { self?.tell(event) } } }
    }

    private func tell(_ event: SampleWorker.Event) {
        guard let events, !worker.isClosed else { return }
        switch event {
        case let .ready(info): events.onReady(self, info.duration, info)
        case .end: events.onEnd(self)
        case let .failure(error): events.onFailure(self, error)
        }
    }

    var position: Int { worker.position }

    func play() { worker.run { try $0.play() } }

    func pause() { worker.run { try $0.pause() } }

    func seek(_ position: Int) { worker.seek(position) }

    func `repeat`(_ isOn: Bool) { worker.run { $0.repeat(isOn) } }

    func close() { worker.close() }
}

/// A queue that reads the samples and hands them to the loudspeaker a moment before they are heard.
private final class SampleWorker: @unchecked Sendable {
    enum Event {
        case ready(SoundInfo)
        case end
        /// Damaged files, a drive that is gone and a call all end here. The page shows the reason.
        case failure(Error)
    }

    private let queue = DispatchQueue(label: "sound", qos: .userInteractive)
    private let name: String
    private let place: Atomic<Int>
    private let closed = Atomic(false)
    /// Jumps that the queue has not done yet. They know the place better than the loudspeaker.
    private let jumps = Atomic(0)
    /// Only the queue uses these two.
    private var feeder: SampleFeeder?
    private var onEvent: (Event) -> Void = { _ in }

    init(_ name: String, _ start: Int) {
        self.name = name
        place = Atomic(start)
    }

    /// The place that is heard, in milliseconds.
    var position: Int { place.value }

    var isClosed: Bool { closed.value }

    func open(_ open: @escaping () throws -> PcmReader, _ start: Int, _ repeats: Bool, _ onEvent: @escaping (Event) -> Void) {
        queue.async { [self] in
            self.onEvent = onEvent
            attempt {
                let feeder = SampleFeeder(try open(), name, queue)
                self.feeder = feeder
                feeder.onPlace = { [weak self] in self?.show($0) }
                feeder.onEnd = { onEvent(.end) }
                feeder.onError = { onEvent(.failure($0)) }
                feeder.repeat(repeats)
                try feeder.seek(start)
                onEvent(.ready(feeder.info))
            }
        }
    }

    func run(_ command: @escaping (SampleFeeder) throws -> Void) { queue.async { [self] in attempt { if let feeder { try command(feeder) } } } }

    func seek(_ position: Int) {
        place.value = position
        jumps.add(1)
        queue.async { [self] in
            jumps.add(-1)
            attempt { try feeder?.seek(position) }
        }
    }

    func close() {
        closed.value = true
        queue.async { [self] in
            feeder?.close()
            feeder = nil
        }
    }

    private func attempt(_ block: () throws -> Void) {
        if isClosed { return }
        do { try block() } catch { onEvent(.failure(error)) }
    }

    private func show(_ position: Int) { if jumps.value == 0 { place.value = position } }
}

/// Hands samples to the loudspeaker in small blocks and knows which one is heard. Only the queue of its engine may use it.
private final class SampleFeeder {
    /// A part of the sound that waits for the loudspeaker or is heard now.
    private struct Block {
        let number: Int
        /// Its first sample.
        let sample: Int
    }

    private static let blocksPerSecond = 50
    /// So many blocks wait for the loudspeaker. Together they are 300 ms long.
    private static let mostWaiting = 15

    private let reader: PcmReader
    private let name: String
    private let queue: DispatchQueue
    private var samples: [Int16]
    private var output: SampleOutput?
    private var waiting: [Block] = []
    private var next = 0
    /// True when there is nothing more to read.
    private var isAtEnd = false
    private var isPlaying = false

    var onPlace: (Int) -> Void = { _ in }
    var onEnd: () -> Void = {}
    var onError: (Error) -> Void = { _ in }

    init(_ reader: PcmReader, _ name: String, _ queue: DispatchQueue) {
        self.reader = reader
        self.name = name
        self.queue = queue
        samples = [Int16](repeating: 0, count: max(1, reader.sampleRate / Self.blocksPerSecond) * reader.channels)
    }

    var info: SoundInfo { reader.info }

    func play() throws {
        if isPlaying { return }
        try SoundSession.take()
        let output = try output ?? SampleOutput(reader.sampleRate, reader.channels, name) { [weak self] in self?.queue.async { self?.restart() } }
        self.output = output
        try output.start()
        isPlaying = true
        try fill()
        try output.play()
    }

    func pause() throws {
        if !isPlaying { return }
        isPlaying = false
        try jump(heard)
        output?.pause()
    }

    func seek(_ position: Int) throws { try jump(position * reader.sampleRate / 1000) }

    /// Repeats the loop of the file, or the whole sound when it has none.
    func `repeat`(_ isOn: Bool) {
        let old = reader.loop
        reader.loop = isOn ? loop : nil
        if reader.loop == old || waiting.isEmpty { return }
        // The blocks that wait belong to the old setting. When one of them is behind the end of the loop, they have to be read again.
        do { try jump(heard) } catch { onError(error) }
    }

    private var loop: SampleRange {
        let whole = SampleRange(first: 0, last: reader.length - 1)
        guard let loop = reader.info.loop, loop.first >= 0, loop.first <= loop.last, loop.last <= whole.last else { return whole }
        return loop
    }

    /// The sample that is heard now.
    private var heard: Int { waiting.first?.sample ?? reader.position }

    /// Goes on at another sample. The loudspeaker forgets everything that waits.
    private func jump(_ sample: Int) throws {
        waiting = []
        output?.clear()
        reader.seek(sample)
        isAtEnd = false
        onPlace(reader.position * 1000 / reader.sampleRate)
        if !isPlaying { return }
        try fill()
        try output?.play()
    }

    private func fill() throws {
        while isPlaying && !isAtEnd && waiting.count < Self.mostWaiting {
            let sample = reader.position
            let count = try reader.read(&samples)
            if count <= 0 {
                isAtEnd = true
                break
            }
            let number = next
            next += 1
            waiting.append(Block(number: number, sample: sample))
            output?.add(samples, count) { [weak self] in self?.queue.async { self?.onHeard(number) } }
        }
        if isAtEnd && waiting.isEmpty && isPlaying {
            isPlaying = false
            output?.pause()
            try jump(0)
            onEnd()
        }
    }

    /// A block was heard. Blocks that the loudspeaker has forgotten come here, too, but they are no longer in the list.
    private func onHeard(_ number: Int) {
        guard let index = waiting.firstIndex(where: { $0.number == number }) else { return }
        waiting.removeFirst(index + 1)
        if let block = waiting.first { onPlace(block.sample * 1000 / reader.sampleRate) }
        do { try fill() } catch { onError(error) }
    }

    /// iOS stops the output when headphones or another loudspeaker come or go.
    private func restart() {
        guard isPlaying, let output else { return }
        do {
            try output.start()
            try jump(heard)
        } catch {
            // A call also ends here. Then the player gets to know it in the next moment and stops the sound itself.
            queue.asyncAfter(deadline: .now() + 1) { [weak self] in if let self, isPlaying, !output.isRunning { onError(SoundTakenException(error)) } }
        }
    }

    func close() {
        isPlaying = false
        waiting = []
        output?.close()
        output = nil
        reader.close()
    }
}

/// The loudspeaker for one sound. Phones have two channels, so sounds with more are mixed.
private final class SampleOutput {
    /// iOS ends the app when it gets a rate that no sound has.
    private static let rates = 2000...384_000

    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let format: AVAudioFormat
    private let channels: Int
    private let mix: StereoMix?
    private var watcher: NSObjectProtocol?

    init(_ rate: Int, _ channels: Int, _ name: String, onChange: @escaping () -> Void) throws {
        let hardware = engine.outputNode.outputFormat(forBus: 0)
        guard Self.rates.contains(rate), hardware.sampleRate > 0, hardware.channelCount > 0, let format = AVAudioFormat(standardFormatWithSampleRate: Double(rate), channels: channels == 1 ? 1 : 2) else {
            throw UserException(t("{0} could not be played.", name))
        }
        self.format = format
        self.channels = channels
        mix = channels > 2 ? StereoMix(channels) : nil
        engine.attach(node)
        // Older versions end the app for a wrong format instead of reporting an error.
        if #available(iOS 27, *) { try engine.connectNode(node, to: engine.mainMixerNode, format: format) } else { engine.connect(node, to: engine.mainMixerNode, format: format) }
        watcher = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { _ in onChange() }
    }

    var isRunning: Bool { engine.isRunning }

    func start() throws {
        if engine.isRunning { return }
        engine.prepare()
        do { try engine.start() } catch { throw SoundTakenException(error) }
    }

    func play() throws {
        if !engine.isRunning { return }
        if #available(iOS 27, *) { do { try node.playAudio() } catch { throw SoundTakenException(error) } } else { node.play() }
    }

    func pause() {
        node.stop()
        engine.pause()
    }

    /// Takes back everything that was not heard yet.
    func clear() { node.stop() }

    /// - Parameter onHeard: Called on another thread when the loudspeaker has played the samples, also when they were taken back.
    func add(_ samples: [Int16], _ count: Int, onHeard: @escaping () -> Void) {
        let frames = count / channels
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)), let target = buffer.floatChannelData else { return onHeard() }
        buffer.frameLength = AVAudioFrameCount(frames)
        if let mix {
            mix.write(samples, frames, target[0], target[1])
        } else {
            for channel in 0..<channels { for frame in 0..<frames { target[channel][frame] = Float(samples[frame * channels + channel]) / 32768 } }
        }
        node.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { _ in onHeard() }
    }

    func close() {
        if let watcher { NotificationCenter.default.removeObserver(watcher) }
        node.stop()
        engine.stop()
    }
}

/// Mixes any number of channels to left and right. The order is the one of WAV files: left, right, center, bass, then pairs.
private struct StereoMix {
    private let channels: Int
    private var left: [Float]
    private var right: [Float]

    init(_ channels: Int) {
        self.channels = channels
        left = [Float](repeating: 0, count: channels)
        right = left
        for channel in 0..<channels {
            let isCenter = channel == 2 && channels != 4
            let isBass = channel == 3 && channels >= 6
            let volume: Float = channel < 2 ? 1 : isBass ? 0 : 0.7
            if isCenter || channel % 2 == 0 { left[channel] = volume }
            if isCenter || channel % 2 == 1 { right[channel] = volume }
        }
        // Loud sounds must not become louder than the format allows.
        left = Self.limited(left)
        right = Self.limited(right)
    }

    private static func limited(_ volumes: [Float]) -> [Float] {
        let sum = max(1, volumes.reduce(0, +))
        return volumes.map { $0 / sum }
    }

    func write(_ samples: [Int16], _ frames: Int, _ leftTarget: UnsafeMutablePointer<Float>, _ rightTarget: UnsafeMutablePointer<Float>) {
        for frame in 0..<frames {
            var l: Float = 0, r: Float = 0
            for channel in 0..<channels {
                let sample = Float(samples[frame * channels + channel])
                l += sample * left[channel]
                r += sample * right[channel]
            }
            leftTarget[frame] = l / 32768
            rightTarget[frame] = r / 32768
        }
    }
}
