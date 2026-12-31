import Foundation

/// DDS textures: BC1 to BC7 and the common formats without compression. Only the first and largest picture of a file is read.
enum DdsImage {
    private static let headerSize = 128
    private static let extendedHeaderSize = 148

    /// A phone has not enough memory for more. The largest pictures of the consoles have 3840 x 2160 pixels.
    private static let maxPixels = 1 << 25

    /// Pixel layout: bits per pixel and the masks of red, green, blue and alpha. Grey formats use one mask for all colors.
    private struct Masks {
        let bits: Int
        let red: UInt32
        let green: UInt32
        let blue: UInt32
        let alpha: UInt32
    }

    /// The formats that store blocks of 4 x 4 pixels. The value is the number of the format BC1 to BC7.
    private enum BlockFormat {
        case bc1, bc2, bc3, bc4, bc5, bc6Unsigned, bc6Signed, bc7

        /// Number of bytes for one block.
        var blockSize: Int { self == .bc1 || self == .bc4 ? 8 : 16 }
    }

    private enum Content {
        case blocks(BlockFormat)
        case plain(Masks)
    }

    private struct Header {
        let width: Int
        let height: Int
        let dataOffset: Int
        let pitch: Int
        let content: Content
    }

    static func isDds(_ data: [UInt8]) -> Bool { data.count >= headerSize && data.hasAt(0, "DDS ") }

    static func sizeOf(_ dds: [UInt8]) throws -> PictureSize {
        let header = try readHeader(dds)
        return PictureSize(width: header.width, height: header.height)
    }

    static func decode(_ dds: [UInt8]) throws -> Picture {
        let header = try readHeader(dds)
        try Pictures.checkSize(header.width, header.height, maxPixels: maxPixels)
        try Pictures.checkMemory(header.width * header.height * 4)
        let pixels = switch header.content {
        case .plain(let masks): try readPlain(dds, header, masks)
        case .blocks(let format): try readBlocks(dds, header, format)
        }
        return Picture(width: header.width, height: header.height, argb: pixels)
    }

    private static func readBlocks(_ dds: [UInt8], _ header: Header, _ format: BlockFormat) throws -> [UInt32] {
        let size = format.blockSize
        if dds.count - header.dataOffset < (header.width + 3) / 4 * size * ((header.height + 3) / 4) { throw FormatException(t("The DDS picture is incomplete.")) }
        return dds.withUnsafeBufferPointer { file in
            let blocks = file.baseAddress! + header.dataOffset
            return switch format {
            case .bc1: readBlocks(blocks, size, header, Bc1Decoder())
            case .bc2: readBlocks(blocks, size, header, Bc2Decoder())
            case .bc3: readBlocks(blocks, size, header, Bc3Decoder())
            case .bc4: readBlocks(blocks, size, header, Bc4Decoder())
            case .bc5: readBlocks(blocks, size, header, Bc5Decoder())
            case .bc6Unsigned: readBlocks(blocks, size, header, Bc6Decoder(isSigned: false))
            case .bc6Signed: readBlocks(blocks, size, header, Bc6Decoder(isSigned: true))
            case .bc7: readBlocks(blocks, size, header, Bc7Decoder())
            }
        }
    }

    /// The type of the decoder is known here, so its code gets a loop of its own.
    private static func readBlocks<D: BlockDecoder>(_ blocks: UnsafePointer<UInt8>, _ blockSize: Int, _ header: Header, _ decoder: D) -> [UInt32] {
        let width = header.width
        let height = header.height
        let columns = (width + 3) / 4
        return pixels(width * height) { pixels in
            inParallel((height + 3) / 4, pixels: width * height) { row in
                withUnsafeTemporaryAllocation(of: UInt32.self, capacity: 16) { memory in
                    let block = memory.baseAddress!
                    let target = pixels + row * 4 * width
                    let lines = min(4, height - row * 4)
                    var source = blocks + row * columns * blockSize
                    for column in 0..<columns {
                        decoder.decode(source, block)
                        source += blockSize
                        // The last blocks can be larger than the picture.
                        let count = min(4, width - column * 4)
                        for y in 0..<lines { (target + y * width + column * 4).update(from: block + y * 4, count: count) }
                    }
                }
            }
        }
    }

    /// A list of pixels that the block has to fill completely.
    private static func pixels(_ count: Int, _ fill: (UnsafeMutablePointer<UInt32>) -> Void) -> [UInt32] {
        [UInt32](unsafeUninitializedCapacity: count) { memory, filled in
            fill(memory.baseAddress!)
            filled = count
        }
    }

    private static func readPlain(_ dds: [UInt8], _ header: Header, _ masks: Masks) throws -> [UInt32] {
        let size = masks.bits / 8
        let line = header.width * size
        let available = dds.count - header.dataOffset
        let pitch = header.pitch >= line && header.pitch * header.height <= available ? header.pitch : line
        if pitch * (header.height - 1) + line > available { throw FormatException(t("The DDS picture is incomplete.")) }
        let channels = Channels(masks)
        return dds.withUnsafeBytes { file in
            pixels(header.width * header.height) { pixels in
                inParallel(header.height, pixels: header.width * header.height) { y in
                    let source = file.baseAddress! + header.dataOffset + y * pitch
                    let target = pixels + y * header.width
                    @inline(__always)
                    func number<T: FixedWidthInteger>(_ offset: Int, _ type: T.Type) -> UInt32 {
                        UInt32(T(littleEndian: source.loadUnaligned(fromByteOffset: offset, as: type)))
                    }
                    switch size {
                    case 1: for x in 0..<header.width { target[x] = channels.colorOf(number(x, UInt8.self)) }
                    case 2: for x in 0..<header.width { target[x] = channels.colorOf(number(x * 2, UInt16.self)) }
                    case 3: for x in 0..<header.width { target[x] = channels.colorOf(number(x * 3, UInt16.self) | number(x * 3 + 2, UInt8.self) << 16) }
                    default: for x in 0..<header.width { target[x] = channels.colorOf(number(x * 4, UInt32.self)) }
                    }
                }
            }
        }
    }

