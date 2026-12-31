import SwiftUI

/// A picture of a package or console.
final class PackagePicture: Identifiable, @unchecked Sendable {
    /// The name with its folders.
    let name: String
    /// Size of the file in bytes.
    let size: Int
    /// Gives the data as PNG or JPG, or nil for an unreadable picture. Runs on a worker thread.
    let read: () throws -> [UInt8]?

    init(name: String, size: Int, read: @escaping () throws -> [UInt8]?) {
        self.name = name
        self.size = size
        self.read = read
    }

    var shortName: String { name.substringAfterLast("/") }
}

/// The picture itself, or the reason why there is nothing to show.
enum LoadedPicture {
    case loading
    case unreadable
    /// The size is the one of the file, the image can be smaller.
    case ready(CGImage, PictureSize)

    /// Reads a picture and decodes it only as large as the page needs it.
    /// - Parameter size: Pixels of the longer side.
    static func load(_ picture: PackagePicture, _ size: Int) async -> LoadedPicture {
        await inBackground {
            // The page may have closed the package meanwhile.
            guard let data = try? picture.read(), let image = Bitmaps.decode(data, size), let real = try? Pictures.sizeOf(data) else { return .unreadable }
            return .ready(image, real)
        }
    }
}

extension View {
    /// Shows a picture on the whole screen as long as the index is not nil.
    /// - Parameters:
    ///   - message: What the last action has done. It stands at the lower end for a few seconds, because the viewer covers the messages of the page.
    ///   - onSave: Saves the picture on the screen.
    ///   - onShare: Hands the picture on the screen over to another app.
    func pictureViewer(
        _ pictures: [PackagePicture], index: Binding<Int?>, message: Binding<String> = .constant(""), onSave: @escaping (PackagePicture) -> Void, onShare: @escaping (PackagePicture) -> Void
    ) -> some View {
        // Only the viewer closes itself. iOS tells its end after the animation, and the user can have opened the next picture by then.
        cover(isPresented: Binding { index.wrappedValue != nil } set: { _ in }) {
            PictureViewer(pictures: pictures, index: Binding { index.wrappedValue ?? 0 } set: { index.wrappedValue = $0 }, message: message, onSave: onSave, onShare: onShare) { index.wrappedValue = nil }
        }
    }
}

/// Shows pictures on the whole screen. Two fingers or a double tap enlarge them, a swipe leads to the next one. The function `pictureViewer` puts it above a page.
struct PictureViewer: View {
    let pictures: [PackagePicture]
    @Binding var index: Int
    @Binding var message: String
    let onSave: (PackagePicture) -> Void
    let onShare: (PackagePicture) -> Void
    let onClose: () -> Void

    var body: some View {
        ZStack {
            Color.black
            if !pictures.isEmpty { PicturePages(pictures: pictures, index: $index) }
        }
        .ignoresSafeArea()
        .overlay(alignment: .top) { bar }
        .overlay(alignment: .bottom) {
            if !message.isEmpty {
                Text(Texts.inOrder(message))
                    .font(.subheadline)
                    .foregroundStyle(palette.fg)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(palette.bgPopup, in: .rect(cornerRadius: Metrics.controlCorner))
                    .padding(16)
                    .transition(.opacity)
            }
        }
        .animation(.snappy, value: message)
        .task(id: message) {
            if message.isEmpty { return }
            UIAccessibility.post(notification: .announcement, argument: message)
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { message = "" }
        }
        .onDisappear { message = "" }
        .accessibilityAction(.escape, onClose)
        // The time and the battery stand on black, too.
        .preferredColorScheme(.dark)
    }

