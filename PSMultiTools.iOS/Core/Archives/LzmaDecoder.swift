import Foundation

/// The arithmetic decoder of LZMA and BCJ2. It takes its bytes from memory without looking at their end, see ``PackedBuffer``.
struct RangeDecoder {
    /// Every packed stream starts with that many bytes for the decoder.
    static let headSize = 5

    var next: UnsafePointer<UInt8>
    private(set) var code: UInt32
    private var range: UInt32 = 0xFFFF_FFFF

    /// Reads the first five bytes. The first one is always zero.
    init(_ data: UnsafePointer<UInt8>) throws {
        code = UInt32(data[1]) << 24 | UInt32(data[2]) << 16 | UInt32(data[3]) << 8 | UInt32(data[4])
        next = data + Self.headSize
        if data[0] != 0 || code == 0xFFFF_FFFF { throw DataFormatException("The range coder is damaged.") }
    }

    @inline(__always) mutating func normalize() {
        if range < 1 << 24 {
            range = range &<< 8
            code = code &<< 8 | UInt32(next.pointee)
            next += 1
        }
    }

    /// Decodes a bit that decides how the decoder goes on, and adapts its probability.
    @inline(__always) mutating func decide(_ probability: UnsafeMutablePointer<UInt16>) -> Bool {
        normalize()
        let value = UInt32(probability.pointee)
        let bound = (range >> 11) &* value
        if code < bound {
            range = bound
            probability.pointee = UInt16(truncatingIfNeeded: value &+ (2048 &- value) >> 5)
            return false
        }
        range = range &- bound
        code = code &- bound
        probability.pointee = UInt16(truncatingIfNeeded: value &- value >> 5)
        return true
    }

    /// The same for a bit of a number. Nobody can foresee it, so there is no jump that depends on it.
    @inline(__always) mutating func bit(_ probability: UnsafeMutablePointer<UInt16>) -> Int {
        normalize()
        let value = UInt32(probability.pointee)
        let bound = (range >> 11) &* value
        let isOne = code >= bound
        let rest = range &- bound
        let less = value &- value >> 5
        let more = value &+ (2048 &- value) >> 5
        range = isOne ? rest : bound
        code = code &- (isOne ? bound : 0)
        probability.pointee = UInt16(truncatingIfNeeded: isOne ? less : more)
        return isOne ? 1 : 0
    }

    /// Decodes a number with a probability for each start of it, highest bit first. The result still has a 1 in front.
    @inline(__always) mutating func number(_ tree: UnsafeMutablePointer<UInt16>, _ bits: Int) -> Int {
        var symbol = 1
        for _ in 0..<bits { symbol = symbol &<< 1 | bit(tree + symbol) }
        return symbol
    }

    /// The same with the lowest bit first, and without the 1.
    @inline(__always) mutating func reversedNumber(_ tree: UnsafeMutablePointer<UInt16>, _ bits: Int) -> Int {
        var symbol = 1
        var number = 0
        for i in 0..<bits {
            let bit = bit(tree + symbol)
            symbol = symbol &<< 1 | bit
            number |= bit &<< i
        }
        return number
    }

    /// Bits without probability.
    @inline(__always) mutating func plainBits(_ bits: Int) -> Int {
        var number: UInt32 = 0
        for _ in 0..<bits {
            normalize()
            range = range >> 1
            let isOne = code >= range
            code = code &- (isOne ? range : 0)
            number = number &<< 1 | (isOne ? 1 : 0)
        }
        return Int(number)
    }
}

/// Unpacks the symbols of LZMA. ``LzmaInput`` and ``Lzma2Input`` give it the packed data.
final class LzmaDecoder {
    /// A symbol never takes more bytes than this.
    static let mostPerSymbol = 20

    private static let endOfData = 0xFFFF_FFFF

    // Places of the probabilities. Three groups have one for each state and position, and there are 12 states and up to 16 positions.
    private static let isMatch = 0
    private static let isLongRepeat = 192
    private static let isRepeat = 384
    private static let isOlder = 396
    private static let isOlder2 = 408
    private static let isOlder3 = 420
    /// Four trees with 64 places.
    private static let slots = 432
    private static let distances = 688
    private static let align = 803
    /// Two decisions, 16 trees for lengths up to 9, 16 trees for lengths up to 17 and one tree for longer matches.
    private static let matchLength = 819
    private static let repeatLength = 1333
    private static let literals = 1847

    let window: UnpackWindow
    private var probabilities = UnsafeMutablePointer<UInt16>.allocate(capacity: 1)
    private var probabilityCount = 0
    private var literalBits = 0
    private var literalMask = 0
    private var positionMask = 0

