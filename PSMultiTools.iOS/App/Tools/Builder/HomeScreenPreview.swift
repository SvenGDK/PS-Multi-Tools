import SwiftUI

/// How the home screen of the console shows a shortcut. It is dark in every theme, like on the console. A tap on the icon or the background changes the picture.
struct HomeScreenPreview: View {
    let form: ShortcutForm
    let icon: CGImage?
    let background: CGImage?
    let enabled: Bool
    /// The user wants another picture. The last value is true for the photo library and false for a file.
    let onPick: (ShortcutTool.Part, Bool) -> Void

    var body: some View {
        Color.black
            .aspectRatio(16 / 9, contentMode: .fit)
            // All sizes belong to a screen with 800 x 450. Its texts do not grow with the letters of the page.
            .overlay { GeometryReader { area in screen(area.size.width / 800) } }
            .clipShape(.rect(cornerRadius: Metrics.controlCorner))
            .overlay { RoundedRectangle(cornerRadius: Metrics.controlCorner).strokeBorder(palette.line) }
            .accessibilityElement(children: .contain)
    }

    private func screen(_ unit: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            picker(.background, t("Choose the background")) {
                ZStack {
                    Color.black
                    if let background { Image(decorative: background, scale: 1).resizable().scaledToFill() }
                    Color.black.opacity(0.28)
                }
                .frame(width: unit * 800, height: unit * 450)
                .clipped()
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: unit * 26) {
                    label(t(mark("area of the PS5 home screen", "Games")), unit * 19).opacity(form.isMedia ? 0.55 : 1)
                    label(t(mark("area of the PS5 home screen", "Media")), unit * 19).opacity(form.isMedia ? 1 : 0.55)
                    Spacer(minLength: 0)
                    TimelineView(.everyMinute) { label(Dates.time($0.date), unit * 19, .regular) }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                HStack(alignment: .top, spacing: unit * 14) {
                    picker(.icon, t("Choose the icon")) { iconPlate(unit) }
                    Group {
                        label(form.shownTitle, unit * 17, .regular).padding(.bottom, unit * 4).frame(height: unit * 118, alignment: .bottom)
                        ForEach([0.16, 0.11], id: \.self) { RoundedRectangle(cornerRadius: unit * 12).fill(.white.opacity($0)).frame(width: unit * 84, height: unit * 84) }
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
                .padding(.top, unit * 26)
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: unit * 16) {
                    label(form.shownTitle, unit * 33)
                    label(form.isMedia ? t("Launch") : t("Play Game"), unit * 16, .semibold, .black)
                        .padding(.horizontal, unit * 42)
                        .padding(.vertical, unit * 10)
                        .background(.white, in: .capsule)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .padding(.horizontal, unit * 44)
            .padding(.vertical, unit * 26)
            .frame(width: unit * 800, height: unit * 450, alignment: .topLeading)
        }
    }

    private func iconPlate(_ unit: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: unit * 15)
        return ZStack {
            Color.white.opacity(0.19)
            if let icon { Image(decorative: icon, scale: 1).resizable().scaledToFill() } else { IconView(.image, size: unit * 36).foregroundStyle(.white) }
        }
        .frame(width: unit * 118, height: unit * 118)
        .clipShape(shape)
        .overlay { shape.strokeBorder(.white, lineWidth: max(unit * 2, 1)) }
        .contentShape(shape)
    }

    private func label(_ text: String, _ size: CGFloat, _ weight: Font.Weight = .semibold, _ color: Color = .white) -> some View {
        Text(Texts.inOrder(text)).font(.system(size: size, weight: weight)).foregroundStyle(color).lineLimit(1)
    }

    /// Photos and screenshots are mostly in the photo library, pictures from a computer are files.
    @ViewBuilder
    private func picker(_ part: ShortcutTool.Part, _ name: String, @ViewBuilder _ content: () -> some View) -> some View {
        if enabled {
            Menu {
                EditorCommand(t("Photos"), .images) { onPick(part, true) }
                EditorCommand(t("Files"), .folder) { onPick(part, false) }
            } label: {
                content()
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .accessibilityLabel(name)
        } else {
            // A disabled menu would be pale.
            content()
        }
    }
}
