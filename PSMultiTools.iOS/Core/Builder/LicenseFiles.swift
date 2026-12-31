// From LibProsperoPkg, a library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GNU General Public License, version 3
import Foundation

/// Makes the license of a fake-signed package: license.dat and license.info in sce_sys. Without them the console shows a lock on the application and does not
/// start it. The publishing tools make the same files.
///
///     license.dat   1,024 bytes (big-endian)
///       0x000  "RIF", version 1 at 0x04, 0xFFFF at 0x06, "QPaC" at 0x14, end of the license at 0x18, content ID at 0x20
///       0x050  type 0x200 (test license), 0x10, content type, kind (3 = full, 2 = upgradable, 1 = demo, 0 = add-on)
///       0x060  1
///       0x260  first half of the SHA-256 of the content ID with 48 bytes
///       0x270  144 bytes, encrypted with AES-128-CBC. The value at 0x260 is the start vector:
///                the second half of the hash, 80 bytes 0, 16 bytes 0, the entitlement key, 16 bytes 0
///       0x300  signature over everything in front of it (RSA-2048, SHA-256)
///     license.info  512 bytes: content ID, entitlement key at 0x30, content type at 0x44, 1 at 0x4C
///
/// kstuff accepts a license when its type is 0x200 and both halves of the hash are right.
enum LicenseFiles {
    private static let licenseSize = 0x400
    private static let infoSize = 0x200
    private static let idSize = 0x30
    private static let halfHash = 16
    private static let hashPlace = 0x260
    private static let secretPlace = 0x270
    private static let secretSize = 0x90
    private static let keyInSecret = 0x70
    private static let signaturePlace = 0x300

    /// The key of all test licenses.
    private static let secretKey = parseHex("96C2268D69261C8B1E3B6BFF2FE04E12")!

    /// Makes license.dat.
    /// - Parameters:
    ///   - drmType: applicationDrmType in param.json. Only applications have it.
    ///   - entitlementKey: The key of an add-on with 16 bytes, or nil.
    static func createLicense(_ contentId: String, _ isAddOn: Bool, _ drmType: String, _ entitlementKey: [UInt8]?) throws -> [UInt8] {
        var id = bytes(idSize)
        id.put(0, FileSystem.bytesOf(contentId))
        let hash = sha256(id)
        var secret = bytes(secretSize)
        secret.put(0, hash, from: halfHash)
        if let entitlementKey { secret.put(keyInSecret, entitlementKey) }

        var license = bytes(licenseSize)
        license.put(0, Array("RIF".utf8))
        license.putU16be(0x04, 1)
        license.putU16be(0x06, 0xFFFF)
        license.put(0x14, Array("QPaC".utf8))
        license.putI64be(0x18, Int.max) // no end
        license.put(0x20, id)
        license.putU16be(0x50, 0x200)
        license.putU16be(0x52, 0x10)
        license.putU16be(0x54, contentTypeOf(isAddOn))
        license.putU16be(0x56, isAddOn ? 0 : kindOf(drmType))
        license.putI64be(0x60, 1)
        license.put(hashPlace, hash, count: halfHash)
        license.put(secretPlace, aesCbc(secretKey, hash.part(0, halfHash), secret, false))
        license.put(signaturePlace, try PackageRsa.signLicense(license, signaturePlace))
        return license
    }

    /// Makes license.info.
    static func createInfo(_ contentId: String, _ isAddOn: Bool, _ entitlementKey: [UInt8]?) -> [UInt8] {
        var info = bytes(infoSize)
        info.put(0, FileSystem.bytesOf(contentId))
        if let entitlementKey { info.put(idSize, entitlementKey) }
        info.putI32be(0x44, contentTypeOf(isAddOn))
        info.putI32be(0x4C, 1)
        return info
    }

    /// The number of the kind of a package.
    static func contentTypeOf(_ isAddOn: Bool) -> Int { isAddOn ? 0x21 : 0x20 }

    private static func kindOf(_ drmType: String) -> Int {
        switch drmType.lowercased() {
        case "demo": 1
        case "upgradable": 2
        default: 3
        }
    }
}