    private var bar: some View {
        let shown = pictures.at(index)
        return HStack(spacing: 4) {
            IconAction(.x, t("Close"), tint: .white, action: onClose).keyboardShortcut(.cancelAction)
            VStack(alignment: .leading, spacing: 0) {
                Text(shown?.shortName ?? "").font(.headline).lineLimit(1)
                if pictures.count > 1 { Text("\(index + 1) / \(pictures.count)").font(.caption).monospacedDigit().opacity(0.8) }
            }
            .foregroundStyle(.white)
            .environment(\.layoutDirection, .leftToRight)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            IconAction(.save, t("Save picture"), tint: .white) { if let shown { onSave(shown) } }
            IconAction(.share2, t(mark("button", "Share")), tint: .white) { if let shown { onShare(shown) } }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(.black.opacity(0.6))
    }
}

/// The pictures side by side. iOS turns the pages.
private struct PicturePages: UIViewControllerRepresentable {
    let pictures: [PackagePicture]
    @Binding var index: Int

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let pages = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .horizontal, options: [.interPageSpacing: 24])
        pages.dataSource = context.coordinator
        pages.delegate = context.coordinator
        pages.view.backgroundColor = .clear
        if let page = context.coordinator.page(index) { pages.setViewControllers([page], direction: .forward, animated: false) }
        return pages
    }

    func updateUIViewController(_ pages: UIPageViewController, context: Context) {
        context.coordinator.parent = self
        guard (pages.viewControllers?.first as? PicturePage)?.index != index, !context.coordinator.isTurning, let page = context.coordinator.page(index) else { return }
        pages.setViewControllers([page], direction: .forward, animated: false)
    }

    @MainActor
    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
        var parent: PicturePages
        /// The user is just turning the page.
        private(set) var isTurning = false

        init(_ parent: PicturePages) { self.parent = parent }

        func page(_ index: Int) -> PicturePage? { parent.pictures.at(index).map { PicturePage(index, $0) } }

        func pageViewController(_ pages: UIPageViewController, viewControllerBefore page: UIViewController) -> UIViewController? { neighbor(page, -1) }

        func pageViewController(_ pages: UIPageViewController, viewControllerAfter page: UIViewController) -> UIViewController? { neighbor(page, 1) }

        private func neighbor(_ page: UIViewController, _ step: Int) -> UIViewController? { (page as? PicturePage).flatMap { self.page($0.index + step) } }

        func pageViewController(_ pages: UIPageViewController, willTransitionTo next: [UIViewController]) { isTurning = true }

        func pageViewController(_ pages: UIPageViewController, didFinishAnimating finished: Bool, previousViewControllers: [UIViewController], transitionCompleted: Bool) {
            isTurning = false
            if transitionCompleted, let page = pages.viewControllers?.first as? PicturePage { parent.index = page.index }
        }
    }
}

/// One picture. It fills the screen, and the user can enlarge and move it.
private final class PicturePage: UIViewController, UIScrollViewDelegate {
    /// Large enough for all pictures of consoles.
    private static let mostPixels = 4096
    private static let largestScale: CGFloat = 8
    private static let tapScale: CGFloat = 3

    let index: Int
    private let picture: PackagePicture
    private let area = UIScrollView()
    private let image = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .large)
    private let note = UILabel()
    private var loading: Task<Void, Never>?

    init(_ index: Int, _ picture: PackagePicture) {
        self.index = index
        self.picture = picture
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        area.delegate = self
        area.maximumZoomScale = Self.largestScale
        area.showsHorizontalScrollIndicator = false
        area.showsVerticalScrollIndicator = false
        area.contentInsetAdjustmentBehavior = .never
        area.decelerationRate = .fast
        image.contentMode = .scaleAspectFit
        image.isAccessibilityElement = true
        image.accessibilityLabel = picture.shortName
        image.accessibilityTraits = .image
        spinner.color = .white
        spinner.startAnimating()
        note.font = .preferredFont(forTextStyle: .footnote)
        note.textColor = .lightGray
        note.textAlignment = .center
        note.numberOfLines = 0
        area.addSubview(image)
        [area, spinner, note].forEach(view.addSubview)
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapTwice))
        tap.numberOfTapsRequired = 2
        area.addGestureRecognizer(tap)
        load()
    }

    deinit { loading?.cancel() }

    private func load() {
        let picture = picture
        loading = Task { [weak self] in
            let loaded = await LoadedPicture.load(picture, Self.mostPixels)
            guard let self, !Task.isCancelled else { return }
            spinner.stopAnimating()
            if case let .ready(shown, _) = loaded { image.image = UIImage(cgImage: shown) } else { note.text = t("Not readable") }
            fit()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        spinner.center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        note.frame = view.bounds.insetBy(dx: 32, dy: 0)
        if area.frame != view.bounds { fit() }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        area.zoomScale = 1
    }

    /// Shows the whole picture in the middle of the screen, also after the user has turned or folded the device.
    private func fit() {
        area.zoomScale = 1
        area.frame = view.bounds
        guard let size = image.image?.size, size.width > 0, size.height > 0, area.bounds.width > 0, area.bounds.height > 0 else { return }
        let scale = min(area.bounds.width / size.width, area.bounds.height / size.height)
        image.frame = CGRect(x: 0, y: 0, width: size.width * scale, height: size.height * scale)
        area.contentSize = image.frame.size
        center()
    }

    /// Keeps a picture in the middle in the direction in which it is smaller than the screen.
    private func center() { image.center = CGPoint(x: max(area.bounds.width, area.contentSize.width) / 2, y: max(area.bounds.height, area.contentSize.height) / 2) }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { image.image == nil ? nil : image }

    func scrollViewDidZoom(_ scrollView: UIScrollView) { center() }

    @objc
    private func tapTwice(_ tap: UITapGestureRecognizer) {
        if image.image == nil { return }
        if area.zoomScale > 1 { return area.setZoomScale(1, animated: true) }
        let point = tap.location(in: image)
        let size = CGSize(width: area.bounds.width / Self.tapScale, height: area.bounds.height / Self.tapScale)
        area.zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height), animated: true)
    }
}
