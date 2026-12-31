import Foundation

/// Region of a game from its IDs.
enum PackageRegions {
    /// "America", "Europe", "Japan", "Asia", "Korea", "China", "International" or "" when the IDs do not tell it. The result is good for t(variable).
    /// - Parameters:
    ///   - contentId: For example EP0001-NPEB00001_00-0000000000000000. Its first letter names the store.
    ///   - titleId: For example BLES00001. The third letter of disc and store IDs names the region.
    static func of(_ contentId: String, _ titleId: String) -> String {
        let content = Array(contentId.unicodeScalars)
        if content.count == 36 && content[1] == "P" {
            let store = nameOf(content[0])
            if !store.isEmpty { return store }
        }
        let title = Array(titleId.unicodeScalars)
        if title.count != 9 { return "" }
        if titleId.hasPrefix("PCS") {
            switch title[3] {
            case "A", "E": return mark("America")
            case "B", "F": return mark("Europe")
            case "C", "G": return mark("Japan")
            case "D", "H": return mark("Asia")
            case "I": return mark("International")
            default: return ""
            }
        }
        return prefixes.contains(String(titleId.prefix(2))) ? nameOf(title[2]) : ""
    }

    private static let prefixes: Set<String> = ["BL", "BC", "NP", "UL", "UC", "SL", "SC", "MR"]

    private static func nameOf(_ letter: Unicode.Scalar) -> String {
        switch letter {
        case "U": mark("America")
        case "E": mark("Europe")
        case "J": mark("Japan")
        case "A", "H": mark("Asia")
        case "K": mark("Korea")
        case "C": mark("China")
        case "I": mark("International")
        default: ""
        }
    }
}