    private struct Channels {
        let red: Channel
        let green: Channel
        let blue: Channel
        let alpha: Channel

        init(_ masks: Masks) {
            red = Channel(masks.red, missing: 0)
            green = Channel(masks.green, missing: 0)
            blue = Channel(masks.blue, missing: 0)
            alpha = Channel(masks.alpha, missing: 255)
        }

        @inline(__always)
        func colorOf(_ value: UInt32) -> UInt32 { alpha.of(value) << 24 | red.of(value) << 16 | green.of(value) << 8 | blue.of(value) }
    }

    /// Cuts out one color and scales it to 0 to 255.
    private struct Channel {
        private let mask: UInt32
        private let missing: UInt32
        private let shift: UInt32
        private let highest: UInt64

        init(_ mask: UInt32, missing: UInt32) {
            self.mask = mask
            self.missing = missing
            shift = mask == 0 ? 0 : UInt32(mask.trailingZeroBitCount)
            highest = UInt64(mask >> shift)
        }

        @inline(__always)
        func of(_ value: UInt32) -> UInt32 {
            if highest == 255 { return value &>> shift & 0xFF }
            if highest == 0 { return missing }
            return UInt32(truncatingIfNeeded: (UInt64((value & mask) &>> shift) &* 255 &+ highest / 2) / highest)
        }
    }

    private static func readHeader(_ dds: [UInt8]) throws -> Header {
        if !isDds(dds) { throw FormatException(t("This is not a DDS picture.")) }
        let height = dds.u32le(0x0C)
        let width = dds.u32le(0x10)
        try Pictures.checkSize(width, height)
        let pixelFlags = dds.u32le(0x50)
        let pitch = dds.u32le(8) & 0x8 != 0 ? max(0, dds.i32le(0x14)) : 0
        func header(_ content: Content, _ offset: Int) -> Header { Header(width: width, height: height, dataOffset: offset, pitch: pitch, content: content) }

        if pixelFlags & 0x4 == 0 {
            let bits = dds.i32le(0x58)
            if bits != 8 && bits != 16 && bits != 24 && bits != 32 { throw FormatException(t("DDS pictures with {0} bits per pixel cannot be read.", bits)) }
            func mask(_ offset: Int) -> UInt32 { UInt32(dds.u32le(offset)) }
            let red = mask(0x5C)
            // Grey pictures use only the red mask.
            let isGrey = pixelFlags & 0x20000 != 0
            let alpha = pixelFlags & 0x3 != 0 ? mask(0x68) : 0
            return header(.plain(Masks(bits: bits, red: red, green: isGrey ? red : mask(0x60), blue: isGrey ? red : mask(0x64), alpha: alpha)), headerSize)
        }

        let name = dds.text(0x54, 4, encoding: .isoLatin1)
        switch name {
        case "DXT1": return header(.blocks(.bc1), headerSize)
        case "DXT2", "DXT3": return header(.blocks(.bc2), headerSize)
        case "DXT4", "DXT5": return header(.blocks(.bc3), headerSize)
        case "ATI1", "BC4U": return header(.blocks(.bc4), headerSize)
        case "ATI2", "BC5U": return header(.blocks(.bc5), headerSize)
        default: break
        }
        if name != "DX10" || dds.count < extendedHeaderSize {
            let isReadable = dds.part(0x54, 4).allSatisfy { (0x21...0x7E).contains($0) }
            throw FormatException(t("The DDS format {0} cannot be read.", isReadable ? name : String(dds.u32le(0x54))))
        }
        return header(try contentOf(dds.u32le(0x80)), extendedHeaderSize)
    }

    /// The formats with a number of DirectX.
    private static func contentOf(_ format: Int) throws -> Content {
        func masks(_ bits: Int, _ red: UInt32, _ green: UInt32, _ blue: UInt32, _ alpha: UInt32) -> Content {
            .plain(Masks(bits: bits, red: red, green: green, blue: blue, alpha: alpha))
        }
        return switch format {
        case 70...72: .blocks(.bc1)
        case 73...75: .blocks(.bc2)
        case 76...78: .blocks(.bc3)
        case 79, 80: .blocks(.bc4)
        case 82, 83: .blocks(.bc5)
        case 94, 95: .blocks(.bc6Unsigned)
        case 96: .blocks(.bc6Signed)
        case 97...99: .blocks(.bc7)
        case 27...30: masks(32, 0xFF, 0xFF00, 0xFF0000, 0xFF00_0000)
        case 87, 90, 91: masks(32, 0xFF0000, 0xFF00, 0xFF, 0xFF00_0000)
        case 88, 92, 93: masks(32, 0xFF0000, 0xFF00, 0xFF, 0)
        case 24: masks(32, 0x3FF, 0xFFC00, 0x3FF0_0000, 0xC000_0000)
        case 61: masks(8, 0xFF, 0xFF, 0xFF, 0)
        case 65: masks(8, 0, 0, 0, 0xFF)
        case 49: masks(16, 0xFF, 0xFF00, 0, 0)
        case 85: masks(16, 0xF800, 0x7E0, 0x1F, 0)
        case 86: masks(16, 0x7C00, 0x3E0, 0x1F, 0x8000)
        case 115: masks(16, 0xF00, 0xF0, 0xF, 0xF000)
        default: throw FormatException(t("The DDS format {0} cannot be read.", format))
        }
    }
}
