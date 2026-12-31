import Foundation

/// Finds values a console will not accept. The file can be saved anyway.
enum SfoChecks {
    private static let titleId = Pattern("[A-Z]{4}[0-9]{5}")
    private static let contentId = Pattern("[A-Z]{2}[A-Z0-9]{4}-[A-Z0-9]{9}_[0-9]{2}-[A-Z0-9_]{16}")
    private static let longVersion = Pattern("[0-9]{2}\\.[0-9]{2}")
    private static let shortVersion = Pattern("[0-9]\\.[0-9]{2}")
    private static let ps3Firmware = Pattern("[0-9]{2}\\.[0-9]{4}")
    private static let vitaFirmware = Pattern("[0-9]{2}\\.[0-9]{3}")
    private static let communicationId = Pattern("NPWR[0-9]{5}_[0-9]{2}")

    /// A hint about the value of a key, or nil when it looks right.
    static func check(_ sfo: SfoFile, _ key: String) -> String? {
        guard let entry = sfo.find(key), !entry.isNumber else { return nil }
        let text = entry.text
        if text.isEmpty { return ["TITLE", "TITLE_ID", "CATEGORY", "DISC_ID"].contains(key) ? t("This value should not be empty.") : nil }
        switch key {
        case "TITLE_ID", "DISC_ID": return titleId.matches(text) || text == "MSTKUPDATE" ? nil : t("Expected: four letters and five digits.")
        case "CONTENT_ID": return checkContentId(text, sfo.text("TITLE_ID"))
        case "VERSION", "APP_VER", "TARGET_APP_VER": return longVersion.matches(text) ? nil : t("Expected a format such as 01.00.")
        case "DISC_VERSION", "PSP_SYSTEM_VER": return shortVersion.matches(text) ? nil : t("Expected a format such as 1.00.")
        case "PS3_SYSTEM_VER": return ps3Firmware.matches(text) ? nil : t("Expected a format such as 04.8000.")
        case "PSP2_DISP_VER": return vitaFirmware.matches(text) ? nil : t("Expected a format such as 03.600.")
        case "NP_COMMUNICATION_ID": return communicationId.matches(text) ? nil : t("Expected a format such as NPWR00001_00.")
        default: return nil
        }
    }

    private static func checkContentId(_ text: String, _ titleId: String) -> String? {
        if !contentId.matches(text) {
            return text.utf16.count == 36 ? t("Expected a format such as EP0001-ABCD00001_00-0000000000000000.")
                : t("A content ID has 36 characters, but this one has {0}.", text.utf16.count)
        }
        let id = String(text.dropFirst(7).prefix(9))
        return titleId.utf16.count == 9 && id != titleId ? t("The title ID in it is {0}, but the parameter TITLE_ID is {1}.", id, titleId) : nil
    }
}
