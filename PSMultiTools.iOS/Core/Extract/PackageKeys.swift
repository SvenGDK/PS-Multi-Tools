// The keys of PS4 and PS5 packages.
//
// Based on LibOrbisPkg, Copyright (c) 2018-2020 Maxton. License: LGPL-3.0
// Based on LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GPL-3.0
import Foundation
import Security

/// SHA-256 for PS4 packages, SHA3-256 for most keys of PS5 packages.
typealias Hash = ([UInt8]) -> [UInt8]

private func hashWithSha256(_ data: [UInt8]) -> [UInt8] { sha256(data) }

/// Makes the keys of a package. All of them come from its content ID and its passcode.
enum PackageKeys {
    static let passcodeLength = 32
    static let contentIdLength = 36

    /// The number of the key for the image.
    static let image = 1

    /// The number of the key for encrypted metadata.
    static let metadata = 3

    static let sha256: Hash = { hashWithSha256($0) }
    static let sha3: Hash = { Sha3.hash($0) }

    /// One of the keys of a package.
    static func fromPasscode(_ contentId: String, _ passcode: String, _ index: Int, _ hash: Hash) -> [UInt8] {
        var number = bytes(4)
        number.putI32be(0, index)
        let id = ascii(contentId).prefix(48)
        return hash(hash(number) + hash(id + bytes(48 - id.count)) + ascii(passcode))
    }

    /// Other characters become a question mark, so they never fit to a package.
    private static func ascii(_ text: String) -> [UInt8] { text.unicodeScalars.map { $0.isASCII ? UInt8($0.value) : 63 } }

    /// The value that a package stores to check one of its keys.
    static func checkValue(_ key: [UInt8], _ hash: Hash) -> [UInt8] { zip(hash(key), key).map { $0 ^ $1 } }

    /// The keys for the sectors of an image: the one for the data and the one for the tweak.
    /// - Parameters:
    ///   - key: Key number 1 of the package.
    ///   - seed: The seed in the superblock of the image.
    ///   - isNew: True for images whose key is mixed with the seed once more.
    static func ofImage(_ key: [UInt8], _ seed: [UInt8], _ isNew: Bool) -> (dataKey: [UInt8], tweakKey: [UInt8]) {
        let both = hmacSha256(isNew ? hmacSha256(key, seed) : key, [1, 0, 0, 0] + seed)
        return (both.part(16, 16), both.part(0, 16))
    }

    /// Decrypts an entry. Its key comes from its row in the table of the package and from a key of the package.
    static func cipherOf(_ row: [UInt8], _ key: [UInt8], _ hash: Hash) -> EntryCipher {
        let both = hash(row + key)
        return EntryCipher(key: both.part(16, 16), iv: both.part(0, 16))
    }

    /// Decrypts data for the publishing tools with a published key. Returns nil when the data was made for another key.
    static func decryptRsa(_ data: [UInt8], _ key: RsaKey) -> [UInt8]? {
        // Two bytes, some random bytes that are not zero, a zero, and then the message.
        guard data.count == RsaKey.size, let plain = key.decrypt(data), plain[0] == 0, plain[1] == 2, let end = plain[2...].firstIndex(of: 0), end >= 10 else { return nil }
        return Array(plain[(end + 1)...])
    }
}

/// Decrypts data that comes in pieces (AES-CBC). Every piece has whole blocks of 16 bytes.
final class EntryCipher {
    private let key: [UInt8]
    private var iv: [UInt8]

    init(key: [UInt8], iv: [UInt8]) {
        self.key = key
        self.iv = iv
    }

    func update(_ data: [UInt8]) -> [UInt8] {
        if data.isEmpty { return [] }
        let plain = aesCbc(key, iv, data, true)
        // A block is mixed with the encrypted one in front of it.
        iv = data.part(data.count - 16, 16)
        return plain
    }
}

/// A private RSA key with 2048 bits. The keys for fake packages are published, so they are no secrets.
final class RsaKey: @unchecked Sendable {
    static let size = 256
    private let key: SecKey

    /// The numbers are hex texts. The exponent of the public key is 65537 as usual.
    private init(modulus: String, exponent: String, prime1: String, prime2: String, exponent1: String, exponent2: String, coefficient: String) {
        let numbers = ["00", modulus, "010001", exponent, prime1, prime2, exponent1, exponent2, coefficient].map { Self.part(2, Self.number($0)) }
        let attributes = [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPrivate, kSecAttrKeySizeInBits: Self.size * 8] as CFDictionary
        key = SecKeyCreateWithData(Data(Self.part(0x30, numbers.flatMap { $0 })) as CFData, attributes, nil)!
    }

