import Foundation

/// Keeps the last blocks of a source, because the headers of a package are read in many small pieces. Without it a package on a web server would need a request
/// for each of them. Large pieces go directly to the source.
final class ReadAheadSource: RandomSource, @unchecked Sendable {
    private static let blockSize = 1 << 16
    private static let mostBlocks = 16

    private let source: RandomSource
    private let lock = Lock()
    /// The block that was used last is at the end.
    private var blocks: [(number: Int, data: [UInt8])] = []
    let size: Int

    private init(_ source: RandomSource) {
        self.source = source
        size = source.size
    }

    /// A source that keeps its blocks already stays as it is.
    static func of(_ source: RandomSource) -> ReadAheadSource { source as? ReadAheadSource ?? ReadAheadSource(source) }

    func read(_ position: Int, _ buffer: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        if position >= size { return -1 }
        if count >= Self.blockSize { return try source.read(position, buffer, count) }
        let data = try block(position / Self.blockSize)
        let inside = position % Self.blockSize
        let part = min(count, data.count - inside)
        data.withUnsafeBytes { if part > 0 { buffer.copyMemory(from: $0.baseAddress! + inside, byteCount: part) } }
        return part
    }

    private func block(_ number: Int) throws -> [UInt8] {
        try lock.run {
            if let index = blocks.lastIndex(where: { $0.number == number }) {
                if index < blocks.count - 1 { blocks.append(blocks.remove(at: index)) }
            } else {
                let start = number * Self.blockSize
                blocks.append((number, try source.readAt(start, min(Self.blockSize, size - start))))
                if blocks.count > Self.mostBlocks { blocks.removeFirst() }
            }
            return blocks[blocks.count - 1].data
        }
    }

    func close() { source.close() }
}
