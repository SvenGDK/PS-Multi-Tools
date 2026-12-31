import SwiftUI

/// A tile for the main actions of the start page.
struct ActionTile: View {
    let title: String
    let text: String
    let icon: AppIcon
    let group: ToolGroup
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                IconPlate(icon, palette.tint(group), palette.tintSoft(group), size: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline).foregroundStyle(palette.fg).lineLimit(2)
                    Hint(text, maxLines: 4)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(RowButtonStyle())
        .cardFrame()
    }
}

/// The picture of a console on the colored plate of the theme.
struct ConsolePlate: View {
    let console: ConsoleInfo
    let size: CGFloat

    var body: some View { ConsoleImage(console: console).padding(size * 0.12).frame(width: size, height: size).background(palette.plate, in: .rect(cornerRadius: size * 0.24)) }
}

struct ConsoleImage: View {
    let console: ConsoleInfo

    var body: some View {
        if let image = UIImage(contentsOfFile: AppFiles.url("consoles/\(console.picture).png").path) { Image(uiImage: image).resizable().interpolation(.high).scaledToFit().accessibilityHidden(true) }
    }
}

/// A console with its picture and what the app offers for it.
struct ConsoleTile: View {
    let console: ConsoleInfo
    let text: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                ConsoleImage(console: console).frame(height: 66).frame(maxWidth: .infinity).padding(.vertical, 13).background(palette.plate)
                VStack(alignment: .leading, spacing: 1) {
                    Text(console.name).font(.headline).foregroundStyle(palette.fg)
                    Hint(text, maxLines: 2)
                }
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(RowButtonStyle())
        .cardFrame()
    }
}

/// A tool with icon and name, and with more information where there is room.
struct ToolTile: View {
    let tool: ToolInfo
    var text: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                IconPlate(tool.icon, palette.tint(tool.group), palette.tintSoft(tool.group), size: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tool.name).font(.headline).foregroundStyle(palette.fg).lineLimit(2)
                    Hint(text ?? tool.summary, maxLines: 4)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 72, maxHeight: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(RowButtonStyle())
        .cardFrame()
    }
}

/// A title between the groups of a page.
struct GroupTitle<Trailing: View>: View {
    private let text: String
    private let trailing: Trailing

    init(_ text: String, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.text = text
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 8) {
            Heading(text).frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .frame(minHeight: 40)
        .padding(.top, 8)
    }
}

/// A row that can be tapped, inside a card with several rows.
struct CardRow: View {
    private let title: String
    private let text: String
    private let icon: AppIcon?
    private let trailing: AppIcon?
    private let inset: CGFloat
    private let action: () -> Void

    /// - Parameter inset: Space at both sides, 0 in a card that has this space already.
    init(_ title: String, _ text: String = "", _ icon: AppIcon?, trailing: AppIcon? = .chevronRight, inset: CGFloat = 16, action: @escaping () -> Void) {
        self.title = title
        self.text = text
        self.icon = icon
        self.trailing = trailing
        self.inset = inset
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                if let icon { IconView(icon, size: 22).foregroundStyle(palette.accentText) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(Texts.inOrder(title)).font(.body).foregroundStyle(palette.fg)
                    if !text.isEmpty { Hint(text) }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                if let trailing { IconView(trailing, size: 18).foregroundStyle(palette.fgMuted) }
            }
            .padding(.horizontal, inset)
            .padding(.vertical, 10)
            .frame(minHeight: 58)
            .contentShape(.rect)
        }
        .buttonStyle(RowButtonStyle())
    }
}
