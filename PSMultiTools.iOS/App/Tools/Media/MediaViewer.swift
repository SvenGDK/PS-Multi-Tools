import SwiftUI

/// What the viewer shows besides the files.
@MainActor @Observable
final class ViewerState {
    /// The files at the time when the viewer was opened.
    @ObservationIgnored let files: [MediaItem]
    /// False after a tap on a picture or video.
    var hasBars = true
    /// True while the user has enlarged the picture.
    var isEnlarged = false

    init(_ files: [MediaItem]) { self.files = files }

    /// Only pictures and videos can do without the bars. All others need them for the way back.
    func areBarsShown(_ item: MediaItem?, _ player: Player) -> Bool { hasBars || !(item?.view == .video || item?.view == .picture) || player.error != nil || player.isWithoutPicture }
}

/// Files on the whole screen. A swipe leads to the next one of the list, a swipe down closes the viewer. It is dark in every theme, so nothing distracts from the
/// pictures.
struct MediaViewer: View {
    private let tool: MediaTool
    private let onClose: () -> Void
    @State private var state: ViewerState
    /// The file on the screen. It stays there while the viewer closes.
    @State private var item: MediaItem?

    init(tool: MediaTool, onClose: @escaping () -> Void) {
        self.tool = tool
        self.onClose = onClose
        _state = State(initialValue: ViewerState(tool.browser.shown))
        _item = State(initialValue: tool.browser.current)
    }

    var body: some View {
        let player = tool.browser.player
        let isVideo = item?.view == .video
        let areShown = state.areBarsShown(item, player)
        let hidesSoon = isVideo && state.hasBars && player.isPlaying && !player.isHeld
        ZStack {
            Color.black
            ViewerPages(tool: tool, state: state, start: item, onClose: onClose)
        }
        .ignoresSafeArea()
        .overlay(alignment: .top) { if areShown, let item { ViewerBar(tool: tool, state: state, item: item, onClose: onClose).transition(.opacity) } }
        .overlay(alignment: .bottom) { JobMessage(tool: tool).padding(.bottom, isVideo && areShown ? 84 : 0) }
        // The short messages of the app would be hidden behind the viewer.
        .overlay(alignment: .bottom) { ToastView() }
        .animation(.easeInOut(duration: 0.2), value: areShown)
        .statusBarHidden(!areShown)
        .persistentSystemOverlays(areShown ? .automatic : .hidden)
        .environment(\.ownPalette, .graphite)
        .environment(\.layoutDirection, Texts.current.isRightToLeft ? .rightToLeft : .leftToRight)
        .environment(\.locale, Texts.current.locale)
        .tint(Palette.graphite.accentText)
        // The time and the battery stand on black, too.
        .preferredColorScheme(.dark)
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape, onClose)
        .accessibilityIdentifier("media-viewer")
        .onChange(of: tool.browser.current) {
            guard let current = tool.browser.current else { return }
            item = current
            state.isEnlarged = false
        }
        .onChange(of: isVideo && !player.isPlaying) { state.hasBars = true }
        .task(id: "\(hidesSoon) \(item?.key ?? "")") {
            if !hidesSoon { return }
            try? await Task.sleep(for: .seconds(3.5))
            // People who hear what is on the screen need the controls.
            if !Task.isCancelled && !UIAccessibility.isVoiceOverRunning && !UIAccessibility.isSwitchControlRunning { state.hasBars = false }
        }
    }
}

private struct ViewerBar: View {
    let tool: MediaTool
    let state: ViewerState
    let item: MediaItem
    let onClose: () -> Void

