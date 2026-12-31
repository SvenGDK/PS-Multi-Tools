import SwiftUI

/// Text size, colors and colored words of the kernel log. The settings keep them. Colors have the form 0xAARRGGBB.
@MainActor @Observable
final class KernelLogStyle {
    private static let rulesKey = "ps5.log.rules"
    private static let sizeKey = "ps5.log.size"
    private static let wrapKey = "ps5.log.wrap"
    private static let textKey = "ps5.log.text"
    private static let backKey = "ps5.log.back"

    private(set) var rules: LogRules
    private(set) var size: Int
    private(set) var wraps: Bool
    /// Nil: the color of the theme.
    private(set) var textColor: Int?
    private(set) var backColor: Int?
    /// The word that the user is typing. It gets a color when it is complete.
    var word = ""

    init() {
        let settings = AppHost.shared.settings
        rules = LogRules.parse(settings.value(Self.rulesKey))
        size = settings.value(Self.sizeKey)?.toInt().flatMap { KernelLog.fontSizes.contains($0) ? $0 : nil } ?? 12
        wraps = settings.value(Self.wrapKey) != "false"
        textColor = settings.value(Self.textKey).flatMap(LogRules.colorOf)
        backColor = settings.value(Self.backKey).flatMap(LogRules.colorOf)
    }

    func setRules(_ value: LogRules) {
        rules = value
        AppHost.shared.settings.setValue(Self.rulesKey, value.rules.isEmpty ? nil : value.toJson())
    }

    /// Colors a word, or takes its color away.
    func toggle(_ word: String) { setRules(hasColor(word) ? rules.minus(word) : rules.plus(word, rules.nextColor)) }

    func hasColor(_ word: String) -> Bool { rules.rules.contains { $0.word == word } }

    func setSize(_ value: Int) {
        size = value
        AppHost.shared.settings.setValue(Self.sizeKey, String(value))
    }

    func setWraps(_ value: Bool) {
        wraps = value
        AppHost.shared.settings.setValue(Self.wrapKey, value ? nil : "false")
    }

    func setText(_ color: Int?) {
        textColor = color
        AppHost.shared.settings.setValue(Self.textKey, color.map(Self.codeOf))
    }

    func setBack(_ color: Int?) {
        backColor = color
        AppHost.shared.settings.setValue(Self.backKey, color.map(Self.codeOf))
    }

    var text: Color { textColor.map { Color(uiColor: UIColor(argb: $0)) } ?? palette.fgDim }

    var background: Color { backColor.map { Color(uiColor: UIColor(argb: $0)) } ?? palette.bgSunken }

    var look: KernelLogLook { KernelLogLook(rules: rules, size: size, wraps: wraps, color: text, background: background) }

    /// "#F07672"
    static func codeOf(_ color: Int) -> String { "#" + hex(color & 0xFFFFFF, digits: 6) }
}

/// A color that the user is about to change.
private struct ColorChange: Identifiable {
    let id = UUID()
    let current: Int?
    let use: @MainActor (Int) -> Void
}

/// The settings for the look of the log.
struct KernelLogOptions: View {
    let style: KernelLogStyle
    @Binding var hidesPriority: Bool
    @State private var change: ColorChange?

    var body: some View {
        ColoredWords(style: style) { change = $0 }
        CardSection(t("Font size")) {
            ChipChoice(selected: Binding { style.size } set: { style.setSize($0) }, choices: KernelLog.fontSizes) { String($0) }
            SwitchRow(t("Wrap lines"), isOn: Binding { style.wraps } set: { style.setWraps($0) })
        }
        AppCard {
            SwitchRow(t("Hide priority numbers"), isOn: $hidesPriority, help: t("For example <118> at the start of a line"))
            ColorRow(label: t("Text color"), color: style.text) { change = ColorChange(current: style.textColor) { style.setText($0) } }
            ColorRow(label: t("Background"), color: style.background) { change = ColorChange(current: style.backColor) { style.setBack($0) } }
            if style.textColor != nil || style.backColor != nil {
                LinkButton(t("Use the colors of the theme"), icon: .rotateCcw) {
                    style.setText(nil)
                    style.setBack(nil)
                }
            }
        }
        .window($change) { ColorSheet(change: $0).themed }
    }
}

