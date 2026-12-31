import SwiftUI

/// A card that shows its content after a tap on its title, for options that most people never need.
struct ExpandCard<Content: View>: View {
    private let title: String
    private let summary: String
    private let content: () -> Content
    @State private var isOpen: Bool

    /// - Parameter summary: What the content is set to. It is only shown while the card is closed.
    init(_ title: String, summary: String = "", isOpenAtFirst: Bool = false, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.summary = summary
        self.content = content
        _isOpen = State(initialValue: isOpenAtFirst)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(.snappy) { isOpen.toggle() } } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Heading(title)
                        if !isOpen && !summary.isEmpty { Hint(summary, maxLines: 2) }
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    IconView(.chevronDown, size: 20).foregroundStyle(palette.fgDim).rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .frame(minHeight: 56)
                .contentShape(.rect)
            }
            .buttonStyle(RowButtonStyle())
            .accessibilityHint(isOpen ? t("Close") : t("Open"))
            if isOpen { VStack(alignment: .leading, spacing: 12) { content() }.padding(EdgeInsets(top: 0, leading: 16, bottom: 16, trailing: 16)) }
        }
        .cardFrame()
    }
}

/// A card with rows that reach its edges. Put a ``RowDivider`` between them.
struct ListCard<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View { VStack(alignment: .leading, spacing: 0) { content }.frame(maxWidth: .infinity, alignment: .leading).cardFrame() }
}

struct RowDivider: View {
    var body: some View { Rectangle().fill(palette.line).frame(height: 1) }
}

/// A row of a list that can be ticked. The whole row reacts.
struct CheckRow<Leading: View, Trailing: View>: View {
    private let title: String
    private let text: String
    @Binding private var isOn: Bool
    private let enabled: Bool
    private let leading: Leading
    private let trailing: Trailing

    init(_ title: String, isOn: Binding<Bool>, text: String = "", enabled: Bool = true, @ViewBuilder leading: () -> Leading = { EmptyView() }, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.title = title
        self.text = text
        _isOn = isOn
        self.enabled = enabled
        self.leading = leading()
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 12) {
            Button { isOn.toggle() } label: {
                HStack(spacing: 12) {
                    CheckMark(isOn: isOn, enabled: enabled)
                    leading
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Texts.inOrder(title)).font(.body).foregroundStyle(enabled ? palette.fg : palette.fgDisabled).lineLimit(2)
                        if !text.isEmpty { Hint(text, maxLines: 3) }
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(!enabled)
            .accessibilityAddTraits(isOn ? .isSelected : [])
            trailing
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minHeight: 52)
    }
}

/// The box in front of a ``CheckRow``.
struct CheckMark: View {
    let isOn: Bool
    var enabled = true

    var body: some View {
        RoundedRectangle(cornerRadius: 7)
            .fill(isOn ? (enabled ? palette.accent : palette.bgControl) : .clear)
            .strokeBorder(isOn ? .clear : palette.lineStrong, lineWidth: 1.5)
            .frame(width: 24, height: 24)
            .overlay { if isOn { IconView(.check, size: 16).foregroundStyle(enabled ? palette.fgOnAccent : palette.fgDisabled) } }
    }
}

/// Tiles in rows. All tiles of one row have the same height.
struct TileGrid<Item, Tile: View>: View {
    private let items: [Item]
    private let columns: Int
    private let tile: (Item) -> Tile

    init(_ items: [Item], columns: Int, @ViewBuilder tile: @escaping (Item) -> Tile) {
        self.items = items
        self.columns = max(1, columns)
        self.tile = tile
    }

    var body: some View {
        VStack(spacing: Metrics.gap) {
            ForEach(Array(stride(from: 0, to: items.count, by: columns)), id: \.self) { start in
                HStack(alignment: .top, spacing: Metrics.gap) {
                    ForEach(start..<start + columns, id: \.self) { i in
                        if i < items.count { tile(items[i]).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top) } else { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
