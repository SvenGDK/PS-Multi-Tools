import Foundation

/// Kinds of programs whose jumps were changed before packing: the place that a jump leads to was stored in place of the distance to it. That packs better.
enum BranchKind {
    case x86
    case powerPc
    case ia64
    case arm
    case armThumb
    case sparc
    case arm64
    case riscV

    /// The places of commands are multiples of this.
    var alignment: Int {
        switch self {
        case .x86: 1
        case .armThumb, .riscV: 2
        case .powerPc, .arm, .sparc, .arm64: 4
        case .ia64: 16
        }
    }
}

/// Turns the places in jumps back into distances.
final class BranchInput: ByteInput {
    private static let bufferSize = 1 << 16

    private let input: ByteInput
    private let kind: BranchKind
    private let buffer: WorkMemory
    /// Place of the first byte of the buffer in the program.
    private var place: UInt32
    private var position = 0
    /// End of the bytes that are ready.
    private var ready = 0
    private var limit = 0
    private var isAtEnd = false
    /// Which of the last bytes of an x86 program looked like a jump, one bit for each.
    private var x86Mask: UInt32 = 0

    /// - Parameter start: Place of the first byte in the program.
    init(_ input: ByteInput, _ kind: BranchKind, start: Int = 0) throws {
        if start % kind.alignment != 0 { throw DataFormatException("The filter begins at a wrong place.") }
        self.input = input
        self.kind = kind
        place = UInt32(truncatingIfNeeded: start)
        buffer = try WorkMemory(Self.bufferSize)
    }

    override func read(_ target: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        if count == 0 { return 0 }
        while position == ready {
            if isAtEnd { return -1 }
            try fill()
        }
        let part = min(count, ready - position)
        target.copyMemory(from: buffer.bytes + position, byteCount: part)
        position += part
        return part
    }

    private func fill() throws {
        // A command can lie on the border, so the last bytes wait for the ones that follow.
        limit -= position
        memmove(buffer.bytes, buffer.bytes + position, limit)
        place &+= UInt32(position)
        position = 0
        while limit < Self.bufferSize && !isAtEnd {
            let read = try input.read(buffer.bytes + limit, Self.bufferSize - limit)
            if read < 0 { isAtEnd = true } else { limit += read }
        }
        let changed = change(buffer.bytes, limit)
        ready = isAtEnd ? limit : changed
    }

    /// Changes all complete commands and returns their size.
    private func change(_ data: UnsafeMutablePointer<UInt8>, _ count: Int) -> Int {
        switch kind {
        case .x86: changeX86(data, count)
        case .powerPc: changePowerPc(data, count)
        case .ia64: changeIa64(data, count)
        case .arm: changeArm(data, count)
        case .armThumb: changeArmThumb(data, count)
        case .sparc: changeSparc(data, count)
        case .arm64: changeArm64(data, count)
        case .riscV: changeRiscV(data, count)
        }
    }

    /// Calls and jumps (E8, E9) with a distance of four bytes behind them. The highest one is 00 or FF.
    private func changeX86(_ data: UnsafeMutablePointer<UInt8>, _ count: Int) -> Int {
        var mask = x86Mask
        // Place of the last E8 or E9.
        var last = -1
        var i = 0
        while i <= count - 5 {
            if data[i] & 0xFE != 0xE8 {
                i += 1
                continue
            }
            let gap = i - last
            last = i
            mask = gap > 3 ? 0 : (mask << UInt32(gap - 1)) & 7
            // The byte that an earlier jump has in common with this one.
            let shared = mask == 0 ? 0 : mask == 1 ? 1 : mask < 4 ? 2 : 3
            if mask == 3 || mask > 4 || mask != 0 && Self.isEdge(data[i + 4 - shared]) || !Self.isEdge(data[i + 4]) {
                mask = mask << 1 | 1
                i += 1
                continue
            }
            let here = place &+ UInt32(i) &+ 5
            var distance = Self.little(data + i + 1) &- here
            if mask != 0 {
                let shift = UInt32(shared * 8)
                if Self.isEdge(UInt8(truncatingIfNeeded: distance >> (24 - shift))) {
                    let flipped: UInt32 = 1 << (32 - shift) - 1
                    distance = (distance ^ flipped) &- here
                }
            }
            Self.putLittle(data + i + 1, distance)
            data[i + 4] = (distance >> 24) & 1 == 0 ? 0 : 0xFF
            i += 5
        }
        let gap = i - last
        x86Mask = gap > 3 ? 0 : mask << UInt32(gap - 1)
        return i
    }

