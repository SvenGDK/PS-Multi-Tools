import Foundation

/// BC7: eight modes with one to three pairs of colors for each block.
struct Bc7Decoder: BlockDecoder {
    private struct Mode {
        /// Number of color pairs.
        let parts: Int
        /// Number of bits for the pattern that gives every pixel its pair.
        let partBits: Int
        /// Number of bits for the color that changes its place with alpha.
        let turnBits: Int
        /// 1 when a bit tells which indices are for the colors.
        let choiceBits: Int
        let colorBits: Int
        let alphaBits: Int
        /// 1 when every color has its own lowest bit.
        let ownBits: Int
        /// 1 when the two colors of a pair have a common lowest bit.
        let sharedBits: Int
        let indexBits: Int
        /// Length of the second indices, 0 when there are none.
        let alphaIndexBits: Int

        init(_ values: [Int]) {
            parts = values[0]
            partBits = values[1]
            turnBits = values[2]
            choiceBits = values[3]
            colorBits = values[4]
            alphaBits = values[5]
            ownBits = values[6]
            sharedBits = values[7]
            indexBits = values[8]
            alphaIndexBits = values[9]
        }
    }

    private static let modes: UnsafeBufferPointer<Mode> = permanentTable([
        Mode([3, 4, 0, 0, 4, 0, 1, 0, 3, 0]),
        Mode([2, 6, 0, 0, 6, 0, 0, 1, 3, 0]),
        Mode([3, 6, 0, 0, 5, 0, 0, 0, 2, 0]),
        Mode([2, 6, 0, 0, 7, 0, 1, 0, 2, 0]),
        Mode([1, 0, 2, 1, 5, 6, 0, 0, 2, 3]),
        Mode([1, 0, 2, 0, 7, 8, 0, 0, 2, 2]),
        Mode([1, 0, 0, 0, 7, 7, 1, 0, 4, 0]),
        Mode([2, 6, 0, 0, 5, 5, 1, 0, 2, 0]),
    ])

    // A color is one number with 16 bits for each part: blue, green, red and alpha from the lowest bits on. So one multiplication works for all of them.
    private static let ones: UInt64 = 0x0001_0001_0001_0001
    private static let bytes: UInt64 = 0x00FF_00FF_00FF_00FF
    private static let withoutAlpha: UInt64 = 0x0000_FFFF_FFFF_FFFF

    private let modes = Self.modes
    private let weights = BlockTables.weights
    private let twoParts = BlockTables.twoParts
    private let threeParts = BlockTables.threeParts
    private let twoAnchors = BlockTables.twoAnchors
    private let threeAnchorsSecond = BlockTables.threeAnchorsSecond
    private let threeAnchorsThird = BlockTables.threeAnchorsThird

    func decode(_ block: UnsafePointer<UInt8>, _ pixels: UnsafeMutablePointer<UInt32>) {
        let number = block[0].trailingZeroBitCount
        if number > 7 {
            for i in 0..<16 { pixels[i] = damagedBlock }
            return
        }
        let mode = modes[number]
        var bits = BlockBits(block)
        _ = bits.read(number + 1)
        let partition = Int(bits.read(mode.partBits))
        let turn = bits.read(mode.turnBits)
        let isSwapped = bits.read(mode.choiceBits) == 1

        // The number of the pair for each pixel, with two bits. The first pixel of each pair has an index with one bit less, its highest one is always zero.
        var pattern: UInt32 = 0
        var anchors: UInt32 = 1
        if mode.parts == 2 {
            pattern = twoParts[partition]
            anchors |= 1 &<< UInt32(twoAnchors[partition])
        } else if mode.parts == 3 {
            pattern = threeParts[partition]
            anchors |= 1 &<< UInt32(threeAnchorsSecond[partition])
            anchors |= 1 &<< UInt32(threeAnchorsThird[partition])
        }

        withUnsafeTemporaryAllocation(of: UInt64.self, capacity: 6 + 32) { memory in
            let ends = memory.baseAddress!
            readEnds(mode, &bits, ends)
            // The weights for the colors and for alpha. Without second indices both are the same.
            let first = ends + 6
            let second = first + 16
            readWeights(mode.indexBits, anchors, &bits, first)
            if mode.alphaIndexBits > 0 { readWeights(mode.alphaIndexBits, 1, &bits, second) }
            let forColors = isSwapped ? second : first
            let forAlpha = mode.alphaIndexBits == 0 || isSwapped ? first : second

            for i in 0..<16 {
                let place = UInt32(truncatingIfNeeded: i)
                let pair = mode.parts == 1 ? 0 : mode.parts == 2 ? pattern &>> place & 1 : pattern &>> (place &* 2) & 3
                let from = ends[Int(pair) * 2]
                let to = ends[Int(pair) * 2 + 1]
                let colors = Self.mix(from & Self.withoutAlpha, to & Self.withoutAlpha, forColors[i])
                let alpha = Self.mix(from >> 48, to >> 48, forAlpha[i])
                pixels[i] = Self.pack(colors & Self.withoutAlpha | alpha << 48)
            }
        }
        if turn > 0 { swapAlpha(pixels, 24 - turn * 8) }
    }

