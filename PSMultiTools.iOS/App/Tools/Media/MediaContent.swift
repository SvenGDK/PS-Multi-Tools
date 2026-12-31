import SwiftUI

/// One file in the space that there is.
struct MediaContent: View {
    let tool: MediaTool
    let item: MediaItem
    let isFullScreen: Bool
    /// False hides the controls of a video.
    let hasBars: Bool
    let onTap: () -> Void
    let onEnlarged: (Bool) -> Void

    var body: some View {
        let browser = tool.browser
        switch item.view {
        case .picture: PictureContent(browser: browser, item: item, isFullScreen: isFullScreen, onTap: onTap, onEnlarged: onEnlarged)
        case .video: VideoContent(browser: browser, item: item, isFullScreen: isFullScreen, hasBars: hasBars, onTap: onTap)
        case .sound: SoundContent(browser: browser, item: item).padding(.top, barHeight)
        case .font: FontContent(item: item).padding(.top, barHeight)
        case .text, .other: TextContent(item: item).padding(.top, barHeight)
        }
    }

    /// The bar of the viewer stands above the content.
    private var barHeight: CGFloat { isFullScreen ? 56 : 0 }
}

/// What a worker thread has read, or the reason why it could not.
private enum Loaded<T> {
    case value(T)
    case error(String)

    /// Only few files at a time, because large pictures need much memory.
    private static var readers: ReadQueue { contentReaders }

    /// Nil when the page has closed the file meanwhile.
    static func read(_ work: @escaping () throws -> T) async -> Loaded<T>? {
        let result = await readers.run { () -> Loaded<T> in do { return .value(try work()) } catch { return .error(describe(error)) } }
        return Task.isCancelled ? nil : result
    }
}

private let contentReaders = ReadQueue(2)

private struct Waiting: View {
    @Environment(\.ownPalette) private var own

    var body: some View { ProgressView().controlSize(.large).tint((own ?? palette).accentText) }
}

/// Why the app cannot show a file. Another app may know it.
private struct Failure: View {
    let reason: String
    let item: MediaItem
    @Environment(\.ownPalette) private var own

    var body: some View {
        let colors = own ?? palette
        VStack(spacing: 14) {
            IconView(item.view.icon, size: 40).foregroundStyle(colors.fgMuted)
            Text(Texts.inOrder(reason)).font(.subheadline).foregroundStyle(colors.fgDim).multilineTextAlignment(.center)
            if let file = item.file, !item.isTexture, !item.isAtrac9 { SecondaryButton(t("Open with"), icon: .externalLink) { FileActions.openWith(file) } }
        }
        .padding(24)
        .frame(maxWidth: 520)
    }
}

// MARK: Pictures

private struct PictureContent: View {
    /// Longest side of an enlarged picture in pixels.
    private static let enlarged = 4096
    let browser: MediaBrowser
    let item: MediaItem
    let isFullScreen: Bool
    let onTap: () -> Void
    let onEnlarged: (Bool) -> Void
    @State private var loaded: Loaded<ShownPicture>?
    @State private var area = CGSize.zero
    @State private var isLarge = false
    @Environment(\.displayScale) private var scale
    @Environment(\.ownPalette) private var own

    /// Only an enlarged picture needs the details that are too small for the screen.
    private var wanted: Int {
        let side = Int((max(area.width, area.height) * scale).rounded(.up))
        return isLarge && side > 0 ? max(side, Self.enlarged) : side
    }

    var body: some View {
        ZStack {
            // An enlarged picture has gestures of its own. Everything around it takes taps here.
            Color.clear.contentShape(.rect).onTapGesture(perform: onTap)
            if case let .value(picture) = loaded {
                shown(picture.image, PictureSize(width: picture.width, height: picture.height))
            } else if let small = browser.thumbnails.find(item) {
                shown(small, nil)
            } else if case let .error(reason) = loaded {
                Failure(reason: reason, item: item)
            } else {
                Waiting()
            }
        }
        .ignoresSafeArea(edges: isFullScreen ? .all : [])
        .onGeometryChange(for: CGSize.self) { $0.size } action: { area = $0 }
        .task(id: wanted) {
            let item = item, side = wanted
            if side == 0 { return }
            guard let next = await Loaded.read({ try item.picture(side) }) else { return }
            if case let .value(picture) = next { browser.setPictureSize(item, picture.sizeText) }
            // An enlarged picture that does not fit into the memory stays as it is.
            if case .error = next, case .value = loaded { return }
            loaded = next
        }
    }

