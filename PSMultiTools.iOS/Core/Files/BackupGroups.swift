import Foundation

/// The groups of a library. The names are English, show them with t(group).
enum BackupGroups {
    static let games = mark("Games")
    static let updates = mark("Updates")
    static let addOns = mark("Add-ons")
    static let apps = mark("Apps")
    static let homebrew = mark("Homebrew")
    static let ps1Classics = mark("PS1 classics")
    static let videos = mark("Videos")
    static let themes = mark("Themes")
    static let others = mark("Others")
    static let mobile = "PlayStation Mobile"

    /// Content types of PS Vita packages.
    private static let themeType = 0x1F
    private static let mobileType = 0x18
    private static let mobileUnityType = 0x1D

    /// PS3 programs that are no games: players, services and PlayStation Home.
    private static let ps3Apps: Set<String> = ["AM", "AP", "AS", "AT", "AV", "BV", "HM", "WT"]

    static func ofPs3(_ category: String, isUpdate: Bool = false) -> String { isUpdate ? updates : ps3Apps.contains(category) ? apps : games }

    /// - Parameters:
    ///   - isPs1: True when the game is a PS1 disc in a PBP file.
    ///   - isPackage: Add-ons from the store have the same category as programs on a Memory Stick.
    static func ofPsp(_ category: String, isPs1: Bool = false, isPackage: Bool = false) -> String {
        if isPs1 { return ps1Classics }
        switch category {
        case "UG", "EG": return games
        case "ME", "1P": return ps1Classics
        case "PG": return updates
        case "MG", "MA": return isPackage ? addOns : homebrew
        case "UV", "UA": return videos
        default: return others
        }
    }

    static func ofVita(_ category: String, contentType: Int = 0) -> String {
        if contentType == themeType { return themes }
        if contentType == mobileType || contentType == mobileUnityType { return mobile }
        switch category {
        case "gd": return games
        case "gp": return updates
        case "ac": return addOns
        default: return others
        }
    }

    static func ofPs4(_ category: String) -> String {
        switch category {
        case "gd", "gdO": games
        case "gp": updates
        case "ac": addOns
        default: others
        }
    }

    /// An extracted application of the PS5.
    static func ofPs5(_ param: JsonGroup, _ contentId: String, _ titleId: String) -> String {
        if (param.number("applicationCategoryType") ?? 0) != 0 || titleId.hasPrefixIgnoreCase("NPXS") { return apps }
        // Homebrew has no real content ID, or an SDK version of zero and no address for updates. Repacked games can have a zero as well, but they keep the address.
        let sdk = param.text("sdkVersion")
        let hasNoSdk = !sdk.isEmpty && JsonRules.firmwareText(sdk).isEmpty
        return isHomebrew(contentId) || (hasNoSdk && param.text("versionFileUri").isBlank) ? homebrew : games
    }

    /// A package of the PS5 with the English name of its type.
    static func ofPs5(_ type: String, _ contentId: String) -> String {
        switch type {
        case "Update": updates
        case "Add-on": addOns
        case "", "Game": isHomebrew(contentId) ? homebrew : games
        default: apps
        }
    }

    private static func isHomebrew(_ contentId: String) -> Bool { contentId.isBlank || contentId.hasPrefixIgnoreCase("IV") }
}
