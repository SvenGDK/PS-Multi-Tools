import SwiftUI

/// Distances and sizes of all pages.
enum Metrics {
    /// Between the cards of a page.
    static let gap: CGFloat = 12
    /// To the edge of the screen.
    static let edge: CGFloat = 16
    static let corner: CGFloat = 18
    static let controlCorner: CGFloat = 14
    /// Pages have two columns from this width on.
    static let widePage: CGFloat = 640
    /// Longer lines are hard to read.
    static let column: CGFloat = 720
}

/// A card with a frame, like the ones of the desktop program.
struct AppCard<Content: View>: View {
    private let padding: EdgeInsets
    private let spacing: CGFloat
    private let content: Content

    init(padding: CGFloat = 16, spacing: CGFloat = 12, @ViewBuilder content: () -> Content) {
        self.init(insets: EdgeInsets(top: padding, leading: padding, bottom: padding, trailing: padding), spacing: spacing, content: content)
    }

    init(insets: EdgeInsets, spacing: CGFloat = 12, @ViewBuilder content: () -> Content) {
        padding = insets
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardFrame()
    }
}

extension View {
    /// The surface and border of a card.
    func cardFrame(_ corner: CGFloat = Metrics.corner) -> some View {
        background(palette.bgCard, in: .rect(cornerRadius: corner))
            .clipShape(.rect(cornerRadius: corner))
            .overlay { RoundedRectangle(cornerRadius: corner).strokeBorder(palette.line) }
    }
}

/// A card with a title and, if it helps, one sentence about its content.
struct CardSection<Content: View, Actions: View>: View {
    private let title: String
    private let help: String
    private let actions: Actions
    private let content: Content

    init(_ title: String, help: String = "", @ViewBuilder content: () -> Content, @ViewBuilder actions: () -> Actions = { EmptyView() }) {
        self.title = title
        self.help = help
        self.actions = actions()
        self.content = content()
    }

    var body: some View {
        AppCard {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Heading(title)
                    if !help.isEmpty { Hint(help) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                actions
            }
            content
        }
    }
}

struct Heading: View {
    private let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(Texts.inOrder(text)).font(.headline).foregroundStyle(palette.fg).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
    }
}

/// Text for explanations.
struct Hint: View {
    private let text: String
    private let maxLines: Int?

    init(_ text: String, maxLines: Int? = nil) {
        self.text = text
        self.maxLines = maxLines
    }

    var body: some View {
        Text(Texts.inOrder(text)).font(.footnote).foregroundStyle(palette.fgDim).lineLimit(maxLines).fixedSize(horizontal: false, vertical: true)
    }
}

struct ErrorText: View {
    private let text: String?

    init(_ text: String?) { self.text = text }

    var body: some View {
        if let text, !text.isEmpty { Text(Texts.inOrder(text)).font(.footnote).foregroundStyle(palette.bad).fixedSize(horizontal: false, vertical: true) }
    }
}

/// The look of the buttons with a surface.
private struct SurfaceButtonStyle: ButtonStyle {
    let isMain: Bool
    var isDangerous = false
    var isWide = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
            .foregroundStyle(!isEnabled ? palette.fgDisabled : isMain ? palette.fgOnAccent : isDangerous ? palette.bad : palette.fg)
            .padding(.horizontal, isMain ? 18 : 16)
            .padding(.vertical, 10)
            .frame(maxWidth: isWide ? .infinity : nil, minHeight: 46)
            .background(!isEnabled ? palette.bgSunken : isMain ? (configuration.isPressed ? palette.accentPressed : palette.accent) : configuration.isPressed ? palette.bgControlPressed : palette.bgControl, in: .rect(cornerRadius: Metrics.controlCorner))
            .overlay { if !isMain || !isEnabled { RoundedRectangle(cornerRadius: Metrics.controlCorner).strokeBorder(palette.lineStrong) } }
            .contentShape(.rect(cornerRadius: Metrics.controlCorner))
    }
}

private struct ButtonContent: View {
    let text: String
    let icon: AppIcon?

    var body: some View {
        HStack(spacing: 8) {
            if let icon { IconView(icon, size: 18) }
            Text(text).lineLimit(2)
        }
    }
}

