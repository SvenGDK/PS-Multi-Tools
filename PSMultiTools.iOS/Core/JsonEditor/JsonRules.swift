import Foundation

/// Forms of the values in param.json. The checks return an error text, or nil when the value is fine.
enum JsonRules {
    private static let titleIdForm = Pattern("[A-Z]{4}[0-9]{5}")
    private static let contentIdForm = Pattern("[A-Z]{2}[0-9]{4}-[A-Z]{4}[0-9]{5}_[0-9]{2}-[A-Z0-9]{16}")
    private static let serviceIdForm = Pattern("[A-Z]{2}[0-9]{4}-[A-Z]{4}[0-9]{5}_[0-9]{2}")
    private static let versionForm = Pattern("[0-9]{2}\\.[0-9]{3}\\.[0-9]{3}")
    private static let masterVersionForm = Pattern("[0-9]{2}\\.[0-9]{2}")
    private static let firmwareForm = Pattern("0x[0-9A-Fa-f]{16}")

    static func titleId(_ text: String) -> String? { titleIdForm.matches(text) ? nil : t("Use four letters and five digits, for example PPSA12345.") }

    static func contentId(_ text: String) -> String? { contentIdForm.matches(text) ? nil : t("Use 36 characters in the form UP9000-PPSA12345_00-0123456789ABCDEF.") }

    /// The part in front of the last dash, as add-ons use it.
    static func serviceId(_ text: String) -> String? { serviceIdForm.matches(text) ? nil : t("Use 19 characters in the form UP9000-PPSA12345_00.") }

    static func version(_ text: String) -> String? { versionForm.matches(text) ? nil : t("Use the format 01.000.000.") }

    static func masterVersion(_ text: String) -> String? { masterVersionForm.matches(text) ? nil : t("Use the format 01.00.") }

    static func digits(_ text: String) -> String? { !text.isEmpty && text.allSatisfy(\.isAsciiDigit) ? nil : t("Only digits are allowed.") }

    static func firmware(_ text: String) -> String? { firmwareForm.matches(text) ? nil : t("Use 0x and 16 digits, for example 0x0451000000000000.") }

    static func age(_ text: String) -> String? { parseNumber(text).map((0...99).contains) == true ? nil : t("Use an age from 0 to 99.") }

    /// Whole numbers, also as 0x and hexadecimal digits. Nil when the text is none.
    static func parseNumber(_ text: String) -> Int? {
        let number = text.trim()
        if number.hasPrefixIgnoreCase("0x") {
            let digits = number.dropFirst(2)
            return digits.utf8.allSatisfy { hexDigit($0) != nil } ? Int(digits, radix: 16) : nil
        }
        return Int(withPlainDigits(number))
    }

    /// The number keyboards of some languages have other digits than 0 to 9.
    private static func withPlainDigits(_ text: String) -> String {
        if text.utf8.allSatisfy({ $0 < 128 }) { return text }
        return String(text.map { sign in
            let scalars = sign.unicodeScalars
            guard scalars.count == 1, scalars.first?.properties.numericType == .decimal, let value = sign.wholeNumberValue else { return sign }
            return Character(String(value))
        })
    }

    /// "4.51", "04.51" and "0451000000000000" become "0x0451000000000000", "2.00.00.09" becomes "0x0200000900000000". Nil when the text is no firmware version.
    static func toFirmware(_ text: String) -> String? {
        let version = text.trim()
        if firmwareForm.matches(version) { return version }
        if firmwareForm.matches("0x" + version) { return "0x" + version }
        let parts = version.components(separatedBy: ".")
        let isVersion = parts.count <= 4 && parts.allSatisfy { (1...2).contains($0.count) && $0.allSatisfy(\.isAsciiDigit) } && parts.dropFirst().allSatisfy { $0.count == 2 }
        return isVersion ? "0x" + parts.map { $0.padStart(2, "0") }.joined().padEnd(16, "0") : nil
    }

    /// "0x0451000000000000" becomes "04.51", "0x0200000900000000" becomes "02.00.00.09". Zero and unreadable values become "".
    static func firmwareText(_ version: String) -> String { Ps5ParamInfo.firmwareText(version) }
}