    /// - Parameter size: The size of the file, nil for a small picture that is there until the real one is ready.
    @ViewBuilder
    private func shown(_ image: CGImage, _ size: PictureSize?) -> some View {
        let isKnown = size != nil || max(image.width, image.height) < 256
        let size = size ?? PictureSize(width: image.width, height: image.height)
        let ground = image.hasTransparency ? MediaColors.transparent : .clear
        if isFullScreen {
            ZoomArea(image: image, size: size, isKnown: isKnown, ground: UIColor(ground), name: item.name, isCurrent: browser.current === item, onTap: onTap) { isEnlarged, isLarge in
                if isEnlarged != nil { onEnlarged(isEnlarged == true) }
                if isLarge { self.isLarge = true }
            }
        } else {
            let factor = PictureScale.fitting(size, area, isKnown: isKnown)
            Image(decorative: image, scale: 1).resizable().interpolation(factor * Double(size.width) / Double(image.width) >= 2 ? .none : .medium)
                .frame(width: Double(size.width) * factor, height: Double(size.height) * factor)
                .background(ground)
                .allowsHitTesting(false)
        }
    }
}

private enum PictureScale {
    /// Points for one pixel of a picture that has to fit into an area. Small icons do not have to fill the screen.
    static func fitting(_ size: PictureSize, _ area: CGSize, isKnown: Bool) -> Double {
        let all = min(area.width / Double(size.width), area.height / Double(size.height))
        return max(0.0001, isKnown ? min(all, 3) : all)
    }
}

/// A picture that the user can enlarge with two fingers or a double tap, and move then.
private struct ZoomArea: UIViewRepresentable {
    let image: CGImage
    let size: PictureSize
    let isKnown: Bool
    let ground: UIColor
    let name: String
    let isCurrent: Bool
    let onTap: () -> Void
    /// Tells whether the picture is enlarged (nil without a change) and whether it needs more details.
    let onZoom: (Bool?, Bool) -> Void

    func makeUIView(context: Context) -> ZoomView { ZoomView() }

    func updateUIView(_ view: ZoomView, context: Context) {
        view.onTap = onTap
        view.onZoom = onZoom
        view.show(image, size, isKnown, ground, name)
        if !isCurrent { view.reset() }
    }
}

private final class ZoomView: UIScrollView, UIScrollViewDelegate {
    private static let tapScale: CGFloat = 3
    private let picture = UIImageView()
    private var size = PictureSize(width: 1, height: 1)
    private var isKnown = false
    private var shown: CGImage?
    private var fitted = CGSize.zero
    private var isEnlarged = false
    var onTap: () -> Void = {}
    var onZoom: (Bool?, Bool) -> Void = { _, _ in }

