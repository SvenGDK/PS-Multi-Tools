import Foundation

private let footerSize = 12

private func damaged() -> FormatException { FormatException(t("The patch file is damaged. It points outside of the files.")) }

/// A BPS patch (format BPS1): the difference between two files with checksums of both and of the patch itself. All files are read in small parts, so they
/// can have up to 1 GB.
final class BpsPatch {
    /// Files up to 1 GB can be patched.
    static let maxSize = 1 << 30
    private static let maxText = 1 << 24

    let sourceSize: Int
    let targetSize: Int

    /// CRC-32 of the file the patch was made for.
    let sourceCrc: Int
    let targetCrc: Int

    /// Free text of the creator, normally empty.
    let metadata: String

    private let actions: Int
    private let openPatch: () throws -> RandomSource

    private init(_ openPatch: @escaping () throws -> RandomSource) throws {
        self.openPatch = openPatch
        let patch = try openPatch()
        defer { patch.close() }
        if try patch.size < 4 + 3 + footerSize || !patch.readAt(0, 4).hasAt(0, "BPS1") { throw FormatException(t("This is not a BPS patch.")) }
        let footer = try patch.readAt(patch.size - footerSize, footerSize)
        if try Self.crcOf(patch, patch.size - 4) != footer.u32le(8) { throw FormatException(t("The patch file is damaged. Its checksum is wrong.")) }
        let reader = PatchReader(patch, 4)
        sourceSize = try reader.number()
        targetSize = try reader.number()
        let text = try reader.number()
        if text > reader.end - reader.position || text > Self.maxText { throw FormatException(t("The patch file is damaged. Its header is invalid.")) }
        if sourceSize > Self.maxSize || targetSize > Self.maxSize { throw UserException(t("The patch is made for files over 1 GB, which cannot be patched here.")) }
        metadata = try patch.readAt(reader.position, text).text()
        actions = reader.position + text
        sourceCrc = footer.u32le(0)
        targetCrc = footer.u32le(4)
    }

    /// Reads a patch and checks its own checksum.
    static func open(_ file: StorageFile) throws -> BpsPatch {
        if file.size > maxSize { throw UserException(t("{0} is larger than 1 GB.", file.name)) }
        return try BpsPatch { try file.open() }
    }

    static func parse(_ data: [UInt8]) throws -> BpsPatch { try BpsPatch { MemorySource(data) } }

    /// A CRC-32 as eight signs.
    static func crcText(_ crc: Int) -> String { hex(crc, digits: 8) }

    static func crcOf(_ source: RandomSource, _ count: Int, operation: Operation = Operation()) throws -> Int {
        let crc = Crc32()
        var buffer = bytes(max(1, min(count, 1 << 18)))
        var position = 0
        while position < count {
            try operation.throwIfCancelled()
            let read = try source.read(position, &buffer, count: min(count - position, buffer.count))
            if read <= 0 { throw EOFException() }
            crc.update(buffer, count: read)
            position += read
        }
        return crc.value
    }

    // Applying

    /// True when the patch was made for this file.
    func fits(_ source: RandomSource, operation: Operation = Operation()) throws -> Bool {
        try source.size == sourceSize && Self.crcOf(source, source.size, operation: operation) == sourceCrc
    }

    /// Applies the patch. Stops when the file is not the one the patch was made for. When this fails, the target is incomplete.
    func apply(_ source: RandomSource, _ target: RandomTarget, _ operation: Operation) throws {
        let crc = try Self.crcOf(source, source.size, operation: operation)
        if source.size != sourceSize || crc != sourceCrc {
            throw UserException(Texts.sentences(
                t("The patch is made for another file."), source.size == targetSize && crc == targetCrc ? t("It is already patched.") : nil,
                t("Needed: {0} with CRC-32 {1}. Chosen: {2} with CRC-32 {3}.", Counts.bytes(sourceSize), Self.crcText(sourceCrc), Counts.bytes(source.size), Self.crcText(crc))
            ))
        }

        let patch = try openPatch()
        defer { patch.close() }
        let reader = PatchReader(patch, actions)
        let original = PagedBytes(source)
        let output = PatchedOutput(target)
        var sourceOffset = 0
        var targetOffset = 0
        var reported = 0
        while reader.position < reader.end {
            let action = try reader.number()
            let count = action >> 2 + 1
            if count > targetSize - output.written { throw damaged() }
            switch action & 3 {
            case 0:
                if output.written + count > source.size { throw damaged() }
                try original.forEachPiece(output.written, count) { try output.add($0, $1) }
            case 1:
                if count > reader.end - reader.position { throw damaged() }
                try reader.copy(count) { try output.add($0, $1) }
            case 2:
                sourceOffset += try reader.signed()
                if sourceOffset < 0 || sourceOffset + count > source.size { throw damaged() }
                try original.forEachPiece(sourceOffset, count) { try output.add($0, $1) }
                sourceOffset += count
            default:
                targetOffset += try reader.signed()
                if targetOffset < 0 || targetOffset >= output.written { throw damaged() }
                try output.repeatPart(targetOffset, count)
                targetOffset += count
            }
            // Many actions are only for some bytes.
            if output.written - reported >= 1 << 16 {
                reported = output.written
                try operation.report(reported, targetSize)
            }
        }
        try output.finish()
        if output.written != targetSize || output.crc.value != targetCrc { throw FormatException(t("The patched file has a wrong checksum. The patch is damaged.")) }
        try operation.report(targetSize, targetSize)
    }

