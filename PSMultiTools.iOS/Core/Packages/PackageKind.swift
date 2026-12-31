import Foundation

/// What a package contains.
enum PackageKind: CaseIterable {
    case game
    case update
    case addOn
    case theme
    case other

    /// The English name.
    var text: String {
        switch self {
        case .game: mark("Game")
        case .update: mark("Update")
        case .addOn: mark("Add-on")
        case .theme: mark("Theme")
        case .other: mark("Other")
        }
    }

    var label: String { t(text) }
}
