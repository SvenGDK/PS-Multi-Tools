import Foundation

/// Lets libc.prx of newer games start on firmware 6.xx: the import of one function that the firmware does not have is replaced by another one.
/// Imports are stored as text with the hashed name of the function.
enum LibcPatch {
    private static let missing = "4h6F1LLbTiw#A#B".latin1
    private static let replacement = "IWIBBdTHit4#A#B".latin1
    private static let block = 1 << 18

    static func isApplied(_ library: RandomSource, operation: Operation = Operation()) throws -> Bool {
        try find(library, missing, operation).isEmpty && !find(library, replacement, operation).isEmpty
    }

    /// Writes the changed library and returns the number of changed places.
    static func apply(_ library: RandomSource, _ target: RandomTarget, _ operation: Operation) throws -> Int {
        let places = try find(library, missing, operation)
        let output = TargetOutput(target)
        try library.copyTo(output, operation)
        try output.flush()
        for place in places { try target.write(place, replacement) }
        return places.count
    }

    private static func find(_ library: RandomSource, _ text: [UInt8], _ operation: Operation) throws -> [Int] {
        var places: [Int] = []
        var position = 0
        while position + text.count <= library.size {
            try operation.throwIfCancelled()
            let data = try library.readUpTo(position, block)
            let at = data.indexOf(text)
            if at >= 0 { places.append(position + at) }
            // The text can begin in one block and end in the next one.
            position += at >= 0 ? at + text.count : max(1, data.count - text.count + 1)
        }
        return places
    }
}