/// The main action of a page.
struct PrimaryButton: View {
    private let text: String
    private let icon: AppIcon?
    private let enabled: Bool
    private let isWide: Bool
    private let action: () -> Void

    init(_ text: String, icon: AppIcon? = nil, enabled: Bool = true, isWide: Bool = false, action: @escaping () -> Void) {
        self.text = text
        self.icon = icon
        self.enabled = enabled
        self.isWide = isWide
        self.action = action
    }

    var body: some View {
        // Beside a longer text, the text goes into a second line before the button does.
        Button(action: action) { ButtonContent(text: text, icon: icon) }.buttonStyle(SurfaceButtonStyle(isMain: true, isWide: isWide)).disabled(!enabled).layoutPriority(isWide ? 0 : 1)
    }
}

struct SecondaryButton: View {
    private let text: String
    private let icon: AppIcon?
    private let enabled: Bool
    private let isDangerous: Bool
    private let isWide: Bool
    private let action: () -> Void

    init(_ text: String, icon: AppIcon? = nil, enabled: Bool = true, isDangerous: Bool = false, isWide: Bool = false, action: @escaping () -> Void) {
        self.text = text
        self.icon = icon
        self.enabled = enabled
        self.isDangerous = isDangerous
        self.isWide = isWide
        self.action = action
    }

    var body: some View {
        Button(action: action) { ButtonContent(text: text, icon: icon) }
            .buttonStyle(SurfaceButtonStyle(isMain: false, isDangerous: isDangerous, isWide: isWide))
            .disabled(!enabled)
            .layoutPriority(isWide ? 0 : 1)
    }
}

/// A button without frame for less important actions. Its text starts where the content around it starts.
struct LinkButton: View {
    private let text: String
    private let icon: AppIcon?
    private let enabled: Bool
    private let action: () -> Void

    init(_ text: String, icon: AppIcon? = nil, enabled: Bool = true, action: @escaping () -> Void) {
        self.text = text
        self.icon = icon
        self.enabled = enabled
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            ButtonContent(text: text, icon: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(enabled ? palette.accentText : palette.fgDisabled)
                .frame(minHeight: 40)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .disabled(!enabled)
    }
}

/// A button that only has an icon. The label is read by VoiceOver and shown while the user holds the button.
struct IconAction: View {
    private let icon: AppIcon
    private let label: String
    private let enabled: Bool
    private let tint: Color?
    private let action: () -> Void

    init(_ icon: AppIcon, _ label: String, enabled: Bool = true, tint: Color? = nil, action: @escaping () -> Void) {
        self.icon = icon
        self.label = label
        self.enabled = enabled
        self.tint = tint
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            IconView(icon, size: 21).foregroundStyle(enabled ? tint ?? palette.fgDim : palette.fgDisabled).frame(width: 44, height: 44).contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .disabled(!enabled)
        .accessibilityLabel(label)
        .help(label)
    }
}

/// A button for the bar at the top of a page.
struct BarAction: View {
    private let icon: AppIcon
    private let label: String
    private let action: () -> Void

    init(_ icon: AppIcon, _ label: String, action: @escaping () -> Void) {
        self.icon = icon
        self.label = label
        self.action = action
    }

    var body: some View { Button(action: action) { Image(icon: icon) }.accessibilityLabel(label) }
}

/// An icon on a colored plate.
struct IconPlate: View {
    private let icon: AppIcon
    private let color: Color
    private let background: Color
    private let size: CGFloat

    init(_ icon: AppIcon, _ color: Color, _ background: Color, size: CGFloat = 40) {
        self.icon = icon
        self.color = color
        self.background = background
        self.size = size
    }

    var body: some View {
        IconView(icon, size: size * 0.52).foregroundStyle(color).frame(minWidth: size, minHeight: size).background(background, in: .rect(cornerRadius: size * 0.28))
    }
}

/// A row of a list with an icon, a title and more information.
struct ListRow<Leading: View, Trailing: View>: View {
    private let title: String
    private let text: String
    private let maxTextLines: Int?
    private let enabled: Bool
    private let leading: Leading
    private let trailing: Trailing
    private let action: (() -> Void)?

