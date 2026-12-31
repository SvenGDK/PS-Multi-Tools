import Foundation

/// Sample format of a WAV file.
enum WaveFormat: CaseIterable, Hashable {
    case pcm16
    case pcm24
    case float32

    var label: String {
        switch self {
        case .pcm16: t("16-bit")
        case .pcm24: t("24-bit")
        case .float32: t("32-bit float")
        }
    }

    /// Bytes of a sample.
    var size: Int {
        switch self {
        case .pcm16: 2
        case .pcm24: 3
        case .float32: 4
        }
    }
}

/// ATRAC9 sound (.at9), for example the home screen music snd0.at9 of PS4 and PS5.
final class Atrac9File {
    /// The sizes in a WAV file have 32 bits.
    private static let maxWave = 0xFFFF_FFFF - 1024

    private let file: StorageFile
    let info: SoundInfo

    private init(_ file: StorageFile, _ info: SoundInfo) {
        self.file = file
        self.info = info
    }

    static func open(_ file: StorageFile) throws -> Atrac9File {
        try use(file.open()) { source in
            let parts = try RiffFile.read(source, file.name)
            let info = try SoundInfo.read(parts, file.name)
            _ = try settings(parts, info, file.name)
            return Atrac9File(file, info)
        }
    }

    /// Four bytes for the decoder. They follow the version at the end of the format.
    static func settings(_ parts: RiffFile, _ info: SoundInfo, _ name: String) throws -> [UInt8] {
        if !info.isAtrac9 || parts.format.count < 48 { throw UserException(t("{0} is not an AT9 file.", name)) }
        return parts.format.part(44, 4)
    }

    /// Writes a WAV file. Loop points are kept.
    @discardableResult
    func saveWave(_ folder: StorageFolder, _ name: String, _ format: WaveFormat, _ operation: Operation) throws -> StorageFile {
        try use(file.open()) { source in
            let stream = try Atrac9Stream(source, file.name)
            let length = stream.info.samples
            if length == 0 { throw UserException(t("{0} has no sound data.", file.name)) }
            let frame = stream.info.channels * format.size
            let size = length * frame
            if size > Self.maxWave { throw UserException(t("The sound is too long for a WAV file.")) }
            try folder.requireSpace(size)
            return try folder.write(name) { output in
                try output.write(Self.waveHeader(stream.info, format, size))
                var block = bytes(stream.samples * frame)
                var position = 0
                while position < length {
                    try stream.load(position)
                    let from = stream.indexOf(position)
                    let count = min(stream.samples - from, length - position)
                    Self.encode(stream, from, count, format, &block)
                    try output.write(block, 0, count * frame)
                    position += count
                    try operation.report(position * frame, size)
                }
                if size % 2 != 0 { try output.write(0) }
            }
        }
    }

    private static func waveHeader(_ info: SoundInfo, _ format: WaveFormat, _ size: Int) -> [UInt8] {
        var header: [UInt8] = []

        func numbers(_ values: Int...) {
            for value in values {
                header += bytes(4)
                header.putI32le(header.count - 4, value)
            }
        }

        let frame = info.channels * format.size
        let length = info.loop == nil ? 44 : 112
        header += "RIFF".latin1
        numbers(length - 8 + size + size % 2)
        header += "WAVEfmt ".latin1
        numbers(16, (format == .float32 ? 3 : 1) | info.channels << 16, info.sampleRate, info.sampleRate * frame, frame | format.size * 8 << 16)
        if let loop = info.loop {
            // Sampler part with one loop: nine numbers, then id, type, first and last sample, fraction and count.
            header += "smpl".latin1
            numbers(60, 0, 0, 1_000_000_000 / info.sampleRate, 60, 0, 0, 0, 1, 0, 0, 0, loop.first, loop.last, 0, 0)
        }
        header += "data".latin1
        numbers(size)
        return header
    }

