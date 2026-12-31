// From LibProsperoPkg, a library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GNU General Public License, version 3
// The library names LibOrbisPkg as the source of this part, Copyright (c) 2018-2020 Maxton. License: LGPL-3.0
import Foundation
import Security

/// Encrypts data with a public RSA key, which is given by its modulus.
typealias Encrypt = (_ modulus: [UInt8], _ data: [UInt8]) throws -> [UInt8]

/// The published RSA keys for packages: public ones that encrypt the keys of a package, and the one that signs test licenses.
enum PackageRsa {
    /// Size of a key and of everything that is encrypted with it.
    static let size = 384

    /// Number of keys that a package gets from its content ID and its passcode.
    static let packageKeys = 7

    /// The public key for the key of the image.
    static var image: [UInt8] { get throws { try key(packageKeys) } }

    /// The digest of the header is encrypted with one of the keys for the package, too.
    static var header: [UInt8] { get throws { try key(3) } }

    /// The public key for one of the keys of a package. The file has them one after the other, and the one for the key of the image at its end.
    static func key(_ index: Int) throws -> [UInt8] { try BuilderFiles.read("package-keys.bin").part(index * size, size) }

    /// Encrypts data (PKCS #1 v1.5). A part of the padding is random, so two results are never the same.
    static func encrypt(_ modulus: [UInt8], _ data: [UInt8]) throws -> [UInt8] {
        // Both numbers of a public key are positive, so the modulus gets a zero in front of its highest bit. The exponent is 65537.
        let numbers = element(0x02, [0] + modulus) + element(0x02, [1, 0, 1])
        let key = try open(element(0x30, numbers), kSecAttrKeyClassPublic)
        return try run { SecKeyCreateEncryptedData(key, .rsaEncryptionPKCS1, Data(data) as CFData, &$0) }
    }

    /// The signature of a test license (RSA-2048, SHA-256). It is always the same for the same data.
    static func signLicense(_ data: [UInt8], _ count: Int) throws -> [UInt8] {
        let key = try open(try BuilderFiles.read("license-key.bin"), kSecAttrKeyClassPrivate)
        return try run { SecKeyCreateSignature(key, .rsaSignatureMessagePKCS1v15SHA256, Data(data[0..<count]) as CFData, &$0) }
    }

    /// An element of a key file (ASN.1): its kind, the size of its content in three bytes, and the content.
    private static func element(_ kind: UInt8, _ content: [UInt8]) -> [UInt8] {
        if content.count < 0x80 { return [kind, UInt8(content.count)] + content }
        return [kind, 0x82, UInt8(content.count >> 8), UInt8(content.count & 0xFF)] + content
    }

    /// Opens a key in the form of PKCS #1.
    private static func open(_ key: [UInt8], _ kind: CFString) throws -> SecKey {
        let attributes = [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kind] as CFDictionary
        var error: Unmanaged<CFError>?
        guard let result = SecKeyCreateWithData(Data(key) as CFData, attributes, &error) else { throw failure(error) }
        return result
    }

    private static func run(_ work: (inout Unmanaged<CFError>?) -> CFData?) throws -> [UInt8] {
        var error: Unmanaged<CFError>?
        guard let result = work(&error) else { throw failure(error) }
        return [UInt8](result as Data)
    }

    private static func failure(_ error: Unmanaged<CFError>?) -> Error { error?.takeRetainedValue() ?? IOException("RSA") }
}
