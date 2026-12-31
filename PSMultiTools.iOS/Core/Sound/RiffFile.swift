import Foundation

/// The parts of a WAV or AT9 file. Both are RIFF files.
struct RiffFile {
    private static let formatId = 0x666D_7420
    private static let factId = 0x6661_6374
    private static let samplerId = 0x736D_706C
    private static let dataId = 0x6461_7461

    /// Real files have less than ten parts. The limit ends files that are full of zeros.
    private static let maxParts = 10_000

    /// Content of the "fmt " part.
    let format: [UInt8]
    /// Number of samples from the "fact" part, -1 when there is none.
    let samples: Int
    /// Samples at the start that belong to the encoder, only in AT9 files.
    let delay: Int
    /// First and last sample of the first loop as stored, or nil.
    let loop: SampleRange?
    let dataStart: Int
    let dataSize: Int

    static func read(_ source: RandomSource, _ name: String) throws -> RiffFile {
        let head = try source.readUpTo(0, 12)
        if !head.hasAt(0, "RIFF") || !head.hasAt(8, "WAVE") { throw UserException(t("{0} is not a WAV or AT9 file.", name)) }

        var format: [UInt8] = []
        var samples = -1
        var dataStart = 0
        var dataSize = -1
        var delay = 0
        var loop: SampleRange?
        var position = 12
        var parts = 0
        let end = source.size
        while position + 8 <= end && parts < maxParts {
            parts += 1
            let part = try source.readAt(position, 8)
            let size = part.u32le(4)
            position += 8
            switch part.u32be(0) {
            case formatId: format = try source.readUpTo(position, min(size, 256))
            case factId:
                let content = try source.readUpTo(position, min(size, 256))
                if content.count >= 4 {
                    samples = content.u32le(0)
                    delay = content.count >= 12 ? min(content.u32le(8), 1 << 16) : 0
                }
            case samplerId:
                let content = try source.readUpTo(position, min(size, 256))
                if content.count >= 60 && content.u32le(28) > 0 { loop = SampleRange(first: content.u32le(44), last: content.u32le(48)) }
            case dataId:
                // Recording programs write 0 or the maximum when they are stopped too early.
                dataStart = position
                dataSize = min(size, end - position)
            default: break
            }
            position += size + (size & 1)
        }
        if format.count < 16 || dataSize < 0 { throw UserException(t("{0} has no sound data.", name)) }
        return RiffFile(format: format, samples: samples, delay: delay, loop: loop, dataStart: dataStart, dataSize: dataSize)
    }
}