    private var state = 0
    private var distance = (0, 0, 0, 0)
    /// The rest of a match that did not fit into the last call.
    private(set) var pending = 0
    /// True behind the mark for the end of the data. Not all streams have one.
    private(set) var hasEnded = false

    init(_ window: UnpackWindow) { self.window = window }

    deinit { probabilities.deallocate() }

    /// Settings of the literals and positions in one byte.
    /// - Parameter isLimited: True for LZMA2, which does not allow all values.
    func setProperties(_ value: Int, isLimited: Bool = false) throws {
        let lc = value % 9
        let lp = value / 9 % 5
        let pb = value / 45
        if pb > 4 || isLimited && lc + lp > 4 { throw DataFormatException("The settings of LZMA are damaged.") }
        literalBits = lc
        literalMask = 1 << lp - 1
        positionMask = 1 << pb - 1
        let count = Self.literals + 0x300 << (lc + lp)
        if count != probabilityCount {
            probabilities.deallocate()
            probabilities = .allocate(capacity: count)
            probabilityCount = count
        }
        reset()
    }

    /// Forgets everything except the settings and the unpacked data.
    func reset() {
        probabilities.initialize(repeating: 1024, count: probabilityCount)
        state = 0
        distance = (0, 0, 0, 0)
        pending = 0
        hasEnded = false
    }

    /// Unpacks up to `count` bytes into the window and returns how many there were. It ends earlier when the packed data gets behind `last`.
    /// - Parameter last: From here on, ``mostPerSymbol`` bytes can be read.
    func decode(_ count: Int, _ decoder: inout RangeDecoder, _ last: UnsafePointer<UInt8>) throws -> Int {
        // Everything that the loop needs is in local variables, because the compiler can only keep those in registers.
        let ring = window.bytes
        let size = window.size
        let start = window.place
        let end = start + min(count, window.room)
        let older = window.isFull ? size : 0
        let positionMask = positionMask
        let literalMask = literalMask
        let literalBits = literalBits
        let all = probabilities
        let literals = all + Self.literals
        var coder = decoder
        var place = start
        var state = state
        var (distance0, distance1, distance2, distance3) = distance
        var rest = pending
        var isDamaged = false

        if rest > 0 {
            let part = min(rest, end - place)
            UnpackWindow.copy(ring, size, place, distance0, part)
            place += part
            rest -= part
        }
        while place < end && coder.next <= last {
            let position = place & positionMask
            if !coder.decide(all + (Self.isMatch | state &<< 4 | position)) {
                let before = Int(ring[place == 0 ? size &- 1 : place &- 1])
                let tree = literals + 0x300 &* ((place & literalMask) &<< literalBits | before &>> (8 &- literalBits))
                var symbol = 1
                if state < 7 {
                    repeat { symbol = symbol &<< 1 | coder.bit(tree + symbol) } while symbol < 0x100
                } else {
                    // After a match the byte that would have followed it helps to foresee this one.
                    let from = place &- distance0 &- 1
                    var expected = Int(ring[from < 0 ? from &+ size : from])
                    var offset = 0x100
                    repeat {
                        expected = expected &<< 1
                        let side = expected & offset
                        let bit = coder.bit(tree + (offset &+ side &+ symbol))
                        symbol = symbol &<< 1 | bit
                        offset &= (0 &- bit) ^ ~side
                    } while symbol < 0x100
                }
                ring[place] = UInt8(truncatingIfNeeded: symbol)
                place &+= 1
                state = state < 4 ? 0 : state < 10 ? state &- 3 : state &- 6
                continue
            }

            let length: Int
            if !coder.decide(all + (Self.isRepeat &+ state)) {
                distance3 = distance2
                distance2 = distance1
                distance1 = distance0
                length = Self.length(&coder, all + Self.matchLength, position)
                state = state < 7 ? 7 : 10
                let slot = coder.number(all + (Self.slots &+ min(length &- 2, 3) &<< 6), 6) & 63
                if slot < 4 {
                    distance0 = slot
                } else {
                    let bits = slot &>> 1 &- 1
                    let base = (2 | slot & 1) &<< bits
                    if slot < 14 {
                        distance0 = base | coder.reversedNumber(all + (Self.distances &+ base &- slot), bits)
                    } else {
                        let middle = coder.plainBits(bits &- 4) &<< 4
                        distance0 = base | middle | coder.reversedNumber(all + Self.align, 4)
                        if distance0 == Self.endOfData {
                            hasEnded = true
                            break
                        }
                    }
                }
            } else {
                if !coder.decide(all + (Self.isOlder &+ state)) {
                    if !coder.decide(all + (Self.isLongRepeat &+ (state &<< 4 | position))) {
                        // One byte from the last distance.
                        if distance0 >= max(place, older) {
                            isDamaged = true
                            break
                        }
                        let from = place &- distance0 &- 1
                        ring[place] = ring[from < 0 ? from &+ size : from]
                        place &+= 1
                        state = state < 7 ? 9 : 11
                        continue
                    }
                } else {
                    let wanted: Int
                    if !coder.decide(all + (Self.isOlder2 &+ state)) {
                        wanted = distance1
                    } else {
                        if !coder.decide(all + (Self.isOlder3 &+ state)) {
                            wanted = distance2
                        } else {
                            wanted = distance3
                            distance3 = distance2
                        }
                        distance2 = distance1
                    }
                    distance1 = distance0
                    distance0 = wanted
                }
                length = Self.length(&coder, all + Self.repeatLength, position)
                state = state < 7 ? 8 : 11
            }

            if distance0 >= max(place, older) {
                isDamaged = true
                break
            }
            let part = min(length, end &- place)
            UnpackWindow.copy(ring, size, place, distance0, part)
            place &+= part
            rest = length &- part
        }

        decoder = coder
        window.place = place
        self.state = state
        distance = (distance0, distance1, distance2, distance3)
        pending = rest
        if isDamaged { throw DataFormatException("LZMA refers to data that does not exist.") }
        return place - start
    }