    init() {
        super.init(frame: .zero)
        delegate = self
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        decelerationRate = .fast
        picture.contentMode = .scaleToFill
        picture.isAccessibilityElement = true
        picture.accessibilityTraits = .image
        addSubview(picture)
        let twice = UITapGestureRecognizer(target: self, action: #selector(tapTwice))
        twice.numberOfTapsRequired = 2
        let once = UITapGestureRecognizer(target: self, action: #selector(tapOnce))
        once.require(toFail: twice)
        addGestureRecognizer(twice)
        addGestureRecognizer(once)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(_ image: CGImage, _ size: PictureSize, _ isKnown: Bool, _ ground: UIColor, _ name: String) {
        if image === shown { return }
        shown = image
        picture.image = UIImage(cgImage: image)
        picture.backgroundColor = ground
        picture.accessibilityLabel = name
        // More details of the same picture change nothing in its place.
        let isSame = self.size == size && self.isKnown == isKnown
        self.size = size
        self.isKnown = isKnown
        if isSame { sharpen() } else { fit() }
    }

    func reset() { if zoomScale != 1 { setZoomScale(1, animated: false) } }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.size != fitted { fit() }
    }

    /// Shows the whole picture in the middle of the screen, also after the user has turned or folded the device.
    private func fit() {
        fitted = bounds.size
        if bounds.width <= 0 || bounds.height <= 0 { return }
        reset()
        let factor = PictureScale.fitting(size, bounds.size, isKnown: isKnown)
        picture.frame = CGRect(x: 0, y: 0, width: Double(size.width) * factor, height: Double(size.height) * factor)
        contentSize = picture.frame.size
        // At the end, a pixel of the picture has at least six pixels of the screen.
        maximumZoomScale = max(4, 6 / (factor * traitCollection.displayScale))
        center()
        sharpen()
    }

    /// Keeps a picture in the middle in the direction in which it is smaller than the screen.
    private func center() { picture.center = CGPoint(x: max(bounds.width, contentSize.width) / 2, y: max(bounds.height, contentSize.height) / 2) }

    /// Single pixels stay sharp when they are large enough to see.
    private func sharpen() {
        guard let shown, picture.bounds.width > 0 else { return }
        let pixel = picture.bounds.width * zoomScale * traitCollection.displayScale / CGFloat(shown.width)
        picture.layer.magnificationFilter = pixel >= 4 ? .nearest : .linear
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { picture }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        center()
        sharpen()
        let isLarger = zoomScale > 1.01
        let hasChanged = isLarger != isEnlarged
        isEnlarged = isLarger
        let needsDetails = zoomScale > 1.2 && (shown.map { $0.width < size.width || $0.height < size.height } ?? false)
        if hasChanged || needsDetails { DispatchQueue.main.async { MainActor.assumeIsolated { self.onZoom(hasChanged ? isLarger : nil, needsDetails) } } }
    }

    @objc
    private func tapOnce() { onTap() }

    /// A double tap enlarges the place under the finger. The next one shows the whole picture again.
    @objc
    private func tapTwice(_ tap: UITapGestureRecognizer) {
        if zoomScale > 1 { return setZoomScale(1, animated: true) }
        let point = tap.location(in: picture), scale = min(Self.tapScale, maximumZoomScale)
        let part = CGSize(width: bounds.width / scale, height: bounds.height / scale)
        zoom(to: CGRect(x: point.x - part.width / 2, y: point.y - part.height / 2, width: part.width, height: part.height), animated: true)
    }
}

// MARK: Videos

private struct VideoContent: View {
    private static let posterSide = 1280
    let browser: MediaBrowser
    let item: MediaItem
    let isFullScreen: Bool
    let hasBars: Bool
    let onTap: () -> Void
    @State private var poster: CGImage?

    private var isOpen: Bool { browser.current === item && browser.player.item?.key == item.key }

    var body: some View {
        let player = browser.player
        let isOpen = isOpen
        let still = poster ?? browser.thumbnails.find(item)
        let size = (isOpen ? player.videoSize : nil) ?? still.map { CGSize(width: $0.width, height: $0.height) } ?? CGSize(width: 16, height: 9)
        ZStack {
            Color.black
            ZStack {
                if isOpen { VideoSurface(screen: player.screen) }
                if let still, !(isOpen && player.screen.hasPicture) { Image(decorative: still, scale: 1).resizable() }
            }
            .aspectRatio(size, contentMode: .fit)
        }
        .ignoresSafeArea(edges: isFullScreen ? .all : [])
        .contentShape(.rect)
        .onTapGesture(perform: onTap)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.name)
        .accessibilityHint(isFullScreen ? t("Show or hide the controls") : t("Full screen"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, onTap)
        .overlay { if isOpen, let problem = player.error ?? (player.isWithoutPicture ? t("This device cannot show the picture of this video.") : nil) { Failure(reason: problem, item: item) } }
        .overlay(alignment: .bottom) { if isOpen && player.error == nil && hasBars { VideoControls(player: player, isFullScreen: isFullScreen).transition(.opacity) } }
        .animation(.easeInOut(duration: 0.2), value: hasBars)
        // The area of a video is black in every theme.
        .environment(\.ownPalette, .graphite)
        .task(id: item.key) {
            let item = item
            if WebVideo.plays(item.name) {
                // The page that makes the pictures of these videos would slow down the one that plays.
                if !isOpen, let small = await browser.thumbnails.load(item) { poster = small }
                return
            }
            guard case let .value(picture) = await Loaded.read({ try item.picture(Self.posterSide) }) else { return }
            poster = picture.image
            browser.setPictureSize(item, picture.sizeText)
        }
        .onChange(of: isOpen ? player.videoSize : nil, initial: true) { _, size in if let size { browser.setPictureSize(item, t("{0} x {1} pixels", Int(size.width), Int(size.height))) } }
    }
}

private struct VideoControls: View {
    let player: Player
    let isFullScreen: Bool

    var body: some View {
        HStack(spacing: 12) {
            // Beside the list, the space bar belongs to the search.
            PlayButton(player: player, size: 48).keyboardShortcut(isFullScreen ? KeyboardShortcut(.space, modifiers: []) : nil)
            Timeline(player: player, height: 26)
            RepeatButton(player: player)
        }
        .environment(\.layoutDirection, .leftToRight)
        .padding(EdgeInsets(top: 22, leading: 12, bottom: 8, trailing: 6))
        .background { LinearGradient(colors: [.clear, .black.opacity(0.7), .black.opacity(0.8)], startPoint: .top, endPoint: .bottom).ignoresSafeArea(edges: isFullScreen ? [.bottom, .horizontal] : []) }
    }
}

// MARK: Sounds, fonts and texts

private struct SoundContent: View {
    let browser: MediaBrowser
    let item: MediaItem
    @State private var height: CGFloat = 0
    @Environment(\.ownPalette) private var own

    var body: some View {
        let colors = own ?? palette
        let player = browser.player
        // Phones that lie on their side have no room for the symbol.
        let isHigh = height >= 330
        ScrollView {
            VStack(spacing: 14) {
                if isHigh { IconPlate(.fileMusic, colors.accentText, colors.accentSoft, size: 96) }
                if browser.current === item, player.item?.key == item.key {
                    if let error = player.error {
                        Failure(reason: error, item: item)
                    } else {
                        if let info = player.info { Text(Texts.inOrder(info.description)).font(.footnote).foregroundStyle(colors.fgDim).multilineTextAlignment(.center) }
                        Timeline(player: player, height: player.wave == nil ? 32 : isHigh ? 72 : 48)
                        PlayerButtons(player: player)
                    }
                }
            }
            .frame(maxWidth: 520)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: height)
        }
        .scrollBounceBehavior(.basedOnSize)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
    }
}

/// Sample text in the font of a file.
private struct FontContent: View {
    let item: MediaItem
    @State private var loaded: Loaded<ShownFont>?
    @State private var width: CGFloat = 0
    @Environment(\.ownPalette) private var own

