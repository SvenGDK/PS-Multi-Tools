import Foundation

/// The outer part of a JPEG XR file: a list of tags as in TIFF files, it tells where the picture, its transparency and its color profile are.
struct JpegXrContainer {
    /// Size that the tags tell, 0 when there is none. The one of the picture itself counts.
    private(set) var width = 0
    private(set) var height = 0

    /// How the picture has to be turned: 0 not at all, 1 to 3 mirrored (1: upside down, 2: left and right), 4 a quarter to the right, 5 to 7 the same and mirrored
    /// after it.
    private(set) var orientation = 0

    /// Place of the picture in the file.
    private(set) var imageOffset = 0

    /// Place of the transparency when it is stored as a picture of its own, otherwise 0.
    private(set) var alphaOffset = 0
    private(set) var profileOffset = 0
    private(set) var profileLength = 0

    /// The colors were multiplied with the transparency.
    private(set) var isPremultiplied = false

    private static let headerSize = 8
    private static let entrySize = 12
    private static let formatSize = 16

    private enum Tag {
        static let format = 0xBC01
        static let orientation = 0xBC02
        static let width = 0xBC80
        static let height = 0xBC81
        static let image = 0xBCC0
        static let alpha = 0xBCC2
        static let alphaSize = 0xBCC3
        static let profile = 0x8773
    }

    /// Most pixel formats only differ in the last byte of their number.
    private static let commonFormat: [UInt8] = [0x24, 0xC3, 0xDD, 0x6F, 0x03, 0x4E, 0xFE, 0x4B, 0xB1, 0x85, 0x3D, 0x77, 0x76, 0x8D, 0xC9]

    /// PRGBA with 32 bits: 3CC4A650-A527-4D37-A916-3142C7EBEDBA.
    private static let premultipliedRgba: [UInt8] = [0x50, 0xA6, 0xC4, 0x3C, 0x27, 0xA5, 0x37, 0x4D, 0xA9, 0x16, 0x31, 0x42, 0xC7, 0xEB, 0xED, 0xBA]

    /// PRGBA with half floating point numbers: 58AD26C2-C623-4D9D-B320-387E49F8C442.
    private static let premultipliedHalf: [UInt8] = [0xC2, 0x26, 0xAD, 0x58, 0x23, 0xC6, 0x9D, 0x4D, 0xB3, 0x20, 0x38, 0x7E, 0x49, 0xF8, 0xC4, 0x42]

    static func isJpegXr(_ file: [UInt8]) -> Bool { (file.count >= 4 && file.hasAt(0, [0x49, 0x49, 0xBC]) && file[3] <= 1) || file.hasAt(0, JpegXrHeader.signature) }

    /// Reads the tags of a file, or gives nil when it is something else.
    static func read(_ file: [UInt8]) throws -> JpegXrContainer? {
        // Some programs only write the picture without the tags.
        if file.hasAt(0, JpegXrHeader.signature) { return JpegXrContainer() }
        if !isJpegXr(file) || file.count < headerSize { return nil }

        let list = file.u32le(4)
        if list + 2 > file.count { throw incompletePicture() }
        let count = file.u16le(list)
        if list + 2 + count * entrySize > file.count { throw incompletePicture() }

        var result = JpegXrContainer()
        var alphaSize = 0
        var format = 0
        for i in 0..<count {
            let entry = list + 2 + i * entrySize
            let value = switch file.u16le(entry + 2) {
            case 1: file.u8(entry + 8)
            case 3: file.u16le(entry + 8)
            default: file.u32le(entry + 8)
            }
            switch file.u16le(entry) {
            // This value is the place of 16 bytes, the kind of the tag does not matter.
            case Tag.format: format = file.u32le(entry + 8)
            case Tag.orientation: result.orientation = (1...7).contains(value) ? value : 0
            // Numbers without sense come from damaged files. The error message shows the largest number that the format of the picture itself can have.
            case Tag.width: result.width = min(value, Int(Int32.max))
            case Tag.height: result.height = min(value, Int(Int32.max))
            case Tag.image: result.imageOffset = value
            case Tag.alpha: result.alphaOffset = value
            case Tag.alphaSize: alphaSize = value
            case Tag.profile:
                result.profileOffset = file.u32le(entry + 8)
                result.profileLength = file.u32le(entry + 4)
            default: break
            }
        }
        if result.imageOffset == 0 { throw damagedPicture() }
        if alphaSize == 0 { result.alphaOffset = 0 }
        if result.profileOffset + result.profileLength > file.count {
            result.profileOffset = 0
            result.profileLength = 0
        }

        let number = format + formatSize <= file.count ? format : 0
        let kind = file.hasAt(number, commonFormat) ? file.u8(number + formatSize - 1) : 0
        if (0x43...0x56).contains(kind) { throw FormatException(t("PS Multi Tools cannot read the JPEG XR format {0}.", hex(kind, digits: 2))) }
        // The common formats are PBGRA with 32 bits, PRGBA with 64 bits and PRGBA with 128 bits.
        result.isPremultiplied = kind == 0x10 || kind == 0x17 || kind == 0x1A || file.hasAt(number, premultipliedRgba) || file.hasAt(number, premultipliedHalf)
        return result
    }
}