    /// Length of a match, from 2 on.
    @inline(__always) private static func length(_ coder: inout RangeDecoder, _ group: UnsafeMutablePointer<UInt16>, _ position: Int) -> Int {
        if !coder.decide(group) { return coder.number(group + (2 &+ position &<< 3), 3) & 7 &+ 2 }
        if !coder.decide(group + 1) { return coder.number(group + (130 &+ position &<< 3), 3) & 7 &+ 10 }
        return coder.number(group + 258, 8) & 255 &+ 18
    }
}

/// The last unpacked bytes in a ring, because packed data refers to them.
final class UnpackWindow {
    /// Copying is quicker when it may write some bytes too many.
    static let slack = 16

    private let memory: WorkMemory
    let bytes: UnsafeMutablePointer<UInt8>

    /// Size of the ring, a multiple of 16.
    let size: Int

    /// Where the next byte goes.
    var place = 0
    private var passed = 0

    /// True when the ring was filled completely.
    private(set) var isFull = false

    /// - Parameters:
    ///   - history: How far back the data can refer.
    ///   - total: Size of all unpacked data when it is known. Then a large history does not need more memory than this.
    init(_ history: Int, total: Int? = nil) throws {
        size = (max(min(history, total ?? history), 4096) + 2 * Self.slack - 1) & ~(Self.slack - 1)
        memory = try WorkMemory(size + Self.slack)
        bytes = memory.bytes
        reset()
    }

    /// Forgets everything. All unpacked bytes have to be taken before.
    func reset() {
        place = 0
        passed = 0
        isFull = false
        bytes[size - 1] = 0
    }

    /// Unpacked bytes that nobody has taken yet.
    var available: Int { place - passed }

    /// Bytes that fit in before ``take(_:_:)`` has to be called.
    var room: Int { size - place }

    /// How far back a distance can go.
    var known: Int { isFull ? size : place }

    /// Hands out unpacked bytes and returns how many there were.
    func take(_ target: UnsafeMutableRawPointer, _ count: Int) -> Int {
        let part = min(count, place - passed)
        target.copyMemory(from: bytes + passed, byteCount: part)
        passed += part
        if passed == size {
            place = 0
            passed = 0
            isFull = true
        }
        return part
    }

    /// Takes up to `count` bytes that are not packed.
    func put(_ input: ByteInput, _ count: Int) throws -> Int {
        let read = try input.read(bytes + place, min(count, room))
        if read <= 0 { throw EOFException() }
        place += read
        return read
    }

    /// Copies bytes inside of a ring. Source and target can overlap.
    /// - Parameter distance: From the target back to the source, minus one.
    @inline(__always) static func copy(_ ring: UnsafeMutablePointer<UInt8>, _ size: Int, _ place: Int, _ distance: Int, _ count: Int) {
        var from = place &- distance &- 1
        if from < 0 { from = from &+ size }
        var target = ring + place
        let end = target + count
        if from &+ count <= size {
            var source = ring + from
            if distance >= 7 {
                // The ring is larger than the history, so the bytes that are too many do not hit anything that is still needed.
                repeat {
                    UnsafeMutableRawPointer(target).storeBytes(of: UnsafeRawPointer(source).loadUnaligned(as: UInt64.self), as: UInt64.self)
                    target += 8
                    source += 8
                } while target < end
            } else {
                while target < end {
                    target.pointee = source.pointee
                    target += 1
                    source += 1
                }
            }
        } else {
            while target < end {
                target.pointee = ring[from]
                target += 1
                from += 1
                if from == size { from = 0 }
            }
        }
    }
}
