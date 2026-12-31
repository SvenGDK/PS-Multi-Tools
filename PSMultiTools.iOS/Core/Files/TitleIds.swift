import Foundation

/// Every blank that a title can contain, for the inside of [ ] in a ``Pattern``. "\s" alone leaves out two of them.
let blanks = "\\s\\u000B\\u0085\\p{Z}"

/// Title IDs of PS1 and PS2 discs, as they stand in file names and lists.
enum TitleIds {
    private static let anyId = Pattern("(?<![A-Z])([A-Z]{4})[_\\- ]?([0-9]{3})\\.?([0-9]{2})(?![0-9])")

    /// Finds an ID in a text: "SLUS_200.62" and "SLUS20062" become "SLUS-20062". Nil when there is none.
    static func normalize(_ text: String) -> String? { anyId.find(text.uppercased()).map { $0[1] + "-" + $0[2] + $0[3] } }

    /// Region of a disc: Europe, US, Japan, Korea, Asia, China, or "" when it is not known.
    static func regionOf(_ id: String) -> String {
        switch id.prefix(4).uppercased() {
        case "SLES", "SCES", "SLED", "SCED", "PEPX": mark("Europe")
        case "SLUS", "SCUS", "PUPX": "US"
        case "SLPS", "SLPM", "SCPS", "SCPM", "SIPS", "ESPM", "PAPX", "PCPX": mark("Japan")
        case "SLKA", "SCKA": mark("Korea")
        case "SLAJ", "SCAJ": mark("Asia")
        case "SCCS": mark("China")
        default: ""
        }
    }
}