private struct ColoredWords: View {
    @Bindable var style: KernelLogStyle
    let onChange: (ColorChange) -> Void

    var body: some View {
        let word = style.word
        let known = KernelLog.knownWords.filter { $0.containsIgnoreCase(word.trim()) && !style.hasColor($0) }
        CardSection(t("Colored words")) {
            if !style.rules.rules.isEmpty {
                VStack(spacing: 0) {
                    ForEach(style.rules.rules, id: \.word) { rule in
                        WordRow(rule: rule, onRemove: { style.setRules(style.rules.minus(rule.word)) }) {
                            onChange(ColorChange(current: rule.color) { style.setRules(style.rules.plus(rule.word, $0)) })
                        }
                    }
                }
            }
            TextInput(t("Word, for example [KERNEL]"), text: $style.word, isCode: true) { if word.isNotBlank { IconAction(.plus, t("Add"), tint: palette.accentText) { add(word) } } }
            if !known.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 8) { ForEach(known, id: \.self) { name in Chip(name, isSelected: false) { add(name) } } } }
            }
            if style.rules.rules.count > 1 { LinkButton(t("Remove all"), icon: .trash) { style.setRules(LogRules()) } }
        }
    }

    private func add(_ name: String) {
        style.setRules(style.rules.plus(name, style.rules.nextColor))
        style.word = ""
    }
}

private struct WordRow: View {
    let rule: LogRule
    let onRemove: () -> Void
    let onColor: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onColor) {
                HStack(spacing: 12) {
                    Dot(color: Color(uiColor: UIColor(argb: rule.color)))
                    Text(rule.word).font(.callout.monospaced()).foregroundStyle(palette.fg).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(KernelLogStyle.codeOf(rule.color))
            .accessibilityHint(t("Choose the color"))
            IconAction(.x, t("Remove"), action: onRemove)
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}

private struct ColorRow: View {
    let label: String
    let color: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(label).font(.body).foregroundStyle(palette.fg).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                Dot(color: color)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint(t("Choose the color"))
    }
}

private struct Dot: View {
    let color: Color

    var body: some View { Circle().fill(color).strokeBorder(palette.lineStrong).frame(width: 26, height: 26) }
}

/// The colors that the user can choose with a tap, a field for every other one, and the color picker of iOS.
private struct ColorSheet: View {
    /// Bright ones for words, dark and pale ones for text and background.
    private static let colors: [Int] = LogRules.palette + [0x000000, 0x1B1F27, 0x0E2233, 0x10291C, 0x5B6472, 0xC9CFDA, 0xFFFFFF, 0xFBF3DC].map { $0 | opaque }
    private static let opaque = 0xFF00_0000

    let change: ColorChange
    @State private var code: String
    @Environment(\.dismiss) private var dismiss

    init(change: ColorChange) {
        self.change = change
        _code = State(initialValue: change.current.map(KernelLogStyle.codeOf) ?? "")
    }

    private var own: Int? { LogRules.colorOf("#" + code.trim().removePrefix("#")).map { $0 | Self.opaque } }

    var body: some View {
        SheetPage(title: t("Choose the color")) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 52), spacing: 4)], spacing: 4) {
                ForEach(Self.colors, id: \.self) { color in
                    let isSelected = color == change.current
                    Button { use(color) } label: {
                        Circle().fill(Color(uiColor: UIColor(argb: color))).strokeBorder(isSelected ? palette.accent : palette.lineStrong, lineWidth: isSelected ? 3 : 1).frame(width: 40, height: 40).frame(width: 52, height: 52).contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(KernelLogStyle.codeOf(color))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            TextInput("#RRGGBB", text: Binding { code } set: { code = String($0.prefix(9)) }, isCode: true) {
                ColorPicker("#RRGGBB", selection: Binding { Color(uiColor: UIColor(argb: own ?? change.current ?? Self.opaque)) } set: { code = KernelLogStyle.codeOf(UIColor($0).rgb) }, supportsOpacity: false).labelsHidden()
            }
            PrimaryButton(t("Use color"), icon: .check, enabled: own != nil, isWide: true) { if let own { use(own) } }
        }
    }

    private func use(_ color: Int) {
        change.use(color)
        dismiss()
    }
}
