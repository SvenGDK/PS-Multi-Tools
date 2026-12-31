import Foundation

/// Turns the version numbers and categories of PS4, PSP and PS Vita into readable texts.
enum TitleTexts {
    /// "01.09" becomes "1.09", "03.6000" and "02.600" become "3.60" and "2.60".
    static func version(_ version: String) -> String {
        let text = version.trim()
        let parts = text.components(separatedBy: ".")
        guard parts.count == 2, !parts[0].isEmpty, isNumber(parts[0]), isNumber(parts[1]), let major = Int(parts[0]) else { return text }
        let minor = parts[1].count > 2 && parts[1].dropFirst(2).allSatisfy { $0 == "0" } ? String(parts[1].prefix(2)) : parts[1]
        return String(major) + "." + minor
    }

    /// Region by the first letters of a content ID such as EP0001-CUSA00001_00-... It is English, show it with t(region). "" when they say nothing.
    static func contentIdRegion(_ contentId: String) -> String {
        switch contentId.prefix(2) {
        case "IV": mark("Homebrew")
        case "UP": "USA"
        case "EP": mark("Europe")
        case "JP": mark("Japan")
        case "HP", "AP": mark("Asia")
        case "KP": mark("Korea")
        case "IP": mark("International")
        default: ""
        }
    }

    /// CATEGORY of a PS4 application or package.
    static func ps4Category(_ category: String) -> String {
        switch category {
        case "ac": t("Add-on")
        case "bd": t("Blu-ray disc")
        case "gc": t("Game content")
        case "gd": t("Game")
        case "gda": t("System app")
        case "gdc": t("Large app")
        case "gdd": t("Background app")
        case "gde": t("Mini app or video service")
        case "gdk": t("Video service, web app")
        case "gdl": t("PS Cloud beta app")
        case "gdO": t("PS2 classic")
        case "gp": t("Update")
        case "gpc": t("Update of a large app")
        case "gpd": t("Update of a background app")
        case "gpe": t("Update of a mini app")
        case "gpk": t("Update of a web app")
        case "gpl": t("Update of a PS Cloud beta app")
        case "la": t("LiveArea")
        case "sd": t("Save data")
        default: unknown(category)
        }
    }

    /// CATEGORY of a PSP game.
    static func pspCategory(_ category: String) -> String {
        switch category {
        case "UG": t("Disc game")
        case "PG": t("Game update")
        case "EG": t("Game from the PlayStation Store")
        case "MG": t("Add-on")
        case "MA": t("App")
        case "ME", "1P": t("PS1 classic")
        case "MS": t("Save data")
        case "UV": t("UMD video")
        case "UA": t("UMD audio")
        default: unknown(category)
        }
    }

    /// CATEGORY of a PS Vita application.
    static func vitaCategory(_ category: String) -> String {
        switch category {
        case "ac": t("Add-on")
        case "gc": t("Game content")
        case "gd": t("Game")
        case "gda", "gdb": t("System app")
        case "gdc": t("Large app")
        case "gdd": t("Background app")
        case "gp": t("Update")
        case "gpc": t("Update of a large app")
        case "gpd": t("Update of a background app")
        case "sd": t("Save data")
        default: unknown(category)
        }
    }

    private static func unknown(_ category: String) -> String { category.isEmpty ? "" : t("Unknown ({0})", category) }

    private static func isNumber(_ text: String) -> Bool { text.utf8.allSatisfy { (48...57).contains($0) } }
}