    @inline(__always) private static func isEdge(_ byte: UInt8) -> Bool { byte == 0 || byte == 0xFF }

    private func changePowerPc(_ data: UnsafeMutablePointer<UInt8>, _ count: Int) -> Int {
        var i = 0
        while i <= count - 4 {
            let value = Self.big(data + i)
            if value & 0xFC00_0003 == 0x4800_0001 {
                let distance = (value & 0x03FF_FFFC) &- (place &+ UInt32(i))
                Self.putBig(data + i, 0x4800_0001 | (distance & 0x03FF_FFFC))
            }
            i += 4
        }
        return i
    }

    /// Bundles of 16 bytes: five bits for their kind and three commands of 41 bits.
    private func changeIa64(_ data: UnsafeMutablePointer<UInt8>, _ count: Int) -> Int {
        var i = 0
        while i <= count - 16 {
            // The commands that can be a jump, one bit for each.
            let jumps: Int
            switch data[i] & 0x1F {
            case 0x10, 0x11, 0x18, 0x19, 0x1C, 0x1D: jumps = 4
            case 0x12, 0x13: jumps = 6
            case 0x16, 0x17: jumps = 7
            default: jumps = 0
            }
            for number in 0..<3 where (jumps >> number) & 1 == 1 {
                let bit = 5 + number * 41
                let at = data + (i + bit / 8)
                let shift = UInt64(bit % 8)
                var all: UInt64 = 0
                for k in 0..<6 { all |= UInt64(at[k]) << UInt64(8 * k) }
                var command = all >> shift
                if (command >> 37) & 0x0F != 5 || (command >> 9) & 7 != 0 { continue }
                let target = UInt32((command >> 13) & 0xF_FFFF) | UInt32((command >> 36) & 1) << 20
                let distance = UInt64((target << 4 &- (place &+ UInt32(i))) >> 4)
                command &= ~(0x8F_FFFF << 13)
                command |= (distance & 0xF_FFFF) << 13
                command |= (distance & 0x10_0000) << 16
                all = (all & (1 << shift - 1)) | (command << shift)
                for k in 0..<6 { at[k] = UInt8(truncatingIfNeeded: all >> UInt64(8 * k)) }
            }
            i += 16
        }
        return i
    }

    private func changeArm(_ data: UnsafeMutablePointer<UInt8>, _ count: Int) -> Int {
        var i = 0
        while i <= count - 4 {
            if data[i + 3] == 0xEB {
                let value = Self.little(data + i) & 0xFF_FFFF
                let distance = (value << 2 &- (place &+ UInt32(i) &+ 8)) >> 2
                Self.putLittle(data + i, 0xEB00_0000 | (distance & 0xFF_FFFF))
            }
            i += 4
        }
        return i
    }

    private func changeArmThumb(_ data: UnsafeMutablePointer<UInt8>, _ count: Int) -> Int {
        var i = 0
        while i <= count - 4 {
            if data[i + 1] & 0xF8 != 0xF0 || data[i + 3] & 0xF8 != 0xF8 {
                i += 2
                continue
            }
            let high = UInt32(data[i + 1] & 7) << 19 | UInt32(data[i]) << 11
            let low = UInt32(data[i + 3] & 7) << 8 | UInt32(data[i + 2])
            let distance = ((high | low) << 1 &- (place &+ UInt32(i) &+ 4)) >> 1
            data[i + 1] = UInt8(0xF0 | ((distance >> 19) & 7))
            data[i] = UInt8(truncatingIfNeeded: distance >> 11)
            data[i + 3] = UInt8(0xF8 | ((distance >> 8) & 7))
            data[i + 2] = UInt8(truncatingIfNeeded: distance)
            i += 4
        }
        return i
    }

