import Foundation

/// Unpacks LZMA data without a header of its own.
final class LzmaInput: ByteInput {
    private let packed: PackedBuffer
    private let decoder: LzmaDecoder
    private var coder: RangeDecoder

    /// - Parameters:
    ///   - properties: One byte for the settings and four bytes for the size of the dictionary.
    ///   - total: Size of the unpacked data. A longer one is an error of the archive, but does no harm.
    init(_ input: ByteInput, _ properties: [UInt8], _ total: Int) throws {
        if properties.count < 5 { throw DataFormatException("The settings of LZMA are missing.") }
        decoder = try LzmaDecoder(UnpackWindow(properties.u32le(1), total: total))
        try decoder.setProperties(properties.u8(0))
        packed = try PackedBuffer(input, slack: LzmaDecoder.mostPerSymbol)
        if packed.end - packed.start < RangeDecoder.headSize { throw EOFException() }
        coder = try RangeDecoder(packed.start)
    }

    override func read(_ target: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        if count == 0 { return 0 }
        while decoder.window.available == 0 {
            if decoder.hasEnded { return -1 }
            if coder.next > packed.last {
                if packed.isAtEnd { throw EOFException() }
                coder.next = try packed.refill(coder.next)
            }
            _ = try decoder.decode(count, &coder, packed.last)
        }
        return decoder.window.take(target, count)
    }

    override func close() { packed.close() }
}

/// Unpacks LZMA2 data: chunks of LZMA data with their sizes in front.
final class Lzma2Input: ByteInput {
    private static let mostPacked = 1 << 16

    private let input: ByteInput
    private let window: UnpackWindow
    private let decoder: LzmaDecoder
    private let chunk: WorkMemory

    /// Nil for a chunk that is not packed.
    private var coder: RangeDecoder?
    /// End of the packed data of the chunk.
    private var end: UnsafePointer<UInt8>
    /// Bytes of the chunk that are not unpacked yet.
    private var left = 0
    private var needsReset = true
    private var needsProperties = true
    private var hasEnded = false

    /// - Parameters:
    ///   - dictionary: The byte that stands for the size of the dictionary.
    ///   - total: Size of the unpacked data when it is known.
    init(_ input: ByteInput, _ dictionary: Int, total: Int? = nil) throws {
        if dictionary > 40 { throw DataFormatException("The size of the dictionary is damaged.") }
        self.input = input
        window = try UnpackWindow(dictionary == 40 ? 0xFFFF_FFFF : (2 | dictionary & 1) << (dictionary / 2 + 11), total: total)
        decoder = LzmaDecoder(window)
        chunk = try WorkMemory(Self.mostPacked + LzmaDecoder.mostPerSymbol)
        end = UnsafePointer(chunk.bytes)
    }

    override func read(_ target: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        if count == 0 { return 0 }
        while window.available == 0 {
            if left == 0 {
                if hasEnded { return -1 }
                try nextChunk()
            } else if var coder {
                let read = try decoder.decode(min(count, left), &coder, end)
                left -= read
                if left == 0 { coder.normalize() }
                // A chunk has to end exactly with its last packed byte.
                if decoder.hasEnded || read == 0 || left == 0 && (coder.next != end || coder.code != 0 || decoder.pending > 0) { throw Self.damage() }
                self.coder = coder
            } else {
                left -= try window.put(input, min(count, left))
            }
        }
        return window.take(target, count)
    }

    private static func damage() -> DataFormatException { DataFormatException("A chunk of LZMA2 is damaged.") }

    private func byte() throws -> Int {
        let byte = try input.read()
        if byte < 0 { throw EOFException() }
        return byte
    }

    private func nextChunk() throws {
        let control = try byte()
        if control == 0 {
            hasEnded = true
            return
        }
        if control >= 0xE0 || control == 1 {
            window.reset()
            needsReset = false
            needsProperties = true
        } else if needsReset {
            throw Self.damage()
        }
        if control < 0x80 {
            if control > 2 { throw Self.damage() }
            left = try byte() << 8 + byte() + 1
            coder = nil
            return
        }
        left = try (control & 0x1F) << 16 + byte() << 8 + byte() + 1
        let size = try byte() << 8 + byte() + 1
        if control >= 0xC0 {
            try decoder.setProperties(byte(), isLimited: true)
            needsProperties = false
        } else if needsProperties {
            throw Self.damage()
        } else if control >= 0xA0 {
            decoder.reset()
        }
        if size < RangeDecoder.headSize { throw Self.damage() }
        var done = 0
        while done < size {
            let read = try input.read(chunk.bytes + done, size - done)
            if read < 0 { throw EOFException() }
            done += read
        }
        (chunk.bytes + size).update(repeating: 0, count: LzmaDecoder.mostPerSymbol)
        end = UnsafePointer(chunk.bytes + size)
        coder = try RangeDecoder(chunk.bytes)
    }

    override func close() { input.close() }
}
