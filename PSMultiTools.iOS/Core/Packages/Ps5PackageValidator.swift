// The rules come from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK
// License: GNU General Public License, version 3
import Foundation

/// Checks the headers of a package, its param.json and its license. Signatures are not checked, because kstuff does not look at them.
enum Ps5PackageValidator {
    /// The passcode of all fake-signed packages.
    private static let passcode = String(repeating: "0", count: 32)
    /// The key of all test licenses.
    private static let licenseKey = parseHex("96C2268D69261C8B1E3B6BFF2FE04E12")!
    private static let licenseSize = 0x400
    private static let contentIdLength = 36

    /// - Parameter expectedContentId: The content ID that the package must have, or "" for any.
    static func validate(_ source: RandomSource, _ container: Ps5Container, _ expectedContentId: String) throws -> [CheckLine] {
        let lines = checkHeaders(container, expectedContentId)
        return container.isComplete ? lines + (try checkFiles(source, container)) : lines
    }

    private static func checkHeaders(_ container: Ps5Container, _ expectedContentId: String) -> [CheckLine] {
        var lines: [CheckLine] = []
        let complete = t(mark("LibProsperoPkg", "Complete package"))
        if let first = container.first {
            let signature = hex(first.signedByte, digits: 2)
            if container.isComplete {
                let text = first.isOfficial ? t(mark("LibProsperoPkg", "The package is complete and signed for the store (0x{0})."), signature)
                    : t(mark("LibProsperoPkg", "The package is complete and signed for debugging (0x{0})."), signature)
                lines.append(right(complete, text))
            } else if container.length <= container.offset {
                let text = t(mark("LibProsperoPkg", "The file ends in front of its container. It is not complete, or it is the first part of a split package."))
                lines.append(wrong(complete, text))
            } else {
                let text = t(mark("LibProsperoPkg", "The file is not complete. It has {0} of at least {1} bytes."),
                             Texts.number(container.length), Texts.number(container.end))
                lines.append(wrong(complete, text))
            }
            lines.append(check(t(mark("LibProsperoPkg", "Format version")), first.formatVersion == Ps5FirstBlock.requiredVersion, .wrong,
                               t(mark("LibProsperoPkg", "Version {0}. The console needs version {1}."), first.formatVersion, Ps5FirstBlock.requiredVersion)))
            lines.append(check(t(mark("LibProsperoPkg", "Place of the image")), first.imageOffset == Ps5FirstBlock.size, .warning,
                               t(mark("LibProsperoPkg", "0x{0}. Other packages have it at 0x{1}."), hex(first.imageOffset), hex(Ps5FirstBlock.size))))
            lines.append(check(t(mark("LibProsperoPkg", "Image")), first.imageSize > 0, .wrong, t(mark("LibProsperoPkg", "{0} bytes."), Texts.number(first.imageSize))))
            // Packages of the store have keys that the console gets with the license.
            if !first.isOfficial {
                let text = container.hasPlainImage ? t(mark("LibProsperoPkg", "The image is not encrypted, so kstuff can read it."))
                    : t(mark("LibProsperoPkg", "The image is encrypted. kstuff refuses the package. Only a console for developers can install it."))
                lines.append(check(t(mark("LibProsperoPkg", "Fake-signed image")), container.hasPlainImage, .warning, text))
            }
        } else {
            lines.append(wrong(complete, t(mark("LibProsperoPkg", "This is only the container of a package. A console cannot install it."))))
        }

        guard let header = container.header else {
            lines.append(wrong(t(mark("LibProsperoPkg", "Container")), t(mark("LibProsperoPkg", "The container of the package cannot be read."))))
            return lines
        }
        lines.append(right(t(mark("LibProsperoPkg", "Container")), t(mark("LibProsperoPkg", "{0} entries."), container.entries.count)))
        let hasKey = container.find(EntryNames.imageKey) != nil
        lines.append(check(t(mark("LibProsperoPkg", "Image key")), hasKey, .wrong,
                           hasKey ? t(mark("LibProsperoPkg", "The container has the key of the image.")) : t(mark("LibProsperoPkg", "The key of the image is missing."))))
        let idName = t(mark("LibProsperoPkg", "Content ID"))
        let contentId = header.contentId
        let shownId = contentId.withVisibleSigns
        if contentId.isEmpty {
            lines.append(wrong(idName, t(mark("LibProsperoPkg", "The package has no content ID."))))
        } else if contentId.unicodeScalars.count != contentIdLength {
            // It ends at the first zero byte, so a damaged one is too short.
            lines.append(wrong(idName, t("The content ID {0} has {1} instead of 36 characters.", shownId, contentId.unicodeScalars.count)))
        } else if expectedContentId.isEmpty || contentId == expectedContentId {
            lines.append(right(idName, shownId))
        } else {
            lines.append(wrong(idName, t(mark("LibProsperoPkg", "The package has {0} instead of {1}."), shownId, expectedContentId.withVisibleSigns)))
        }
        let text = t(mark("LibProsperoPkg", "Title ID {0}, license type 0x{1}, content type 0x{2}, flags 0x{3}, update: {4}."),
                     titleIdOf(shownId), hex(header.drmType), hex(header.contentType), hex(header.contentFlags, digits: 8), container.patchKind.rawValue)
        lines.append(right(t(mark("LibProsperoPkg", "Content")), text))
        return lines
    }