    /// Applies the patch to data in memory.
    func apply(_ source: [UInt8], operation: Operation = Operation()) throws -> [UInt8] {
        let target = MemoryTarget()
        try apply(MemorySource(source), target, operation)
        return target.data
    }

    // Creating

    /// Creates a patch that turns one file into another.
    static func create(_ source: RandomSource, _ target: RandomSource, _ output: ByteOutput, _ operation: Operation, metadata: String = "") throws {
        if source.size > maxSize || target.size > maxSize { throw UserException(t("The file is too large.")) }
        try PatchCreator(source, target, PatchOutput(output), operation).write(metadata)
    }

    static func create(_ source: [UInt8], _ target: [UInt8], metadata: String = "") throws -> [UInt8] {
        let output = ByteArrayOutput()
        try create(MemorySource(source), MemorySource(target), output, Operation(), metadata: metadata)
        return output.data
    }
}

/// Reads the numbers and data of a patch one after the other.
private final class PatchReader {
    let end: Int
    private(set) var position: Int
    private let patch: RandomSource
    private var buffer = bytes(1 << 16)
    private var start = 0
    private var filled = 0

    init(_ patch: RandomSource, _ position: Int) {
        self.patch = patch
        self.position = position
        end = patch.size - footerSize
    }

    private func fill() throws {
        start = position
        filled = try patch.read(position, &buffer)
        if filled <= 0 { throw damaged() }
    }

    private func next() throws -> Int {
        if position >= end { throw damaged() }
        if position < start || position >= start + filled { try fill() }
        position += 1
        return Int(buffer[position - 1 - start])
    }

    func number() throws -> Int {
        var value = 0
        var shift = 1
        while true {
            if shift > 1 << 42 { throw damaged() }
            let next = try next()
            value += (next & 0x7F) * shift
            if next & 0x80 != 0 { return value }
            shift <<= 7
            value += shift
        }
    }

    func signed() throws -> Int {
        let value = try number()
        return value & 1 != 0 ? -(value >> 1) : value >> 1
    }

    /// Passes the next bytes on in pieces.
    func copy(_ count: Int, _ action: (UnsafeRawPointer, Int) throws -> Void) throws {
        var left = count
        while left > 0 {
            if position < start || position >= start + filled { try fill() }
            let inside = position - start
            let part = min(left, filled - inside)
            try buffer.withUnsafeBytes { try action($0.baseAddress! + inside, part) }
            position += part
            left -= part
        }
    }
}

/// The new file. Finished pages are written at once, and older ones are read again when the patch needs them.
private final class PatchedOutput {
    private static let patternSize = 2 * PagedBytes.pageSize

    let crc = Crc32()
    private(set) var written = 0
    private let target: RandomTarget
    private let before: PagedBytes
    private let page = UnsafeMutableRawPointer.allocate(byteCount: PagedBytes.pageSize, alignment: 16)
    private let pattern = UnsafeMutableRawPointer.allocate(byteCount: patternSize, alignment: 16)

    init(_ target: RandomTarget) {
        self.target = target
        before = PagedBytes(target)
    }

    deinit {
        page.deallocate()
        pattern.deallocate()
    }

    func add(_ data: UnsafeRawPointer, _ count: Int) throws {
        var from = data
        var left = count
        while left > 0 {
            let inside = written & PagedBytes.mask
            let part = min(left, PagedBytes.pageSize - inside)
            (page + inside).copyMemory(from: from, byteCount: part)
            written += part
            from += part
            left -= part
            if inside + part == PagedBytes.pageSize { try flush(PagedBytes.pageSize) }
        }
    }

    private func flush(_ count: Int) throws {
        crc.update(UnsafeRawBufferPointer(start: page, count: count))
        try target.write(written - count, page, count)
    }

    func finish() throws {
        let rest = written & PagedBytes.mask
        if rest > 0 { try flush(rest) }
    }

