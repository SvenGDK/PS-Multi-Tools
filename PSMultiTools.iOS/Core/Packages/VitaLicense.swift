// The form of a zRIF and its dictionary come from pkg2zip (pkg2zip_zrif.c), https://github.com/lusid1/pkg2zip.
// It is in the public domain. The code in this file is new.
import Foundation

/// License of a PS Vita game. A zRIF is its text form: the file work.bin, packed with zlib and written as Base64.
struct VitaLicense {
    static let size = 512
    /// Licenses of PlayStation Mobile games are larger.
    static let mobileSize = 1024

    /// The frequent parts of a license. zlib can leave out what is in here. The checksum in the header of a zRIF belongs to this text, and zlib compares it.
    static let dictionary: [UInt8] = {
        let ids = "00009" + String(repeating: "\0", count: 11) + "000060000700008\0"
            + "0000300004000050_00-ADDCONT00002-PCSG00000000001-PCSE000-PCSF000-PCSC000-PCSD000-PCSA000-PCSB000\0"
        return bytes(880) + ids.utf8Bytes + parseHex("010001000100" + "02EFCDAB8967452301")!
    }()

    /// Content of the license file.
    let data: [UInt8]

    /// The content ID of the game that the license belongs to.
    var contentId: String { data.zeroTerminated(data.count == Self.mobileSize ? 0x50 : 0x10, 0x30, encoding: .ascii) }

    /// Reads a zRIF. Spaces and line breaks come from copying and do not matter.
    static func parse(_ text: String) throws -> VitaLicense {
        let signs = text.filter { !$0.isWhitespace }.trimEnd("=")
        // The decoder needs the signs at the end that many copies do not have.
        guard let packed = Data(base64Encoded: signs.padEnd((signs.count + 3) / 4 * 4, "=")) else { throw wrongText() }
        let inflater = Inflater()
        defer { inflater.close() }
        inflater.setInput([UInt8](packed))
        var data = bytes(mobileSize + 1)
        var size = 0
        do {
            while size < data.count {
                let count = try inflater.inflate(&data, offset: size)
                size += count
                if count > 0 { continue }
                if !inflater.needsDictionary { break }
                // The license can need another dictionary.
                if !inflater.setDictionary(dictionary) { throw wrongText() }
            }
        } catch let error as DataFormatException {
            throw wrongText(error)
        }
        if !inflater.isFinished || (size != Self.size && size != mobileSize) { throw wrongText() }
        return VitaLicense(data: data.part(0, size))
    }

    private static func wrongText(_ cause: Error? = nil) -> UserException {
        UserException(t("This is not a complete zRIF key. Copy the whole text and paste it again."), cause: cause)
    }
}
