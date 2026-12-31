/*
 * The numbers in this file and the arithmetic of the whole JPEG XR decoder follow jxrlib, the reference program for this format:
 *
 * Copyright © Microsoft Corp.
 * All rights reserved.
 *
 * Redistribution and use in source and binary forms, with or without
 * modification, are permitted provided that the following conditions are met:
 *
 * - Redistributions of source code must retain the above copyright notice,
 *   this list of conditions and the following disclaimer.
 * - Redistributions in binary form must reproduce the above copyright notice,
 *   this list of conditions and the following disclaimer in the documentation
 *   and/or other materials provided with the distribution.
 *
 * THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
 * AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
 * IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE
 * ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE
 * LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR
 * CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF
 * SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS
 * INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN
 * CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE)
 * ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE
 * POSSIBILITY OF SUCH DAMAGE.
 */
import Foundation

/// Code tables, orders and positions of the JPEG XR format.
enum JpegXrTables {
    typealias Table = UnsafeBufferPointer<Int32>
    typealias Places = UnsafeBufferPointer<Int>

    /// Bits that ``runs`` looks at.
    static let runBits = 7

    // The codes by number of symbols, one or more tables each. Every symbol has two numbers: the code and its length.
    // The changes tell how a symbol moves the balance that selects the next table.
    static let codes4 = JpegXrCodes(codes: [[1, 1, 1, 2, 0, 3, 1, 3]], changes: [])

    static let codes5 = JpegXrCodes(codes: [[1, 1, 1, 2, 1, 3, 0, 4, 1, 4], [1, 1, 0, 3, 1, 3, 2, 3, 3, 3]], changes: [[0, -1, 0, 1, 1]])

    static let codes6 = JpegXrCodes(
        codes: [
            [1, 1, 0, 5, 1, 3, 1, 5, 1, 2, 1, 4], [1, 2, 0, 4, 2, 2, 1, 4, 3, 2, 1, 3],
            [0, 4, 1, 4, 1, 2, 2, 2, 3, 2, 1, 3], [0, 5, 1, 5, 1, 2, 1, 1, 1, 4, 1, 3],
        ],
        changes: [[-1, 1, 1, 1, 0, 1], [-2, 0, 0, 2, 0, 0], [-1, -1, 0, 1, -2, 0]]
    )

    static let codes7 = JpegXrCodes(
        codes: [[1, 2, 2, 2, 3, 2, 1, 3, 1, 4, 0, 5, 1, 5], [1, 1, 1, 2, 1, 3, 1, 4, 1, 5, 0, 6, 1, 6]], changes: [[1, 0, -1, -1, -1, -1, -1]]
    )

    static let codes8 = JpegXrCodes(codes: [[2, 2, 1, 3, 1, 5, 1, 4, 3, 2, 2, 3, 0, 5, 3, 3]], changes: [])

    static let codes9 = JpegXrCodes(
        codes: [[2, 3, 0, 5, 2, 4, 1, 5, 2, 5, 1, 1, 3, 3, 3, 5, 3, 4], [1, 1, 1, 3, 2, 3, 1, 4, 1, 6, 3, 3, 1, 5, 0, 7, 1, 7]],
        changes: [[2, 2, 1, 1, -1, -2, -2, -2, -3]]
    )

    static let codes12 = JpegXrCodes(
        codes: [
            [1, 5, 1, 6, 0, 7, 1, 7, 4, 5, 2, 3, 5, 5, 1, 1, 6, 5, 1, 4, 7, 5, 3, 3],
            [2, 4, 2, 5, 0, 6, 1, 6, 3, 4, 2, 3, 3, 5, 3, 2, 3, 3, 4, 3, 1, 5, 5, 3],
            [3, 2, 1, 3, 0, 7, 1, 7, 1, 5, 2, 3, 2, 7, 3, 3, 4, 3, 5, 3, 3, 7, 1, 4],
            [1, 3, 3, 2, 0, 7, 1, 5, 2, 5, 2, 3, 1, 7, 3, 3, 3, 5, 4, 3, 1, 6, 5, 3],
            [2, 3, 1, 1, 1, 7, 1, 4, 2, 7, 3, 3, 0, 8, 2, 4, 3, 7, 3, 4, 1, 8, 1, 5],
        ],
        changes: [
            [1, 1, 1, 1, 1, 0, 0, -1, 2, 1, 0, 0],
            [2, 2, -1, -1, -1, 0, -2, -1, 0, 0, -2, -1],
            [-1, 1, 0, 2, 0, 0, 0, 0, -2, 0, 1, 1],
            [0, 1, 0, 1, -2, 0, -1, -1, -2, -1, -2, -2],
        ]
    )

    /// Number of zeros before the next coefficient by the free places (0 to 14) and the next 7 bits: the length of the code in the lowest byte, above it the number.
    static let runs: Table = buildRuns()

    /// Start of a level by its symbol, and the number of bits that are added to it. Symbol 6 has its own code.
    static let levelStart: Table = permanentTable([2, 3, 4, 6, 10, 14])

    static let levelBits: Table = permanentTable([0, 0, 1, 2, 2, 2])

    /// First order of the coefficients in a block (position by number), for both directions and for the low frequencies.
    static let horizontalScan: Table = permanentTable([0, 5, 10, 12, 1, 2, 8, 4, 6, 9, 3, 14, 13, 7, 11, 15])

    static let verticalScan: Table = permanentTable([0, 10, 2, 12, 5, 9, 4, 8, 1, 13, 6, 15, 14, 3, 11, 7])