    var body: some View {
        let colors = own ?? palette
        ZStack {
            switch loaded {
            case let .value(font):
                let factor = width < 420 ? 0.38 : 0.55
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(font.name).font(.headline).foregroundStyle(colors.fg)
                        ForEach(FontSample.lines.indices, id: \.self) { i in
                            let line = FontSample.lines[i]
                            Text(verbatim: line.text).font(Font(CTFontCreateCopyWithAttributes(font.font, CGFloat(line.size) * factor, nil, nil))).foregroundStyle(colors.fg)
                        }
                    }
                    .environment(\.layoutDirection, .leftToRight)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                }
            case let .error(reason): Failure(reason: reason, item: item)
            case nil: Waiting()
            }
        }
        // The lower limit keeps the text from changing the width that it depends on.
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .task(id: item.key) {
            let item = item
            if let next = await Loaded.read({ try item.font() }) { loaded = next }
        }
    }
}

private struct TextContent: View {
    /// Files without line breaks would become one line that takes seconds to draw.
    private static let longestLine = 1000
    let item: MediaItem
    @State private var loaded: Loaded<(note: String, lines: [String])>?
    @Environment(\.ownPalette) private var own

    var body: some View {
        let colors = own ?? palette
        ZStack {
            switch loaded {
            case let .value(text) where !text.lines.isEmpty:
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) { ForEach(text.lines.indices, id: \.self) { CodeText(text.lines[$0], color: colors.fg) } }.padding(16)
                }
                .environment(\.layoutDirection, .leftToRight)
            case let .value(text): Failure(reason: text.note, item: item)
            case let .error(reason): Failure(reason: reason, item: item)
            case nil: Waiting()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: item.key) {
            let item = item
            let next = await Loaded.read {
                let text = item.text()
                return (note: text.note, lines: text.text.isBlank ? [] : text.text.lines().flatMap { $0.count <= Self.longestLine ? [$0] : $0.chunked(Self.longestLine) })
            }
            if let next { loaded = next }
        }
    }
}