    /// Copies a part of the new file. The part can go on into what this call writes: a short pattern repeats itself.
    func repeatPart(_ position: Int, _ count: Int) throws {
        let distance = written - position
        var left = count
        if distance >= count || distance > Self.patternSize {
            var at = position
            while left > 0 {
                let part = min(left, distance, Self.patternSize)
                try read(at, part)
                try add(pattern, part)
                at += part
                left -= part
            }
            return
        }
        var filled = distance
        try read(position, filled)
        // Whole patterns, as many as fit and are needed.
        let size = min(count, Self.patternSize / filled * filled)
        while filled < size {
            let part = min(filled, size - filled)
            (pattern + filled).copyMemory(from: pattern, byteCount: part)
            filled += part
        }
        while left > 0 {
            let part = min(left, size)
            try add(pattern, part)
            left -= part
        }
    }

    /// Puts a part of the new file into `pattern`. Its end can still be in memory only.
    private func read(_ position: Int, _ count: Int) throws {
        let stored = written & ~PagedBytes.mask
        var filled = 0
        if position < stored {
            try before.forEachPiece(position, min(count, stored - position)) { data, part in
                (pattern + filled).copyMemory(from: data, byteCount: part)
                filled += part
            }
        }
        if filled < count { (pattern + filled).copyMemory(from: page + (position + filled - stored), byteCount: count - filled) }
    }
}

/// Collects the bytes of a new patch, so they go on in large blocks, and calculates their checksum.
private final class PatchOutput {
    private static let blockSize = 1 << 16
    private let output: ByteOutput
    private let crc = Crc32()
    private var block: [UInt8] = []

    init(_ output: ByteOutput) {
        self.output = output
        block.reserveCapacity(Self.blockSize + 64)
    }

    /// The checksum of everything up to here.
    func checksum() throws -> Int {
        try flush()
        return crc.value
    }

    func write(_ byte: UInt8) throws {
        block.append(byte)
        if block.count >= Self.blockSize { try flush() }
    }

    func write(_ data: UnsafeRawPointer, _ count: Int) throws {
        block.append(contentsOf: UnsafeRawBufferPointer(start: data, count: count))
        if block.count >= Self.blockSize { try flush() }
    }

    func write(_ data: [UInt8]) throws {
        block.append(contentsOf: data)
        if block.count >= Self.blockSize { try flush() }
    }

    func flush() throws {
        crc.update(block)
        try output.write(block)
        block.removeAll(keepingCapacity: true)
    }
}

/// The last place of every sequence of eight bytes, found by a hash. The bytes themselves are kept as well, because looking them up in a large file is slow.
private final class PatchPlaces {
    private static let bits = 18
    let positions = UnsafeMutablePointer<Int32>.allocate(capacity: 1 << bits)
    let values = UnsafeMutablePointer<UInt64>.allocate(capacity: 1 << bits)

    init() {
        positions.initialize(repeating: -1, count: 1 << Self.bits)
        values.initialize(repeating: 0, count: 1 << Self.bits)
    }

    deinit {
        positions.deallocate()
        values.deallocate()
    }

    @inline(__always)
    func put(_ value: UInt64, _ position: Int) {
        let key = Self.keyOf(value)
        positions[key] = Int32(truncatingIfNeeded: position)
        values[key] = value
    }

    @inline(__always)
    static func keyOf(_ value: UInt64) -> Int { Int((value &* 0x9E37_79B9_7F4A_7C15) >> UInt64(64 - bits)) }
}

private struct PatchCreator {
    private static let minMatch = 8
    private let sourceFile: RandomSource
    private let targetFile: RandomSource
    private let output: PatchOutput
    private let operation: Operation
    private let source: PagedBytes
    private let target: PagedBytes

    init(_ source: RandomSource, _ target: RandomSource, _ output: PatchOutput, _ operation: Operation) {
        sourceFile = source
        targetFile = target
        self.output = output
        self.operation = operation
        self.source = PagedBytes(source)
        self.target = PagedBytes(target)
    }

    func write(_ metadata: String) throws {
        try output.write("BPS1".latin1)
        try writeNumber(source.size)
        try writeNumber(target.size)
        let text = metadata.utf8Bytes
        try writeNumber(text.count)
        try output.write(text)
        try writeActions()
        try writeChecksum(BpsPatch.crcOf(sourceFile, sourceFile.size, operation: operation))
        try writeChecksum(BpsPatch.crcOf(targetFile, targetFile.size, operation: operation))
        try writeChecksum(output.checksum())
        try output.flush()
    }

    private func writeChecksum(_ value: Int) throws {
        var number = bytes(4)
        number.putI32le(0, value)
        try output.write(number)
    }