    static let lowScan: Table = permanentTable([0, 1, 4, 5, 2, 8, 6, 9, 3, 12, 10, 7, 13, 11, 14, 15])

    /// The low frequencies of both small chroma planes in one order, the second plane starts at 16. The number of free places belongs to the code, so the order ends at
    /// place 15.
    static let lowScan420: Table = permanentTable([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 17, 2, 18, 3, 19])

    static let lowScan422: Table = permanentTable([0, 0, 4, 20, 1, 17, 2, 18, 3, 19, 5, 21, 6, 22, 7, 23])

    /// Order of the coefficients 1 to 15 for the lowest bits, which are stored without a code.
    static let plainOrder: Places = permanentTable([5, 1, 6, 10, 12, 8, 14, 2, 4, 3, 7, 9, 13, 11, 15])

    /// Place of a low frequency of a macroblock in the coefficients of all its blocks.
    static let lowPlaces: Places = permanentTable([0, 128, 64, 208, 32, 240, 48, 224, 16, 192, 80, 144, 112, 176, 96, 160])

    static let lowPlaces420: Places = permanentTable([0, 32, 16, 48])

    static let lowPlaces422: Places = permanentTable([0, 64, 16, 80, 32, 96, 48, 112])

    /// Start of the blocks of a macroblock in the order of the file: always four blocks that form a square.
    static let blocks: Places = permanentTable([0, 64, 16, 80, 128, 192, 144, 208, 32, 96, 48, 112, 160, 224, 176, 240])

    static let blocks420: Places = permanentTable([0, 32, 16, 48])

    static let blocks422: Places = permanentTable([0, 64, 16, 80, 32, 96, 48, 112])

    private static func buildRuns() -> Table {
        let start = [1, 2, 3, 5, 7, 1, 2, 3, 5, 7, 1, 2, 3, 4, 5]
        let more = [0, 0, 1, 1, 3, 0, 0, 1, 1, 2, 0, 0, 0, 0, 1]
        // No place is free: only damaged files get to the first part, its number leads out of the block.
        var runs = [Int32](repeating: 16 << 8, count: 15 << runBits)
        for free in 1...14 {
            for next in 0..<1 << runBits {
                var length = 0
                var run = 1
                if free < 5 {
                    // One bit for each step, the last step needs none.
                    while run < free {
                        length += 1
                        if next & 1 << (runBits - length) != 0 { break }
                        run += 1
                    }
                } else {
                    let entry = Int(codes5.lookups[next << (8 - runBits)])
                    let symbol = entry >> 8 & 255 + (free >= 11 ? 0 : free >= 7 ? 5 : 10)
                    length = entry & 255
                    run = start[symbol] + (next >> (runBits - length - more[symbol])) & (1 << more[symbol] - 1)
                    length += more[symbol]
                }
                runs[free << runBits | next] = Int32(run << 8 | length)
            }
        }
        return permanentTable(runs)
    }
}

/// The code tables for one number of symbols, ready for a lookup by the next 8 bits.
struct JpegXrCodes {
    /// 256 numbers for each table: length of the code in the lowest byte, then the symbol and the changes of both balances.
    let lookups: UnsafeBufferPointer<Int32>

    /// Number of tables.
    let count: Int

    /// With more than two tables there is one balance for the step down and one for the step up.
    var hasTwoBalances: Bool { count > 2 }

    init(codes: [[Int32]], changes: [[Int32]]) {
        count = codes.count
        var lookups = [Int32](repeating: 0, count: 256 * codes.count)
        for (number, code) in codes.enumerated() {
            for symbol in 0..<code.count / 2 {
                let down = changes.isEmpty ? 0 : changes[min(max(number - 1, 0), changes.count - 1)][symbol]
                let up = changes.isEmpty ? 0 : changes[min(number, changes.count - 1)][symbol]
                let length = Int(code[symbol * 2 + 1])
                let entry = Int32(length) | Int32(symbol) << 8 | (down & 255) << 16 | up << 24
                let first = number * 256 + Int(code[symbol * 2]) << (8 - length)
                for i in first..<first + 1 << (8 - length) { lookups[i] = entry }
            }
        }
        self.lookups = permanentTable(lookups)
    }
}

/// A code that follows the picture: the balance of the symbols decides now and then which of its tables is used.
struct JpegXrAdaptiveCode {
    private static let limit: Int32 = 8
    private static let highest: Int32 = 64

    private let codes: JpegXrCodes
    private var number = 0

    /// The current table.
    private(set) var lookup: UnsafePointer<Int32>
    var balance: Int32 = 0
    var secondBalance: Int32 = 0

    init(codes: JpegXrCodes) {
        self.codes = codes
        lookup = codes.lookups.baseAddress!
    }

    mutating func reset() { select(codes.hasTwoBalances ? 1 : 0) }

    mutating func adapt() {
        let up = codes.hasTwoBalances ? secondBalance : balance
        if number > 0 && balance < -Self.limit { select(number - 1) }
        else if number < codes.count - 1 && up > Self.limit { select(number + 1) }
        else {
            balance = min(max(balance, -Self.highest), Self.highest)
            secondBalance = min(max(secondBalance, -Self.highest), Self.highest)
        }
    }

    private mutating func select(_ next: Int) {
        number = next
        lookup = codes.lookups.baseAddress! + next * 256
        balance = 0
        secondBalance = 0
    }
}