    private func changeSparc(_ data: UnsafeMutablePointer<UInt8>, _ count: Int) -> Int {
        var i = 0
        while i <= count - 4 {
            let value = Self.big(data + i)
            if value >> 22 == 0x100 || value >> 22 == 0x1FF {
                let distance = (value << 2 &- (place &+ UInt32(i))) >> 2
                let sign: UInt32 = (distance >> 22) & 1 == 0 ? 0 : 0x3FC0_0000
                Self.putBig(data + i, 0x4000_0000 | sign | (distance & 0x3F_FFFF))
            }
            i += 4
        }
        return i
    }

    /// Calls (BL) and addresses of pages (ADRP).
    private func changeArm64(_ data: UnsafeMutablePointer<UInt8>, _ count: Int) -> Int {
        var i = 0
        while i <= count - 4 {
            let value = Self.little(data + i)
            let here = place &+ UInt32(i)
            if value >> 26 == 0x25 {
                Self.putLittle(data + i, 0x9400_0000 | ((value &- here >> 2) & 0x03FF_FFFF))
            } else if value & 0x9F00_0000 == 0x9000_0000 {
                let page = (value >> 29) & 3 | (value >> 3) & 0x1F_FFFC
                // Only distances up to 512 MB were changed.
                if (page &+ 0x2_0000) & 0x1C_0000 == 0 {
                    let distance = page &- here >> 12
                    let sign: UInt32 = distance & 0x2_0000 == 0 ? 0 : 0xE0_0000
                    Self.putLittle(data + i, (value & 0x9000_001F) | (distance & 3) << 29 | (distance & 0x3_FFFC) << 3 | sign)
                }
            }
            i += 4
        }
        return i
    }

    /// Calls (JAL), and pairs of AUIPC with a second command that has the lowest bits of the address.
    private func changeRiscV(_ data: UnsafeMutablePointer<UInt8>, _ count: Int) -> Int {
        var i = 0
        while i <= count - 8 {
            if data[i] == 0xEF {
                let b1 = UInt32(data[i + 1])
                if b1 & 0x0D != 0 {
                    i += 2
                    continue
                }
                let target = (b1 & 0xF0) << 13 | UInt32(data[i + 2]) << 9 | UInt32(data[i + 3]) << 1
                let distance = target &- (place &+ UInt32(i))
                data[i + 1] = UInt8((b1 & 0x0F) | ((distance >> 8) & 0xF0))
                data[i + 2] = UInt8(((distance >> 16) & 0x0F) | ((distance >> 7) & 0x10) | ((distance << 4) & 0xE0))
                data[i + 3] = UInt8(((distance >> 4) & 0x7F) | ((distance >> 13) & 0x80))
                i += 4
            } else if data[i] & 0x7F == 0x17 {
                let first = Self.little(data + i)
                let second = Self.little(data + i + 4)
                if first & 0xE80 != 0 {
                    // Both commands use the same register, and the lowest two bits of the second one are set. Then the pair looked like a changed one before packing
                    // and was marked by changing it in another way.
                    if (first << 8 ^ (second &- 3)) & 0xF_8003 != 0 {
                        i += 6
                        continue
                    }
                    Self.putLittle(data + i, 0x117 | second << 12)
                    Self.putLittle(data + i + 4, (first & 0xFFFF_F000) &+ second >> 20)
                } else {
                    let register = first >> 27
                    if (first &- 0x3117) << 18 >= register & 0x1D {
                        i += 4
                        continue
                    }
                    let distance = second.byteSwapped &- (place &+ UInt32(i))
                    // The lowest 12 bits have a sign.
                    Self.putLittle(data + i, 0x17 | register << 7 | ((distance &+ 0x800) & 0xFFFF_F000))
                    Self.putLittle(data + i + 4, first >> 12 | distance << 20)
                }
                i += 8
            } else {
                i += 2
            }
        }
        return i
    }

    @inline(__always) private static func little(_ data: UnsafeMutablePointer<UInt8>) -> UInt32 { UInt32(littleEndian: UnsafeRawPointer(data).loadUnaligned(as: UInt32.self)) }

    @inline(__always) private static func big(_ data: UnsafeMutablePointer<UInt8>) -> UInt32 { little(data).byteSwapped }

    @inline(__always) private static func putLittle(_ data: UnsafeMutablePointer<UInt8>, _ value: UInt32) {
        UnsafeMutableRawPointer(data).storeBytes(of: value.littleEndian, as: UInt32.self)
    }