    /// Writes samples into the block, the channels take turns.
    private static func encode(_ stream: Atrac9Stream, _ from: Int, _ count: Int, _ format: WaveFormat, _ block: inout [UInt8]) {
        let channels = stream.info.channels
        precondition(count * channels * format.size <= block.count)
        block.withUnsafeMutableBytes { block in
            for channel in 0..<channels {
                let samples = stream.channel(channel) + from
                var at = block.baseAddress! + channel * format.size
                for i in 0..<count {
                    switch format {
                    case .pcm16: at.storeBytes(of: Int16(rounded(samples[i], 32768)).littleEndian, as: Int16.self)
                    case .pcm24:
                        let value = rounded(samples[i] * 256, 8_388_608)
                        at.storeBytes(of: UInt8(truncatingIfNeeded: value), as: UInt8.self)
                        at.storeBytes(of: UInt8(truncatingIfNeeded: value >> 8), toByteOffset: 1, as: UInt8.self)
                        at.storeBytes(of: UInt8(truncatingIfNeeded: value >> 16), toByteOffset: 2, as: UInt8.self)
                    case .float32: at.storeBytes(of: Float(samples[i] / 32768).bitPattern.littleEndian, as: UInt32.self)
                    }
                    at += channels * format.size
                }
            }
        }
    }

    /// The nearest whole number, at most `limit` - 1 and at least -`limit`.
    @inline(__always) static func rounded(_ sample: Double, _ limit: Double) -> Int {
        let whole = (sample + 0.5).rounded(.down)
        // Damaged files can have numbers that are none.
        return whole.isNaN ? 0 : Int(max(-limit, min(whole, limit - 1)))
    }
}

/// Decodes the superframe that has a certain sample. The samples are counted without the delay at the start of the file.
final class Atrac9Stream {
    /// Many short reads are slow, so several superframes are read together.
    private static let readSize = 1 << 17

    private let source: RandomSource
    private let name: String
    private let parts: RiffFile
    private let decoder: Atrac9Decoder
    private let frames: Int
    private let pcm: UnsafeMutablePointer<Double>
    private var current = -1
    private let frameSize: Int
    private var buffer: [UInt8]
    private var firstBuffered = 0
    private var buffered = 0

    /// Samples in a superframe.
    let samples: Int

    /// The format as the decoder has it. The header of the file can say something else.
    let info: SoundInfo

    init(_ source: RandomSource, _ name: String) throws {
        self.source = source
        self.name = name
        parts = try RiffFile.read(source, name)
        let header = try SoundInfo.read(parts, name)
        let settings = try Atrac9File.settings(parts, header, name)
        let config = try Self.checked(name) { try Atrac9Config(data: settings) }
        decoder = Atrac9Decoder(config: config)
        frameSize = config.superframeBytes
        frames = parts.dataSize / frameSize
        samples = config.superframeSamples
        info = SoundInfo(
            codec: header.codec, channels: config.channelCount, sampleRate: config.sampleRate, bits: header.bits,
            samples: min(header.samples, max(0, frames * samples - parts.delay)), loop: header.loop)
        buffer = bytes(max(1, Self.readSize / frameSize) * frameSize)
        pcm = .allocate(capacity: config.channelCount * samples)
        pcm.initialize(repeating: 0, count: config.channelCount * samples)
    }

    deinit { pcm.deallocate() }

    /// The decoded samples of a channel.
    func channel(_ index: Int) -> UnsafePointer<Double> { UnsafePointer(pcm + index * samples) }

    /// Place of a sample in the lists of ``channel(_:)``.
    func indexOf(_ sample: Int) -> Int { (sample + parts.delay) % samples }

    func load(_ sample: Int) throws {
        let wanted = (sample + parts.delay) / samples
        if wanted == current { return }
        let isNext = wanted == current + 1
        current = -1
        if !isNext {
            // Superframes overlap: after a jump the one before the wanted one is decoded, too.
            decoder.reset()
            if wanted > 0 { try decode(wanted - 1) }
        }
        try decode(wanted)
        current = wanted
    }

    private func decode(_ index: Int) throws {
        if index < firstBuffered || index >= firstBuffered + buffered {
            let count = min(buffer.count / frameSize, frames - index)
            buffered = 0
            try source.readFully(parts.dataStart + index * frameSize, &buffer, offset: 0, count: count * frameSize)
            firstBuffered = index
            buffered = count
        }
        try Self.checked(name) { try decoder.decode(buffer, (index - firstBuffered) * frameSize, pcm) }
    }

    private static func checked<R>(_ name: String, _ block: () throws -> R) throws -> R {
        do {
            return try block()
        } catch let error as Atrac9Exception {
            throw UserException(t("{0} is damaged and cannot be decoded.", name), cause: error)
        }
    }
}