    init(_ title: String, text: String = "", maxTextLines: Int? = 2, enabled: Bool = true, @ViewBuilder leading: () -> Leading = { EmptyView() }, @ViewBuilder trailing: () -> Trailing = { EmptyView() }, action: (() -> Void)? = nil) {
        self.title = title
        self.text = text
        self.maxTextLines = maxTextLines
        self.enabled = enabled
        self.leading = leading()
        self.trailing = trailing()
        self.action = action
    }

    var body: some View {
        if let action { Button(action: action) { row }.buttonStyle(RowButtonStyle()).disabled(!enabled) } else { row }
    }

    private var row: some View {
        HStack(spacing: 14) {
            leading
            VStack(alignment: .leading, spacing: 2) {
                Text(Texts.inOrder(title)).font(.body).foregroundStyle(enabled ? palette.fg : palette.fgDisabled).lineLimit(2)
                if !text.isEmpty { Hint(text, maxLines: maxTextLines) }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 56)
        .contentShape(.rect)
    }
}

/// Rows and tiles get a little darker while the user touches them.
struct RowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.background(configuration.isPressed ? palette.bgControl : .clear) }
}

/// Says what an empty page or list is for and what to do next.
struct EmptyState<Action: View>: View {
    private let icon: AppIcon
    private let title: String
    private let text: String
    private let action: Action

    init(_ icon: AppIcon, _ title: String, _ text: String = "", @ViewBuilder action: () -> Action = { EmptyView() }) {
        self.icon = icon
        self.title = title
        self.text = text
        self.action = action()
    }

    var body: some View {
        VStack(spacing: 10) {
            IconPlate(icon, palette.accentText, palette.accentSoft, size: 56)
            Text(title).font(.headline).foregroundStyle(palette.fg)
            if !text.isEmpty { Text(text).font(.subheadline).foregroundStyle(palette.fgDim) }
            action
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 28)
        .padding(.vertical, 36)
        .frame(maxWidth: .infinity)
    }
}

/// A colored line with an icon: a hint, a warning or an error that stays on the page.
struct Notice<Content: View>: View {
    private let text: String
    private let icon: AppIcon
    private let color: Color
    private let background: Color
    private let content: Content

    init(_ text: String, _ icon: AppIcon, _ color: Color, _ background: Color, @ViewBuilder content: () -> Content = { EmptyView() }) {
        self.text = text
        self.icon = icon
        self.color = color
        self.background = background
        self.content = content()
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            IconView(icon, size: 20).foregroundStyle(color)
            VStack(alignment: .leading, spacing: 6) {
                Text(Texts.inOrder(text)).font(.subheadline).foregroundStyle(palette.fg).fixedSize(horizontal: false, vertical: true)
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(background, in: .rect(cornerRadius: Metrics.controlCorner))
    }
}

/// Places its views side by side and goes on in the next line when there is no room.
struct FlowRow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let lines = arrange(subviews, proposal.width ?? .infinity)
        return CGSize(width: proposal.width ?? lines.map(\.width).max() ?? 0, height: lines.last.map { $0.y + $0.height } ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for line in arrange(subviews, bounds.width) {
            var x = bounds.minX
            for (index, size) in line.items {
                subviews[index].place(at: CGPoint(x: x, y: bounds.minY + line.y + (line.height - size.height) / 2), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
        }
    }

    private struct Line {
        var items: [(Int, CGSize)] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
        var y: CGFloat = 0
    }

    private func arrange(_ subviews: Subviews, _ width: CGFloat) -> [Line] {
        var lines: [Line] = []
        var line = Line()
        for (i, view) in subviews.enumerated() {
            var size = view.sizeThatFits(.unspecified)
            if size.width > width { size = view.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
            if !line.items.isEmpty && line.width + spacing + size.width > width {
                lines.append(line)
                line = Line(y: line.y + line.height + spacing)
            }
            line.width += (line.items.isEmpty ? 0 : spacing) + size.width
            line.height = max(line.height, size.height)
            line.items.append((i, size))
        }
        if !line.items.isEmpty { lines.append(line) }
        return lines
    }
}
