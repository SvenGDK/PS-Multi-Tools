import Foundation

/// First and last sample of a part that is repeated.
struct SampleRange: Hashable {
    let first: Int
    let last: Int
}

/// Format of a WAV or AT9 file.
struct SoundInfo: Hashable, CustomStringConvertible {
    static let atrac9 = "ATRAC9"
    static let pcm = 1
    static let float = 3

    /// First four bytes of the long number that stands for ATRAC9.
    private static let atrac9Codec = 0x47E1_42D2

    let codec: String
    let channels: Int
    let sampleRate: Int
    /// Bits of a sample, 0 for ATRAC9.
    let bits: Int
    /// Number of samples of each channel.
    let samples: Int
    /// The part that is repeated, or nil.
    let loop: SampleRange?

    init(codec: String, channels: Int, sampleRate: Int, bits: Int, samples: Int, loop: SampleRange? = nil) {
        self.codec = codec
        self.channels = channels
        self.sampleRate = sampleRate
        self.bits = bits
        self.samples = samples
        self.loop = loop
    }

    var isAtrac9: Bool { codec == Self.atrac9 }

    /// Length in milliseconds.
    var duration: Int { sampleRate > 0 ? samples * 1000 / sampleRate : 0 }

    /// Minutes and seconds up to a sample, for example "1:24".
    func clock(_ sample: Int) -> String {
        let seconds = sampleRate > 0 ? sample / sampleRate : 0
        return "\(seconds / 60):" + String(seconds % 60).padStart(2, "0")
    }

    /// For example "ATRAC9, 2 channels, 48000 Hz, 1:24, loop from 0:03 to 1:20".
    var description: String {
        Texts.listOf([
            codec, t(channels, "{0} channel", "{0} channels", channels), t("{0} Hz", sampleRate), clock(samples),
            loop.map { t("loop from {0} to {1}", clock($0.first), clock($0.last + 1)) },
        ])
    }

    static func read(_ file: StorageFile) throws -> SoundInfo { try use(file.open()) { try read(RiffFile.read($0, file.name), file.name) } }

    /// 0xFFFE = the format is in the extension: 1 = PCM, 3 = fractions, 47E142D2 = ATRAC9.
    static func codecOf(_ format: [UInt8]) -> Int {
        let tag = format.u16le(0)
        return tag == 0xFFFE && format.count >= 40 ? format.u32le(24) : tag
    }

    static func read(_ file: RiffFile, _ name: String) throws -> SoundInfo {
        let format = file.format
        let channels = format.u16le(2)
        let rate = min(format.u32le(4), Int(Int32.max))
        let align = format.u16le(12)
        let bits = format.u16le(14)
        if channels == 0 || rate == 0 { throw UserException(t("{0} has an invalid sound format.", name)) }
        let codec = codecOf(format)
        if codec == atrac9Codec {
            var loop: SampleRange?
            if let stored = file.loop, stored.last >= stored.first && stored.first >= file.delay {
                loop = SampleRange(first: stored.first - file.delay, last: stored.last - file.delay)
            }
            return SoundInfo(codec: atrac9, channels: channels, sampleRate: rate, bits: 0, samples: max(0, file.samples), loop: loop)
        }
        let label: String
        switch codec {
        case pcm: label = t("{0}-bit PCM", bits)
        case float: label = t("{0}-bit float", bits)
        default: label = t("Format {0}", hex(codec, digits: 4))
        }
        return SoundInfo(codec: label, channels: channels, sampleRate: rate, bits: bits, samples: align > 0 ? file.dataSize / align : 0, loop: file.loop)
    }
}