    /// The files that a console reads before it installs a package.
    private static func checkFiles(_ source: RandomSource, _ container: Ps5Container) throws -> [CheckLine] {
        guard let header = container.header else { return [] }
        let param = try checkParam(source, container, header.contentId)

        // kstuff only reads licenses that were made for it. All other packages need the license of the store.
        if !container.hasPlainImage { return [param] }
        let name = t(mark("LibProsperoPkg", "License"))
        guard let entry = container.find(EntryNames.licenseDat) else {
            if header.drmType == 0 { return [param, right(name, t(mark("LibProsperoPkg", "The package needs no license.")))] }
            return [param, wrong(name, t(mark("LibProsperoPkg", "The license is missing.")))]
        }
        do {
            guard let license = try container.read(source, entry, passcode: passcode) else {
                return [param, CheckLine(state: .unknown, name: name, text: t(mark("LibProsperoPkg", "The license is encrypted with a passcode that is not known.")))]
            }
            if let problem = problemOfLicense(license) { return [param, wrong(name, t(mark("LibProsperoPkg", "kstuff refuses the license. {0}"), problem))] }
            return [param, right(name, t(mark("LibProsperoPkg", "kstuff accepts the license.")))]
        } catch let error as FormatException {
            return [param, wrong(name, error.message)]
        }
    }

    private static func checkParam(_ source: RandomSource, _ container: Ps5Container, _ contentId: String) throws -> CheckLine {
        let name = "param.json"
        guard let entry = container.find(EntryNames.paramJson) else { return wrong(name, t(mark("LibProsperoPkg", "The package has no param.json."))) }
        let values: JsonObject?
        do {
            let text = try (container.read(source, entry) ?? []).text()
            values = try JsonText.parse(text) { FormatException(t(mark("LibProsperoPkg", "sce_sys/param.json cannot be read. {0}"), t("Check line {0}.", $0))) }.object
        } catch let error as FormatException {
            return wrong(name, error.message)
        }
        guard let values, !values.isEmpty else { return wrong(name, t(mark("LibProsperoPkg", "sce_sys/param.json has no values."))) }
        var id = ""
        if case let .text(text)? = values["contentId"] { id = text }
        if id == contentId { return right(name, t(mark("LibProsperoPkg", "It has the content ID of the package."))) }
        if id.isEmpty { return CheckLine(state: .warning, name: name, text: t(mark("LibProsperoPkg", "It has no content ID."))) }
        return CheckLine(state: .warning, name: name, text: t(mark("LibProsperoPkg", "It has another content ID: {0}."), id.withVisibleSigns))
    }

    /// Checks a license the way kstuff does it: its type is 0x200, and the two halves of the SHA-256 of the content ID are right. The second half is encrypted.
    /// The license of a store fails, because only the console can read it. Nil when nothing is wrong.
    static func problemOfLicense(_ license: [UInt8]) -> String? {
        if license.count < licenseSize || !license.hasAt(0, "RIF\0") { return t(mark("LibProsperoPkg", "This is not a license.")) }
        let hash = sha256(license.part(0x20, 0x30))
        let firstHalf = hash.part(0, 16)
        if license.u16be(0x50) != 0x200 || !license.hasAt(0x260, firstHalf) { return t(mark("LibProsperoPkg", "This is not a test license.")) }
        let secret = aesCbc(licenseKey, firstHalf, license, true, offset: 0x270, count: 0x90)
        return secret.hasAt(0, hash.part(16, 16)) ? nil : t(mark("LibProsperoPkg", "The encrypted part of the license does not belong to its content ID."))
    }

    /// Title ID between the first "-" and the next "_" of a content ID.
    private static func titleIdOf(_ contentId: String) -> String { contentId.substringAfter("-", "").substringBefore("_") }

    private static func right(_ name: String, _ text: String) -> CheckLine { CheckLine(state: .right, name: name, text: text) }

    private static func wrong(_ name: String, _ text: String) -> CheckLine { CheckLine(state: .wrong, name: name, text: text) }

    private static func check(_ name: String, _ isRight: Bool, _ otherwise: CheckState, _ text: String) -> CheckLine {
        CheckLine(state: isRight ? .right : otherwise, name: name, text: text)
    }
}