    /// The plain bytes with their padding, nil when the key cannot decrypt the data.
    func decrypt(_ data: [UInt8]) -> [UInt8]? {
        guard let plain = SecKeyCreateDecryptedData(key, .rsaEncryptionRaw, Data(data) as CFData, nil) as Data? else { return nil }
        return bytes(max(0, Self.size - plain.count)) + plain
    }

    /// A number without a sign needs a zero in front when its highest bit is set.
    private static func number(_ hex: String) -> [UInt8] {
        let data = parseHex(hex)!
        return data[0] >= 0x80 ? [0] + data : data
    }

    /// A part of the key file: its type, its size and its content.
    private static func part(_ type: UInt8, _ content: [UInt8]) -> [UInt8] {
        let size = content.count
        let head = size < 0x80 ? [UInt8(size)] : size < 0x100 ? [0x81, UInt8(size)] : [0x82, UInt8(size >> 8), UInt8(size & 0xFF)]
        return [type] + head + content
    }

    /// Opens the image key of fake packages.
    static let fake = RsaKey(
        modulus: "C6CF71E7E59AF0D12A2C458BF92A0EC143058BC37117801DCD497DDE359D259BA0D7A0F27D6C087EAA5502682B23C644B84418EB56CF16A24803C9E74F87EB3D"
            + "30C31588BF20E79DFF770CDE1D241E63A94F8ABF5BBE601968333BFCED9F474E5FF8EACB3D00BD6701F92C6DC6AC1364E76714F3DC52696AB9832C4230131BB2"
            + "D8A5020D79ED96B10DF8CC0CDF81954F035809570E80692EFEFF5277EA7528A8FBC9BEBF9FBBB7798E1805E180BD50349481D353C269A2D24CCF6CF4572C104A"
            + "3FFB22FD8B97E2C95BA62BCDD61B6BDB687F4BC2A05034C005E58DEF2467FF9340CF2D62A2A050B1F13AA83DFD80D1F9B80522AFC8354590588EE33A7CBD3E27",
        exponent: "7F76CD0EE2D4DE051CC6D9A80E8DFA7BCA1EAA271A40F8F1228735DDDBFDEEF8C2BCBD01FB8BE23E63B2B1225C56496E11BE07440B9A2666D1492C8FD31BCFA4"
            + "A1B8D1FBA49ED2212883098AF6A00BA3D60F9B6368CCBC0C4E145B27A4A9F42BB9B87BC0E651AD1D77D46BB9CE20D126667E5E9EA2E96B90F373B8528F441103"
            + "0C1397393D132258D5438249DA6E7CA1C58CA5B009E0CE3DDFF49D3C9715E26AC72B3C509323DBBA4A226644AC78BB0E1A2743B57167AFF4AB48469373D042AB"
            + "9363E56C9ADE5024C0237D99793F2207E0C148561BDF830912B42D456BC9C06885999079961AD7F54D1F3783404AEC3937A680927DC580C7D66FFE8A7989C6B1",
        prime1: "FEF6BF1D69AB16250847556B86E43588722AB13DF8B644CAB3AB19D10424280A7455B8154509CC131CF2BA37A903908F0210FF257986CC18509A105F5B4C1C4E"
            + "B0A7E359B12DA0C6B0202C213312B3AF723483CD522FAF0F205A1BC0E2A376340FD7FCC141C9F979401742213E9DFDC7C150DE445AC931896A7805BE65B4E82D",
        prime2: "C79E4758007D6282B0D22281D4A8971B790C3AB0D7C930E3C3538E57EFF09B9FB39052C6942236AAE64A5F721D70E87658C8B291CE9CC3E9097F2E4797CC9039"
            + "153531DE1F0C8C0DC1C292BE97BF2F91A18C7D50A8212FD7A29A7EB5A72A9002D9F33DD1EBB8E05A799E7D8DCA186DBD9EA180286B2AFE51249B6F4D84778023",
        exponent1: "6D48E0544025C84129524227EBD2C7AB6B9C270AB41F944EFA421DB7BCB9AEBC046F758F105F89ACAB9CD2FAE6A4138368D45638FEE52B78449C34E65AA0BE05"
            + "70AD15C32D31AC975D88FCC1623DE2ED11DBB69EFC5A5A03F6CF08D45D90C92AB99BCFC81A65F35BE87FCFA5A64C5C2A120F92A5E3F0171E9A974586FDDB5425",
        exponent2: "2A51CE02442850E830207C9C55BF6039BCD1F0E768F8085B611FA7BFD0E88BB5B1D5D916AC750C6DF2E0B59775D268161F007D8B17E8784841712B18968011DB"
            + "68399CD6E0724286F01B160D3E12943D25A8A9309E545AD6366CD68C20628FA16B1F7C6DB2B1C12EAD36029C3ACA2F09D2459EEBF2BC6CAA3B3E90BC3867354D",
        coefficient: "0B671C0D6C57D3E7056594315655FD2808FA058ACC5539619763A016273DEDC116402A12EA6FD9D85856A8568B0D385E1E803B5F40806F624F28A269F3D3F7FD"
            + "B2C3524320929D978DA01507156EA40D56D3371AC49EDF0249B80A8462F5FAB93FA40976CCAAB99BA64FC16A64CED877AB4BF9A0AEDAF167877C985C7EB873F5"
    )

