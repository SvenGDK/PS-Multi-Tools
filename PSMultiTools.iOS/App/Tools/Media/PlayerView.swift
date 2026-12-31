import SwiftUI

private struct OwnPaletteKey: EnvironmentKey { static let defaultValue: Palette? = nil }

extension EnvironmentValues {
    /// Colors for a part of the app that does not follow the theme, such as the viewer. Nil for the colors of the theme.
    var ownPalette: Palette? {
        get { self[OwnPaletteKey.self] }
        set { self[OwnPaletteKey.self] = newValue }
    }
}

private extension AppIcon {
    static let skipBack = AppIcon("SkipBack", "M19 20 9 12l10-8v16ZM5 19V5")
    static let skipForward = AppIcon("SkipForward", "M5 4l10 8-10 8V4ZM19 5v14")
}

/// The sound that is open, with its picture, its place and all buttons.
struct PlayerCard: View {
    let player: Player
    /// Nil at the beginning of the list.
    var onPrevious: (() -> Void)?
    /// Nil at the end of the list.
    var onNext: (() -> Void)?
    var hasList = false
    var onRepeat: (Bool) -> Void = { _ in }

    var body: some View {
        if let item = player.item {
            AppCard {
                HStack(spacing: 12) {
                    IconPlate(.fileMusic, palette.accentText, palette.accentSoft, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Texts.inOrder(item.name)).font(.headline).foregroundStyle(palette.fg).lineLimit(2)
                        if let info = player.info { Hint(info.description, maxLines: 3) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityElement(children: .combine)
                if let error = player.error { Notice(error, .circleExclamationPoint, palette.bad, palette.badSoft) }
                Timeline(player: player, height: player.wave == nil ? 32 : 56)
                PlayerButtons(player: player, onPrevious: onPrevious, onNext: onNext, hasList: hasList, onRepeat: onRepeat)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("player")
        }
    }
}

/// The most important controls in one line, for a bar below a list.
struct SmallPlayer: View {
    let player: Player
    /// Nil at the end of the list.
    var onNext: (() -> Void)?
    /// Leads to the large player.
    let onOpen: () -> Void

    var body: some View {
        if let item = player.item {
            HStack(spacing: 10) {
                PlayButton(player: player, size: 44)
                Button(action: onOpen) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(Texts.inOrder(item.name)).font(.subheadline.weight(.medium)).foregroundStyle(palette.fg).lineLimit(1).truncationMode(.middle)
                        SmallClock(player: player)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                IconAction(.skipForward, t("Next file"), enabled: onNext != nil, tint: palette.fg) { onNext?() }
            }
        }
    }
}

/// Only this text changes all the time.
private struct SmallClock: View {
    let player: Player

    var body: some View {
        let duration = player.duration
        Text(player.error ?? "\(clockText(player.position, duration)) / \(clockText(duration, duration))").font(.caption).monospacedDigit().foregroundStyle(player.error == nil ? palette.fgDim : palette.bad).lineLimit(1)
    }
}

/// Repeat, previous, play and next. The order is the same for all languages, like on every other player.
struct PlayerButtons: View {
    let player: Player
    var onPrevious: (() -> Void)?
    var onNext: (() -> Void)?
    var hasList = false
    var onRepeat: (Bool) -> Void = { _ in }
    @Environment(\.ownPalette) private var own

    var body: some View {
        let colors = own ?? palette
        HStack(spacing: 10) {
            RepeatButton(player: player, onRepeat: onRepeat)
            if hasList { IconAction(.skipBack, t("Previous file"), enabled: onPrevious != nil, tint: colors.fg) { onPrevious?() } }
            PlayButton(player: player)
            if hasList { IconAction(.skipForward, t("Next file"), enabled: onNext != nil, tint: colors.fg) { onNext?() } }
            // Keeps the play button in the middle.
            Color.clear.frame(width: 44, height: 44)
        }
        .frame(maxWidth: .infinity)
        .environment(\.layoutDirection, .leftToRight)
    }
}

struct PlayButton: View {
    let player: Player
    var size: CGFloat = 60
    @Environment(\.ownPalette) private var own

    var body: some View {
        let colors = own ?? palette
        Button { player.toggle() } label: {
            IconView(player.isPlaying ? .pause : .play, size: size * 0.42).foregroundStyle(colors.fgOnAccent).frame(width: size, height: size).background(colors.accent, in: .circle).contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(player.isPlaying ? t("Pause") : t("Play"))
        .accessibilityIdentifier("play")
    }
}

struct RepeatButton: View {
    let player: Player
    var onRepeat: (Bool) -> Void = { _ in }
    @Environment(\.ownPalette) private var own

    var body: some View {
        let colors = own ?? palette
        let isOn = player.repeats
        Button {
            player.repeat(!isOn)
            onRepeat(!isOn)
        } label: {
            IconView(.repeat, size: 20).foregroundStyle(isOn ? colors.fgOnAccent : colors.fgDim).frame(width: 38, height: 38).background(isOn ? colors.accent : .clear, in: .circle).frame(width: 44, height: 44).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(t("Repeat"))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The place in the sound. A tap or a finger that moves changes it. Time runs from left to right in every language.
struct Timeline: View {
    let player: Player
    let height: CGFloat
    /// While the finger moves, the bar follows it and not the sound. This is a part of the whole length from 0 to 1.
    @State private var moved: Double?
    @Environment(\.ownPalette) private var own

    var body: some View {
        let colors = own ?? palette
        let duration = player.duration
        let position = moved.map { Int($0 * Double(duration)) } ?? player.position
        let text = clockText(position, duration)
        VStack(spacing: 3) {
            TimelineTrack(player: player, place: duration > 0 ? min(1, Double(position) / Double(duration)) : 0, colors: colors)
                .frame(height: height)
                .overlay {
                    if duration > 0 {
                        SlideArea { place in
                            moved = place
                            player.isHeld = true
                        } onEnd: { place in
                            if let place { player.seek(Int(place * Double(duration))) }
                            moved = nil
                            player.isHeld = false
                        }
                        // A finger needs more room than a thin line has.
                        .padding(.vertical, min(0, (height - 48) / 2))
                    }
                }
            HStack {
                Text(text)
                Spacer()
                if duration > 0 { Text(clockText(duration, duration)) }
            }
            .font(.caption.weight(.medium))
            .monospacedDigit()
            .foregroundStyle(colors.fgDim)
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(t("Position"))
        .accessibilityValue(duration > 0 ? "\(text) / \(clockText(duration, duration))" : text)
        .accessibilityAdjustableAction { direction in
            let step = min(5000, max(500, duration / 20))
            player.seek(position + (direction == .increment ? step : -step))
        }
    }
}

/// The loudness of the sound as bars, or a line when it is not known. The repeated part has its own background.
private struct TimelineTrack: View {
    private static let bar: CGFloat = 3
    private static let step: CGFloat = 5
    let player: Player
    let place: Double
    let colors: Palette

    var body: some View {
        let wave = player.wave, isKnown = player.duration > 0
        let played = colors.accent, rest = colors.isDark ? colors.fgDisabled : colors.lineStrong
        let loop = shownLoop
        Canvas { context, size in
            let x = place * size.width
            if let loop {
                let area = CGRect(x: size.width * loop.lowerBound, y: 0, width: max(2, size.width * (loop.upperBound - loop.lowerBound)), height: size.height)
                context.fill(Path(roundedRect: area, cornerRadius: 4), with: .color(played.opacity(0.16)))
            }
            if let wave { Self.draw(wave, context, size, x, played, rest) } else {
                let line = CGRect(x: 0, y: size.height / 2 - 2, width: size.width, height: 4)
                context.fill(Path(roundedRect: line, cornerRadius: 2), with: .color(rest))
                context.fill(Path(roundedRect: CGRect(x: 0, y: line.minY, width: x, height: 4), cornerRadius: 2), with: .color(played))
            }
            let thumb = CGRect(x: min(max(x - 2, 0), size.width - 4), y: 0, width: 4, height: size.height)
            context.fill(Path(roundedRect: thumb, cornerRadius: 2), with: .color(isKnown ? played : rest))
        }
    }

    /// The repeated part from 0 to 1.
    private var shownLoop: ClosedRange<Double>? {
        guard player.repeats, let info = player.info, let loop = info.loop, loop.first >= 0, loop.first <= loop.last, loop.last < info.samples else { return nil }
        return Double(loop.first) / Double(info.samples)...Double(loop.last + 1) / Double(info.samples)
    }

    private static func draw(_ wave: [Float], _ context: GraphicsContext, _ size: CGSize, _ place: CGFloat, _ played: Color, _ rest: Color) {
        let count = min(max(Int(size.width / step), 1), wave.count)
        let step = size.width / CGFloat(count)
        var before = Path(), after = Path()
        for i in 0..<count {
            // Narrow pages have fewer bars than values. The loudest one counts.
            let value = wave[i * wave.count / count..<max((i + 1) * wave.count / count, i * wave.count / count + 1)].max() ?? 0
            let length = max(bar, CGFloat(value) * (size.height - 8)), x = CGFloat(i) * step + (step - bar) / 2
            let area = CGRect(x: x, y: (size.height - length) / 2, width: bar, height: length)
            if x + bar / 2 <= place { before.addRoundedRect(in: area, cornerSize: CGSize(width: bar / 2, height: bar / 2)) } else { after.addRoundedRect(in: area, cornerSize: CGSize(width: bar / 2, height: bar / 2)) }
        }
        context.fill(before, with: .color(played))
        context.fill(after, with: .color(rest))
    }
}

/// Follows a finger that moves sideways, and takes taps. Everything that scrolls or turns pages around it has to wait until it is clear that the finger does
/// something else.
private struct SlideArea: UIViewRepresentable {
    /// Gets the place from 0 to 1.
    let onMove: (Double) -> Void
    /// Gets nil when iOS has interrupted the movement.
    let onEnd: (Double?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pan))
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        view.addGestureRecognizer(pan)
        view.addGestureRecognizer(UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap)))
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { context.coordinator.parent = self }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: SlideArea

        init(_ parent: SlideArea) { self.parent = parent }

        private func placeOf(_ gesture: UIGestureRecognizer) -> Double {
            guard let view = gesture.view, view.bounds.width > 0 else { return 0 }
            return min(max(gesture.location(in: view).x / view.bounds.width, 0), 1)
        }

        @objc
        func pan(_ gesture: UIPanGestureRecognizer) {
            switch gesture.state {
            case .began, .changed: parent.onMove(placeOf(gesture))
            case .ended: parent.onEnd(placeOf(gesture))
            default: parent.onEnd(nil)
            }
        }

        @objc
        func tap(_ gesture: UITapGestureRecognizer) { parent.onEnd(placeOf(gesture)) }

        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let pan = gesture as? UIPanGestureRecognizer else { return true }
            let speed = pan.velocity(in: pan.view)
            return abs(speed.x) > abs(speed.y)
        }

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool { other is UIPanGestureRecognizer }
    }
}