    var body: some View {
        let colors = Palette.graphite
        let place = state.files.count > 1 ? (state.files.firstIndex(of: item).map { "\($0 + 1) / \(state.files.count)" } ?? "") : ""
        HStack(spacing: 2) {
            IconAction(.x, t("Close"), tint: .white, action: onClose).keyboardShortcut(.cancelAction)
            VStack(alignment: .leading, spacing: 1) {
                Text(Texts.inOrder(item.name)).font(.headline).foregroundStyle(colors.fg).lineLimit(1).truncationMode(.middle)
                Text(Texts.inOrder(Texts.listOf([place, tool.browser.detailOf(item)]))).font(.caption).foregroundStyle(colors.fgDim).lineLimit(1).monospacedDigit()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            FileButtons(tool: tool, item: item, tint: .white)
        }
        .padding(.horizontal, 6)
        .padding(.top, 2)
        .padding(.bottom, 14)
        .background { LinearGradient(colors: [.black.opacity(0.8), .black.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom).ignoresSafeArea(edges: [.top, .horizontal]) }
    }
}

/// Share and save.
private struct FileButtons: View {
    let tool: MediaTool
    let item: MediaItem
    var tint: Color?

    var body: some View {
        let saves = tool.savesOf(item)
        IconAction(.share2, t(mark("button", "Share")), tint: tint) { tool.share([item]) }
        if saves.count == 1 {
            IconAction(.save, saves[0].label, tint: tint, action: saves[0].run)
        } else {
            Menu {
                ForEach(saves) { save in Button(action: save.run) { Label { Text(save.label) } icon: { Image(icon: .save) } } }
            } label: {
                IconView(.save, size: 21).foregroundStyle(tint ?? palette.fgDim).frame(width: 44, height: 44).contentShape(.rect)
            }
            .accessibilityLabel(t("Save"))
        }
    }
}

/// The open file beside the list.
struct MediaPane: View {
    let tool: MediaTool

    var body: some View {
        let browser = tool.browser
        VStack(spacing: 0) {
            if let item = browser.current {
                MediaContent(tool: tool, item: item, isFullScreen: false, hasBars: true, onTap: { browser.isFullScreen = true }, onEnlarged: { _ in })
                    .id(item.key)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(palette.bgSunken)
                VStack(alignment: .leading, spacing: 0) {
                    Text(Texts.inOrder(item.name)).font(.headline).foregroundStyle(palette.fg).lineLimit(1).truncationMode(.middle).padding(.trailing, 12)
                    HStack(spacing: 0) {
                        Hint(browser.detailOf(item), maxLines: 2).frame(maxWidth: .infinity, alignment: .leading)
                        FileButtons(tool: tool, item: item)
                        IconAction(.maximize, t("Full screen")) { browser.isFullScreen = true }
                    }
                }
                .padding(EdgeInsets(top: 10, leading: 16, bottom: 2, trailing: 4))
            } else {
                Hint(t("Choose a file from the list.")).multilineTextAlignment(.center).padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .cardFrame()
    }
}

/// Progress and result of a job in front of the files, for places where the cards of the page are not visible.
struct JobMessage: View {
    let tool: Tool
    /// A result that the page had already at the beginning, or that the user has closed.
    @State private var hidden: UUID?
    @State private var isReady = false

    var body: some View {
        let job = tool.job.flatMap { $0.isActive ? $0 : nil }
        let result = tool.result.flatMap { $0.id == hidden || $0.message.isEmpty ? nil : $0 }
        ZStack {
            if isReady && (job != nil || result != nil) {
                AppCard(insets: EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 8), spacing: 6) {
                    HStack(spacing: 8) {
                        Text(Texts.inOrder(job?.title ?? result?.message ?? "")).font(.subheadline).foregroundStyle(palette.fg).lineLimit(4).padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading)
                        if let job {
                            LinkButton(t("Cancel"), enabled: !job.isStopping) { tool.cancel() }.padding(.trailing, 8)
                        } else if let result {
                            if let file = result.files.first { LinkButton(t("Open folder")) { FileActions.showFolder(file) } }
                            IconAction(.x, t("Close")) { hidden = result.id }
                        }
                    }
                    if let job { JobBar(fraction: job.progress.fraction).padding(.trailing, 8).padding(.bottom, 6) }
                }
                // The card itself lets the page shine through in some themes.
                .background(palette.solid, in: .rect(cornerRadius: Metrics.corner))
                .shadow(color: .black.opacity(0.35), radius: 12, y: 4)
                .frame(maxWidth: 560)
                .padding(12)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: job?.id)
        .animation(.snappy, value: result?.id)
        .onAppear {
            // What the page shows from the start is no news.
            if tool.job?.isActive != true { hidden = tool.result?.id }
            isReady = true
        }
        .task(id: result?.id) {
            guard let result, isReady else { return }
            UIAccessibility.post(notification: .announcement, argument: result.message)
            if result.state != .good { return }
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { hidden = result.id }
        }
    }
}

/// The files side by side. iOS turns the pages, and only the visible one and its neighbors exist.
private struct ViewerPages: UIViewControllerRepresentable {
    let tool: MediaTool
    let state: ViewerState
    let start: MediaItem?
    let onClose: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let pages = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .horizontal, options: [.interPageSpacing: 24])
        let coordinator = context.coordinator
        pages.dataSource = coordinator
        pages.delegate = coordinator
        pages.view.backgroundColor = .clear
        // The coordinator itself knows the direction of the language.
        pages.view.semanticContentAttribute = .forceLeftToRight
        if let start, let page = coordinator.page(start) { pages.setViewControllers([page], direction: .forward, animated: false) }
        let pan = UIPanGestureRecognizer(target: coordinator, action: #selector(Coordinator.swipeDown))
        pan.maximumNumberOfTouches = 1
        pan.delegate = coordinator
        pages.view.addGestureRecognizer(pan)
        return pages
    }

    func updateUIViewController(_ pages: UIPageViewController, context: Context) { context.coordinator.parent = self }

    @MainActor
    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate, UIGestureRecognizerDelegate {
        /// The viewer closes when the finger has moved so far.
        private static let farEnough: CGFloat = 110

        var parent: ViewerPages

        init(_ parent: ViewerPages) { self.parent = parent }

        func page(_ item: MediaItem) -> ViewerPage? { ViewerPage(item, AnyView(ViewerContent(tool: parent.tool, state: parent.state, item: item))) }

        private func neighbor(_ page: UIViewController, _ step: Int) -> UIViewController? {
            let files = parent.state.files
            guard let item = (page as? ViewerPage)?.item, let index = files.firstIndex(of: item) else { return nil }
            // In languages that run from right to left, the next file is on the left.
            return files.at(index + (Texts.current.isRightToLeft ? -step : step)).flatMap { self.page($0) }
        }

        func pageViewController(_ pages: UIPageViewController, viewControllerBefore page: UIViewController) -> UIViewController? { neighbor(page, -1) }

        func pageViewController(_ pages: UIPageViewController, viewControllerAfter page: UIViewController) -> UIViewController? { neighbor(page, 1) }

        func pageViewController(_ pages: UIPageViewController, didFinishAnimating finished: Bool, previousViewControllers: [UIViewController], transitionCompleted: Bool) {
            if transitionCompleted, let page = pages.viewControllers?.first as? ViewerPage { parent.tool.browser.move(page.item) }
        }

        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let pan = gesture as? UIPanGestureRecognizer, let kind = parent.tool.browser.current?.view else { return false }
            let speed = pan.velocity(in: pan.view)
            // Texts and fonts scroll with this movement, and an enlarged picture moves.
            return (kind == .picture || kind == .video || kind == .sound) && !parent.state.isEnlarged && speed.y > 0 && speed.y > abs(speed.x) * 2
        }

        @objc
        func swipeDown(_ pan: UIPanGestureRecognizer) {
            guard let view = pan.view else { return }
            let way = max(0, pan.translation(in: view.superview).y)
            switch pan.state {
            case .changed: view.transform = CGAffineTransform(translationX: 0, y: way).scaledBy(x: 1 - way / 3000, y: 1 - way / 3000)
            case .ended where way > Self.farEnough || pan.velocity(in: view.superview).y > 900: parent.onClose()
            case .ended, .cancelled, .failed: UIView.animate(withDuration: 0.25, delay: 0, options: .curveEaseOut) { view.transform = .identity }
            default: break
            }
        }
    }
}

/// One page of the viewer.
private final class ViewerPage: UIHostingController<AnyView> {
    let item: MediaItem

    init(_ item: MediaItem, _ content: AnyView) {
        self.item = item
        super.init(rootView: content)
        view.backgroundColor = .clear
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
}

/// The content of a page with the colors and the direction of the viewer. Pages of iOS do not take them over from the view around them.
private struct ViewerContent: View {
    let tool: MediaTool
    let state: ViewerState
    let item: MediaItem

    var body: some View {
        MediaContent(tool: tool, item: item, isFullScreen: true, hasBars: state.areBarsShown(item, tool.browser.player), onTap: { state.hasBars.toggle() }, onEnlarged: { if tool.browser.current === item { state.isEnlarged = $0 } })
            .environment(\.ownPalette, .graphite)
            .environment(\.colorScheme, .dark)
            .environment(\.layoutDirection, Texts.current.isRightToLeft ? .rightToLeft : .leftToRight)
            .environment(\.locale, Texts.current.locale)
            .tint(Palette.graphite.accentText)
    }
}
