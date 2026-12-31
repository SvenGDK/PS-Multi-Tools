import SwiftUI

/// Colors of a theme. bg = surfaces, line = borders, fg = text, tint = icon colors by tool group. The names are the ones of the desktop program.
final class Palette: Sendable {
    enum Key: Sendable {
        case bgApp, bgAppEnd, bgSide, bgCard, bgCardHover, bgSunken, bgControl, bgControlHover, bgControlPressed, bgPopup, bgPopupHover, bgScrim
        case line, lineStrong, fg, fgDim, fgMuted, fgDisabled
        case accent, accentHover, accentPressed, accentText, accentSoft, accentSelection, fgOnAccent
        case ok, warn, bad, okSoft, warnSoft, badSoft, plate, plateEnd
        case tintBlue, tintBlueSoft, tintViolet, tintVioletSoft, tintTeal, tintTealSoft, tintAmber, tintAmberSoft, tintRose, tintRoseSoft
    }

    let isDark: Bool
    private let colors: [Key: Color]
    private let values: [Key: UInt32]

    init(isDark: Bool, colors: [Key: UInt32]) {
        self.isDark = isDark
        values = colors
        self.colors = colors.mapValues { Color(.sRGB, red: Double($0 >> 16 & 255) / 255, green: Double($0 >> 8 & 255) / 255, blue: Double($0 & 255) / 255, opacity: Double($0 >> 24) / 255) }
    }

    subscript(_ key: Key) -> Color { colors[key] ?? .clear }

    var bgSide: Color { self[.bgSide] }
    var bgCard: Color { self[.bgCard] }
    var bgSunken: Color { self[.bgSunken] }
    var bgControl: Color { self[.bgControl] }
    var bgControlPressed: Color { self[.bgControlPressed] }
    var bgPopup: Color { self[.bgPopup] }
    var line: Color { self[.line] }
    var lineStrong: Color { self[.lineStrong] }
    var fg: Color { self[.fg] }
    var fgDim: Color { self[.fgDim] }
    var fgMuted: Color { self[.fgMuted] }
    var fgDisabled: Color { self[.fgDisabled] }
    var accent: Color { self[.accent] }
    var accentPressed: Color { self[.accentPressed] }
    var accentText: Color { self[.accentText] }
    var accentSoft: Color { self[.accentSoft] }
    var accentSelection: Color { self[.accentSelection] }
    var fgOnAccent: Color { self[.fgOnAccent] }
    var ok: Color { self[.ok] }
    var warn: Color { self[.warn] }
    var bad: Color { self[.bad] }
    var okSoft: Color { self[.okSoft] }
    var warnSoft: Color { self[.warnSoft] }
    var badSoft: Color { self[.badSoft] }
    var tintTeal: Color { self[.tintTeal] }
    var tintViolet: Color { self[.tintViolet] }
    var tintAmber: Color { self[.tintAmber] }
    var tintRose: Color { self[.tintRose] }
    var tintBlue: Color { self[.tintBlue] }

    /// Behind all pages: one color in most themes and a gradient in one.
    var background: LinearGradient { LinearGradient(colors: [self[.bgApp], self[.bgAppEnd]], startPoint: .topLeading, endPoint: .bottomTrailing) }

    /// One color for places that need a solid one, such as sheets.
    var solid: Color { values[.bgApp] == values[.bgAppEnd] ? self[.bgApp] : Color(red: 0x0B / 255, green: 0x1A / 255, blue: 0x35 / 255) }

    var plate: LinearGradient { LinearGradient(colors: [self[.plate], self[.plateEnd]], startPoint: .top, endPoint: .bottom) }

    func tint(_ group: ToolGroup) -> Color {
        switch group {
        case .editors: self[.tintViolet]
        case .connection: self[.tintTeal]
        case .discImages, .drives: self[.tintAmber]
        case .sound: self[.tintRose]
        default: self[.tintBlue]
        }
    }

    func tintSoft(_ group: ToolGroup) -> Color {
        switch group {
        case .editors: self[.tintVioletSoft]
        case .connection: self[.tintTealSoft]
        case .discImages, .drives: self[.tintAmberSoft]
        case .sound: self[.tintRoseSoft]
        default: self[.tintBlueSoft]
        }
    }
}

/// The themes to choose from.
enum ThemeChoice: String, CaseIterable, Codable, Identifiable {
    case automatic, midnight, graphite, deepBlue, light

    var id: Self { self }

    var label: String {
        switch self {
        case .automatic: t("Automatic")
        case .midnight: t("Midnight")
        case .graphite: t("Graphite")
        case .deepBlue: t("Deep blue")
        case .light: t("Light")
        }
    }

    var description: String {
        switch self {
        case .automatic: t("Midnight or Light, like the system")
        case .midnight: t("Dark navy with blue tiles")
        case .graphite: t("Neutral gray, tool icons colored by group")
        case .deepBlue: t("Blue gradient behind translucent cards")
        case .light: t("Bright surfaces for daylight")
        }
    }

    func palette(isSystemDark: Bool) -> Palette {
        switch self {
        case .automatic: isSystemDark ? .midnight : .light
        case .midnight: .midnight
        case .graphite: .graphite
        case .deepBlue: .deepBlue
        case .light: .light
        }
    }
}

/// The colors of the current theme. Views that read them are drawn again when the user chooses another one.
@MainActor
var palette: Palette { AppHost.shared.palette }