    /// The color between two others for a weight from 0 to 64.
    @inline(__always)
    private static func mix(_ from: UInt64, _ to: UInt64, _ weight: UInt64) -> UInt64 { (from &* (64 &- weight) &+ to &* weight &+ 32 &* ones) &>> 6 & bytes }

    /// 8 instead of 16 bits for each part.
    @inline(__always)
    private static func pack(_ color: UInt64) -> UInt32 {
        let pairs = (color | color &>> 8) & 0x0000_FFFF_0000_FFFF
        return UInt32(truncatingIfNeeded: pairs | pairs &>> 16)
    }

    /// One color has changed its place with alpha. Colors with fewer bits than alpha get more exact this way.
    private func swapAlpha(_ pixels: UnsafeMutablePointer<UInt32>, _ shift: UInt32) {
        let kept = ~(0xFF00_0000 | 0xFF &<< shift)
        for i in 0..<16 {
            let pixel = pixels[i]
            let color = pixel &>> shift & 0xFF
            pixels[i] = pixel & kept | (pixel >> 24) &<< shift | color << 24
        }
    }

    /// The colors stand one after the other: red of all, green of all, blue of all, alpha of all, then the lowest bits.
    private func readEnds(_ mode: Mode, _ bits: inout BlockBits, _ ends: UnsafeMutablePointer<UInt64>) {
        let count = mode.parts * 2
        for i in 0..<count { ends[i] = UInt64(bits.read(mode.colorBits)) << 32 }
        for i in 0..<count { ends[i] |= UInt64(bits.read(mode.colorBits)) << 16 }
        for i in 0..<count { ends[i] |= UInt64(bits.read(mode.colorBits)) }
        for i in 0..<count { ends[i] |= UInt64(bits.read(mode.alphaBits)) << 48 }
        let extra = mode.ownBits | mode.sharedBits
        let colorSize = UInt64(truncatingIfNeeded: mode.colorBits + extra)
        let alphaSize = UInt64(truncatingIfNeeded: mode.alphaBits + extra)
        var lowest: UInt64 = 0
        for i in 0..<count {
            var end = ends[i]
            if extra == 1 {
                if mode.ownBits == 1 || i & 1 == 0 { lowest = UInt64(bits.read(1)) }
                end = end &<< 1 | lowest &* Self.ones
            }
            // The highest bits fill the missing low ones.
            let colors = (end & Self.withoutAlpha) &<< (8 &- colorSize)
            let alpha = (end >> 48) &<< (8 &- alphaSize)
            let filled = mode.alphaBits == 0 ? 255 : alpha | alpha &>> alphaSize
            ends[i] = (colors | colors &>> colorSize) & Self.bytes | filled << 48
        }
    }

    private func readWeights(_ size: Int, _ anchors: UInt32, _ bits: inout BlockBits, _ target: UnsafeMutablePointer<UInt64>) {
        let table = weights.baseAddress! + 1 << size
        for i in 0..<16 {
            let isAnchor = anchors &>> UInt32(truncatingIfNeeded: i) & 1
            target[i] = UInt64(table[Int(bits.read(size - Int(isAnchor)))])
        }
    }
}
