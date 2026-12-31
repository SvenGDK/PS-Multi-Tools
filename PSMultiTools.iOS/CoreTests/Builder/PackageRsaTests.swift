import Security
import XCTest
@testable import Core

final class PackageRsaTests: XCTestCase {
    override func setUp() { BuildData.useAppFiles() }

    func testOnlyThePrivateKeyCanReadEncryptedData() throws {
        let attributes = [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits: PackageRsa.size * 8] as CFDictionary
        let key = try XCTUnwrap(SecKeyCreateRandomKey(attributes, nil))
        let form = try XCTUnwrap(SecKeyCopyPublicKey(key).flatMap { SecKeyCopyExternalRepresentation($0, nil) }) as Data
        // The numbers of the key: a frame of 4 bytes, the head of the first number with 4 bytes, a zero, the modulus and the exponent with 5 bytes.
        XCTAssertEqual(form.count, 9 + PackageRsa.size + 5)
        let modulus = [UInt8](form).part(9, PackageRsa.size)
        let data = Samples.random(32)
        let encrypted = try PackageRsa.encrypt(modulus, data)
        XCTAssertEqual(encrypted.count, PackageRsa.size)
        let plain = try XCTUnwrap(SecKeyCreateDecryptedData(key, .rsaEncryptionPKCS1, Data(encrypted) as CFData, nil)) as Data
        XCTAssertEqual([UInt8](plain), data)
        XCTAssertNotEqual(try PackageRsa.encrypt(modulus, data), encrypted, "The padding is random.")
    }

    func testAllPublicKeysAreComplete() throws {
        let keys = try (0..<PackageRsa.packageKeys).map(PackageRsa.key) + [PackageRsa.image]
        for key in keys {
            XCTAssertEqual(key.count, PackageRsa.size)
            XCTAssertTrue(key[0] >= 0x80 && key[PackageRsa.size - 1] & 1 == 1)
            XCTAssertEqual(try PackageRsa.encrypt(key, bytes(32)).count, PackageRsa.size)
        }
        XCTAssertEqual(Set(keys).count, keys.count)
    }

    func testTheSignatureOfATestLicenseIsRight() throws {
        let license = Samples.random(0x300)
        let signature = try PackageRsa.signLicense(license, 0x300)
        XCTAssertEqual(signature.count, 256)
        XCTAssertEqual(try PackageRsa.signLicense(license + [1], 0x300), signature)
        let key = try XCTUnwrap(SecKeyCreateWithData(
            Data(try BuilderFiles.read("license-key.bin")) as CFData, [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPrivate] as CFDictionary, nil
        ))
        let publicKey = try XCTUnwrap(SecKeyCopyPublicKey(key))
        XCTAssertTrue(SecKeyVerifySignature(publicKey, .rsaSignatureMessagePKCS1v15SHA256, Data(license) as CFData, Data(signature) as CFData, nil))
    }
}