    /// Opens key number 3 of a package.
    static let metadata = RsaKey(
        modulus: "D212FC335F6DDB831609628B0356273782D477853529392D526B8C4C8CFB06C1845BE7D4F7BCD24E6245CD2ABBD77776453655273FB3F5F98EDA4BEFAA59AEB3"
            + "9BEA5498D206326A58312AE0D44F90B50A7DECF43A9C52672D99318E0C43E682FE0746E12E50D41F2D2F7ED908BA06B3BF2E203F4E3FFE44FFAA504357916994"
            + "49158282E40F4C8D9D2CC95B1D64BF888BD4C594E76547841EE57910FB989347B97D8512A640982CF792BC951932EDE890560D65C1AA78C62E54FD5F54A1F67E"
            + "E5E05F61C120B4B9B4330870E4DF8956ED012946775F8CB8A9F51E2EB3B9BFE009B78D28D4A6C3B81E1F07EBB4120B95B88530FDDC3913D07CDC8FEDF9C9A3C1",
        exponent: "32D903908FBDB08F572B285E0B8DB3EA5CD17EA890888CDD6A80BBB1DFC1F70DAA32F0B77CCB88800E8B64B0BE4CD60E9B8C1E2A64E1F35CD77601415E935C94"
            + "FEDD4662C31B5AE2A0BC2DEBC3980AA7B7856970682B644AB31FCC7DDC7C26F477F65CF2AE5A442DD3AB16620419BAFB90FFE23050896ECB56B2EBC09116925E"
            + "308EAEC7945DFD35E120F8AD3EBC08BFC036749FD5BB5208FD0666F37AB304F475295DE95FAA1030B20F5A1AC12AB3FECB21AD80EC8F20091CDBC55894C29CC6"
            + "CE82653E5790BCA98B06B4F072F677DF9864F1ECFE372DBCAE8C08811FC3C9891AC742824B2EDC8E8D73CEB1CC01D90870873C4408EC498F815AE240FF77FC0D",
        prime1: "F967AD9912310C56A22E161C46B34D5B43BE42A2F686968042C3C73FC342F58749339F075D6E2C04FDE3E1B2AE0A0CF0C7A61CA16350C8099C5124526C5E5EBD"
            + "1E2706BBBC9E94E135D46DB3CB3C68DD68B3FE6CCB8D8220762363B7E96810014EDCBA275D01C12D805E2BAF826BD884B6105286A7898EAE9AE289C6F7D587FB",
        prime2: "D7A10F9A8BF2C91195329A8CF0D94047F568A00DBDC1FC432F65F9C3610F257754ADD758AC8440608D3FF3658975B5C62C511A2F1F22E4431154BEC9B4C7B51B"
            + "050BBC569ACD4AD973685E5CFB92B78B0DFFF507CAB4C89B963C079E3E6B2A11F28AB18AD72E1BA5532406ED50B89067B1E241C69201EE10F061BBFBB27D4A73",
        exponent1: "52CC2DA09C9E75E728EE3DDEE345D14F941CCCC88729453B8D6EAB6E2AA7C71543A3048F905FEBF3384A77FA36B71576B6011A8E258782F155D8C6432AC0E598"
            + "C932D1946FD901BA0681E06D88F2242A2501645CBFF2D999673EF672EEE4E2335CF80040E32A9AF43D2286443CFB0AA57C3FCCF5F116C4AC88B4DE6294926A13",
        exponent2: "7C9DAD39E0D560149448197F8895D58B80AD858A4B773785D077BBBF89714A72CB726838EC02C67DC6440633511CC0FF958F0D75DC25BB0B7391A96D42D803B7"
            + "68D41E7562A37035797800C8F5EF15B9FC4E475AC870705B5298C0C2584A7096CCB810E12F788B2BA17FF9ACDEF0BB2BE266E3229231215792C4B8F23E762037",
        coefficient: "459755D422085EF35CB4057AFDAA4242AD9A8CA06CBB1D6854546E3E32E3537376F13E01EAD3CFEBEB233EC0BECEEC2C895FA8273A4CB7E674BC454C26C825FF"
            + "34632537E14810C193A6AFEBBAE3A2F13DEF63D8F4FDD3EEE25DE933CCADBA755C85AFCEA93DD1A217F3F698B3508E5EF6EB028EA162A7D62CEC91FF1540D2E3"
    )
}