    private func writeActions() throws {
        let inSource = PatchPlaces()
        let inTarget = PatchPlaces()
        var next = 0
        while next <= source.size - Self.minMatch {
            if next & 0xFFFF == 0 { try operation.throwIfCancelled() }
            inSource.put(try source.long(next), next)
            next += 1
        }

        var position = 0
        var literal = 0
        var hashed = 0
        var reported = 0
        var sourceOffset = 0
        var targetOffset = 0
        while position < target.size {
            if position - reported >= 1 << 16 {
                try operation.report(position, target.size)
                reported = position
            }
            // Unchanged data at the same position needs no address, so it is taken first.
            var length = position < source.size ? try commonLength(position, source, position, 0) : 0
            var kind = 0
            var from = 0
            if length < 32 && position + Self.minMatch <= target.size {
                while hashed < position {
                    inTarget.put(try target.long(hashed), hashed)
                    hashed += 1
                }
                let value = try target.long(position)
                let key = PatchPlaces.keyOf(value)
                let best = try match(value, inSource, key, source, position)
                if best > length + 4 {
                    length = best
                    kind = 2
                    from = Int(inSource.positions[key])
                }
                let nearer = try match(value, inTarget, key, target, position)
                if nearer > length + 4 {
                    length = nearer
                    kind = 3
                    from = Int(inTarget.positions[key])
                }
            }
            if length < (kind == 0 ? 4 : Self.minMatch) && !(kind == 0 && length > 0 && position + length == target.size) {
                position += 1
                literal += 1
                continue
            }

            try flush(position, literal)
            literal = 0
            try writeNumber((length - 1) << 2 | kind)
            if kind == 2 {
                try writeSigned(from - sourceOffset)
                sourceOffset = from + length
            }
            if kind == 3 {
                try writeSigned(from - targetOffset)
                targetOffset = from + length
            }
            position += length
        }
        try flush(position, literal)
    }

    /// Number of equal bytes at the place in the table. -1 when the table has none.
    @inline(__always)
    private func match(_ value: UInt64, _ places: PatchPlaces, _ key: Int, _ file: PagedBytes, _ position: Int) throws -> Int {
        let place = Int(places.positions[key])
        if place < 0 { return -1 }
        let difference = value ^ places.values[key]
        if difference != 0 { return difference.trailingZeroBitCount / 8 }
        return try commonLength(position, file, place, Self.minMatch)
    }

    /// Number of equal bytes from two places on. The first `known` ones were compared already.
    private func commonLength(_ position: Int, _ file: PagedBytes, _ place: Int, _ known: Int) throws -> Int {
        let most = min(target.size - position, file.size - place)
        var length = known
        while length < most {
            let difference = try target.long(position + length) ^ file.long(place + length)
            if difference != 0 { return min(most, length + difference.trailingZeroBitCount / 8) }
            length += 8
        }
        return most
    }

    /// Writes the bytes before a position that were found nowhere.
    private func flush(_ position: Int, _ literal: Int) throws {
        if literal == 0 { return }
        try writeNumber((literal - 1) << 2 | 1)
        try target.forEachPiece(position - literal, literal) { try output.write($0, $1) }
    }

    private func writeNumber(_ value: Int) throws {
        var left = value
        while true {
            let part = UInt8(left & 0x7F)
            left >>= 7
            if left == 0 { return try output.write(part | 0x80) }
            try output.write(part)
            left -= 1
        }
    }

    private func writeSigned(_ value: Int) throws { try writeNumber(abs(value) << 1 | (value < 0 ? 1 : 0)) }
}

/// Data in memory that grows while it is written.
private final class MemoryTarget: RandomTarget {
    private(set) var data: [UInt8] = []

    var size: Int { data.count }

    func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) -> Int {
        if position >= data.count { return -1 }
        let part = min(count, data.count - position)
        data.withUnsafeBytes { buffer.copyMemory(from: $0.baseAddress! + position, byteCount: part) }
        return part
    }

    func write(_ position: Int, _ buffer: UnsafeRawPointer, _ count: Int) {
        if count == 0 { return }
        // A patch writes from the start to the end.
        if position == data.count { return data.append(contentsOf: UnsafeRawBufferPointer(start: buffer, count: count)) }
        if data.count < position + count { truncate(position + count) }
        data.withUnsafeMutableBytes { ($0.baseAddress! + position).copyMemory(from: buffer, byteCount: count) }
    }

    func truncate(_ size: Int) {
        if size < data.count { data.removeLast(data.count - size) } else { data.append(contentsOf: repeatElement(0, count: size - data.count)) }
    }
}
