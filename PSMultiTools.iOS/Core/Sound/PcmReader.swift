import Foundation

/// Sound as 16-bit samples, piece by piece, for a player. The channels take turns: left, right, left, right.
/// Only one thread at a time may read. All threads may ask for the position and change the loop.
class PcmReader: Closeable {
    private let source: RandomSource
    let info: SoundInfo
    private let place = Atomic(0)
    private let repeated = Atomic<SampleRange?>(nil)

    fileprivate init(_ source: RandomSource, _ info: SoundInfo) {
        self.source = source
        self.info = info
    }

    /// Opens an AT9 or WAV file.
    static func open(_ file: StorageFile) throws -> PcmReader { try open(file.open(), file.name) }

    /// Opens a sound that is not a file of its own, for example one in a resource file. The reader closes the source.
    static func open(_ source: RandomSource, _ name: String) throws -> PcmReader {
        do {
            let parts = try RiffFile.read(source, name)
            let info = try SoundInfo.read(parts, name)
            return info.isAtrac9 ? try Atrac9PcmReader(source, Atrac9Stream(source, name)) : try WavePcmReader(source, info, parts, name)
        } catch {
            source.close()
            throw error
        }
    }

    var channels: Int { info.channels }

    var sampleRate: Int { info.sampleRate }

    /// Number of samples of each channel.
    var length: Int { info.samples }

    /// The sample that ``read(_:offset:count:)`` continues with.
    var position: Int { place.value }

    /// The part that is repeated, for example the one of ``info`` or the whole sound. Nil plays to the end. A part outside of the sound is ignored.
    var loop: SampleRange? {
        get { repeated.value }
        set {
            if let part = newValue, part.first >= 0, part.first <= part.last, part.last < length { repeated.value = part } else { repeated.value = nil }
        }
    }

    func seek(_ sample: Int) { place.value = min(max(sample, 0), length) }

    /// Fills the buffer and returns the number of values, or -1 at the end. The number is always a multiple of the channels.
    func read(_ buffer: inout [Int16], offset: Int = 0, count: Int? = nil) throws -> Int {
        let count = count ?? buffer.count - offset
        precondition(offset >= 0 && count >= 0 && offset + count <= buffer.count)
        return try buffer.withUnsafeMutableBufferPointer { buffer in try buffer.baseAddress.map { try read($0 + offset, count) } ?? 0 }
    }

    /// The same for a buffer of the sound output.
    func read(_ target: UnsafeMutablePointer<Int16>, _ count: Int) throws -> Int {
        let wanted = count / channels
        var done = 0
        while done < wanted {
            let position = position
            let whole = loop
            let part = whole.flatMap { position <= $0.last ? $0 : nil }
            let end = part.map { $0.last + 1 } ?? length
            if position >= end {
                guard let whole else { break }
                place.value = whole.first
                continue
            }
            let read = try decode(position, target + done * channels, min(wanted - done, end - position))
            place.value = part != nil && position + read == end ? part!.first : position + read
            done += read
        }
        return done == 0 && wanted > 0 ? -1 : done * channels
    }

    /// Writes up to `samples` samples of all channels to the target and returns how many there were, at least one.
    fileprivate func decode(_ sample: Int, _ target: UnsafeMutablePointer<Int16>, _ samples: Int) throws -> Int { preconditionFailure() }

    func close() { source.close() }
}

private final class Atrac9PcmReader: PcmReader {
    private let stream: Atrac9Stream

    init(_ source: RandomSource, _ stream: Atrac9Stream) {
        self.stream = stream
        super.init(source, stream.info)
    }

    override func decode(_ sample: Int, _ target: UnsafeMutablePointer<Int16>, _ samples: Int) throws -> Int {
        try stream.load(sample)
        let from = stream.indexOf(sample)
        let count = min(samples, stream.samples - from)
        let channels = channels
        for index in 0..<channels {
            let pcm = stream.channel(index) + from
            for i in 0..<count { target[i * channels + index] = Int16(Atrac9File.rounded(pcm[i], 32768)) }
        }
        return count
    }
}

/// Whole numbers with 8 to 32 bits and fractions with 32 or 64 bits.
private final class WavePcmReader: PcmReader {
    private let data: RandomSource
    private let parts: RiffFile
    private let isFloat: Bool
    private let frame: Int
    private let width: Int
    private var buffer: [UInt8]

    init(_ source: RandomSource, _ info: SoundInfo, _ parts: RiffFile, _ name: String) throws {
        let codec = SoundInfo.codecOf(parts.format)
        data = source
        self.parts = parts
        isFloat = codec == SoundInfo.float
        frame = parts.format.u16le(12)
        width = frame / info.channels
        let isKnown = isFloat ? width == 4 || width == 8 : codec == SoundInfo.pcm && (1...4).contains(width)
        if !isKnown || frame != width * info.channels { throw UserException(t("{0} could not be played.", name)) }
        buffer = [UInt8](repeating: 0, count: max(1, (1 << 16) / frame) * frame)
        super.init(source, info)
    }

    override func decode(_ sample: Int, _ target: UnsafeMutablePointer<Int16>, _ samples: Int) throws -> Int {
        let count = min(samples, buffer.count / frame)
        try data.readFully(parts.dataStart + sample * frame, &buffer, offset: 0, count: count * frame)
        for i in 0..<count * channels { target[i] = value(i * width) }
        return count
    }

    private func value(_ at: Int) -> Int16 {
        if isFloat {
            let value = width == 4 ? Double(Float(bitPattern: UInt32(buffer.u32le(at)))) : Double(bitPattern: UInt64(bitPattern: Int64(buffer.i64le(at))))
            return Int16(Atrac9File.rounded(value * 32768, 32768))
        }
        // The highest bytes are the last ones.
        return width == 1 ? Int16((buffer.u8(at) - 128) << 8) : Int16(truncatingIfNeeded: buffer.u16le(at + width - 2))
    }
}
