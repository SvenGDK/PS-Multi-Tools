import Foundation

/// Reads zlib data of any size block by block.
enum ZlibReader {
    /// How the data ends.
    enum End {
        case complete
        /// The data or its checksum is wrong.
        case damaged
        /// The data ends too early. Everything in front of its end was passed on.
        case cut
    }

    /// Passes the decompressed data on and tells how it ends.
    /// - Parameters:
    ///   - smallStart: Number of bytes at the start that come in small pieces. A piece with a damage is lost completely.
    ///   - sink: Gets a buffer and the number of bytes in it.
    @discardableResult
    static func read(_ source: RandomSource, _ position: Int, _ size: Int, smallStart: Int = 0, _ sink: ([UInt8], Int) throws -> Void) throws -> End {
        let inflater = Inflater()
        defer { inflater.close() }
        var input = bytes(max(1, min(size, 1 << 16)))
        var output = bytes(1 << 16)
        var at = 0
        var total = 0
        // The checksum comes behind the last byte of the data, so only the end tells whether it is right.
        while !inflater.isFinished {
            let count: Int
            do {
                count = try inflater.inflate(&output, count: total < smallStart ? 64 : output.count)
            } catch is DataFormatException {
                return .damaged
            }
            if count > 0 {
                total += count
                try sink(output, count)
                continue
            }
            if inflater.needsDictionary { return .damaged }
            if inflater.isFinished { break }
            if at >= size { return .cut }
            let read = try source.read(position + at, &input, count: min(size - at, input.count))
            if read <= 0 { return .cut }
            inflater.setInput(input, count: read)
            at += read
        }
        return .complete
    }
}
