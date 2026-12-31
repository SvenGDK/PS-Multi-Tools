// Based on LibOrbisPkg, Copyright (c) 2018-2020 Maxton. License: LGPL-3.0
import Foundation

/// The keys of a PS4 package: from its passcode, or from the package itself when it is a fake package.
final class Ps4Keys {
    private static let checkValueSize = 32

    /// The first value belongs to the content ID.
    private static let checkValues = 32
    private static let storedKeys = checkValues + 7 * checkValueSize
    private static let metadataKey = storedKeys + PackageKeys.metadata * RsaKey.size
    private static let tableSize = storedKeys + 7 * RsaKey.size
    private static let mostTableBytes = 1 << 20

    private let file: RandomSource
    private let container: Ps4Container

    /// The package has a check value for each of its seven keys, and behind them the keys themselves in encrypted form.
    private let table: [UInt8]?

    /// The key for encrypted metadata, as the publishing tools get it from the package.
    private lazy var stored: [UInt8]? = table.flatMap { PackageKeys.decryptRsa($0.part(Self.metadataKey, RsaKey.size), RsaKey.metadata) }

    private var passcode: String?

    /// The key of the image.
    private(set) var image: [UInt8] = []

    /// - Parameter wanted: The passcode from the user, or nothing for fake packages. A wrong one is an error.
    init(file: RandomSource, container: Ps4Container, wanted: String?) throws {
        self.file = file
        self.container = container
        table = try container.find(PackageEntry.keys).flatMap { $0.fitsInto(file) && $0.size >= Self.tableSize && $0.size <= Self.mostTableBytes ? try $0.read(file) : nil }
        if let wanted = wanted?.trim().nilIfEmpty {
            let length = wanted.utf16.count
            if length != PackageKeys.passcodeLength {
                throw UserException(t("The passcode needs {0} characters, but this one has {1}.", PackageKeys.passcodeLength, length))
            }
            if !isPasscode(wanted) { throw UserException(t("The passcode does not belong to this package.")) }
            passcode = wanted
        } else {
            // Nearly all fake packages use 32 zeros. The others hold their key in a form that the keys of the publishing tools open.
            let zeros = String(repeating: "0", count: PackageKeys.passcodeLength)
            passcode = isPasscode(zeros) ? zeros : nil
        }
        guard let key = try passcode.map({ fromPasscode($0, PackageKeys.image) }) ?? findImageKey() else {
            throw UserException(t("This is not a fake package. It can only be extracted with its passcode."))
        }
        image = key
    }

    /// The key for an encrypted entry, or nil when it is not known.
    func of(_ entry: PackageEntry) -> [UInt8]? {
        if let passcode { return fromPasscode(passcode, entry.keyIndex) }
        return entry.keyIndex == PackageKeys.metadata ? stored : nil
    }

    private func fromPasscode(_ passcode: String, _ number: Int) -> [UInt8] { PackageKeys.fromPasscode(container.contentId, passcode, number, PackageKeys.sha256) }

    private func isPasscode(_ value: String) -> Bool { container.contentId.utf16.count == PackageKeys.contentIdLength && isKey(fromPasscode(value, 0), 0) }

    private func isKey(_ key: [UInt8], _ number: Int) -> Bool {
        guard let table else { return false }
        return PackageKeys.checkValue(key, PackageKeys.sha256) == table.part(Self.checkValues + number * Self.checkValueSize, Self.checkValueSize)
    }

    private func findImageKey() throws -> [UInt8]? {
        guard let entry = container.find(PackageEntry.imageKey), entry.size == RsaKey.size, entry.fitsInto(file), let stored else { return nil }
        guard let key = PackageKeys.decryptRsa(try entry.read(file, key: stored), RsaKey.fake) else { return nil }
        return key.count == Self.checkValueSize && isKey(key, PackageKeys.image) ? key : nil
    }
}