    @inline(__always) private static func putBig(_ data: UnsafeMutablePointer<UInt8>, _ value: UInt32) { putLittle(data, value.byteSwapped) }

    override func close() { input.close() }
}

/// Adds the byte that stands some places before to each byte. Samples and pictures pack better without it.
final class DeltaInput: ByteInput {
    private let input: ByteInput
    private let distance: Int
    private var last = bytes(256)
    private var place = 0

    /// - Parameter distance: From 1 to 256.
    init(_ input: ByteInput, _ distance: Int) {
        self.input = input
        self.distance = distance
    }

    override func read(_ target: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        let read = try input.read(target, count)
        if read <= 0 { return read }
        let data = target.assumingMemoryBound(to: UInt8.self)
        let distance = distance
        var place = place
        last.withUnsafeMutableBufferPointer { last in
            for i in 0..<read {
                let value = data[i] &+ last[place]
                data[i] = value
                last[place] = value
                place = place + 1 == distance ? 0 : place + 1
            }
        }
        self.place = place
        return read
    }

    override func close() { input.close() }
}

/// Puts an x86 program together again: one stream has the commands, two have the places that calls and jumps lead to, and one tells which jumps were changed.
final class Bcj2Input: ByteInput {
    private static let bufferSize = 1 << 16

    private let main: ByteInput
    private let calls: BufferedInput
    private let jumps: BufferedInput
    private let changes: PackedBuffer
    private var coder: RangeDecoder
    private let probabilities: UnsafeMutablePointer<UInt16>
    private let buffer: WorkMemory
    private var position = 0
    private var limit = 0
    private var before: UInt8 = 0
    /// Number of bytes so far.
    private var place = 0
    private let total: Int
    /// The rest of a distance that did not fit into the last call.
    private var pending: UInt32 = 0
    private var pendingCount = 0

    /// - Parameter total: Size of the program.
    init(_ main: ByteInput, _ calls: ByteInput, _ jumps: ByteInput, _ changes: ByteInput, _ total: Int) throws {
        self.main = main
        self.total = total
        self.calls = BufferedInput(calls)
        self.jumps = BufferedInput(jumps)
        self.changes = try PackedBuffer(changes, slack: RangeDecoder.headSize)
        coder = try RangeDecoder(self.changes.start)
        buffer = try WorkMemory(Self.bufferSize)
        probabilities = .allocate(capacity: 258)
        probabilities.initialize(repeating: 1024, count: 258)
    }

    deinit { probabilities.deallocate() }

    override func read(_ target: UnsafeMutableRawPointer, _ count: Int) throws -> Int {
        let target = target.assumingMemoryBound(to: UInt8.self)
        var done = 0
        while done < count {
            if pendingCount > 0 {
                target[done] = UInt8(truncatingIfNeeded: pending)
                pending >>= 8
                pendingCount -= 1
                done += 1
                continue
            }
            if position == limit {
                // The bytes that are ready go out first.
                if done > 0 { break }
                let read = try main.read(buffer.bytes, Self.bufferSize)
                if read < 0 { return -1 }
                position = 0
                limit = read
            }
            let source = buffer.bytes + position
            let most = min(count - done, limit - position)
            var before = before
            var i = 0
            var isJump = false
            while i < most && !isJump {
                let byte = source[i]
                target[done + i] = byte
                isJump = byte & 0xFE == 0xE8 || before == 0x0F && byte & 0xF0 == 0x80
                if !isJump { before = byte }
                i += 1
            }
            position += i
            done += i
            place += i
            // Nothing is stored for a command in the last byte.
            if isJump && place < total {
                let command = target[done - 1]
                if coder.next > changes.last {
                    if changes.isAtEnd { throw EOFException() }
                    coder.next = try changes.refill(coder.next)
                }
                if coder.decide(probabilities + (command == 0xE8 ? Int(before) : command == 0xE9 ? 256 : 257)) {
                    let data = try (command == 0xE8 ? calls : jumps).readExactly(4)
                    place += 4
                    pending = UInt32(data.u32be(0)) &- UInt32(truncatingIfNeeded: place)
                    pendingCount = 4
                    before = UInt8(pending >> 24)
                } else {
                    before = command
                }
            }
            self.before = before
        }
        return done
    }

    override func close() {
        main.close()
        calls.close()
        jumps.close()
        changes.close()
    }
}
