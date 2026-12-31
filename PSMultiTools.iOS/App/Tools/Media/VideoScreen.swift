import SwiftUI

/// The picture of a video. It moves from one place to the next one, so a video goes on without a break while the user turns the device or opens the full screen.
@MainActor @Observable
final class VideoScreen {
    /// False until the video itself has drawn something.
    private(set) var hasPicture = false
    @ObservationIgnored private var content: UIView?
    /// The places on the screen. The last one has the picture.
    @ObservationIgnored private var places: [WeakPlace] = []

    private struct WeakPlace {
        weak var view: VideoPlace?
    }

    /// Takes the view of a new video.
    func show(_ view: UIView) {
        clear()
        content = view
        move()
    }

    /// The video has drawn its first picture.
    func drawn(_ view: UIView) { if view === content { hasPicture = true } }

    /// Forgets the last video. The page shows a still picture instead.
    func clear() {
        hasPicture = false
        content?.removeFromSuperview()
        content = nil
    }

    fileprivate func enter(_ place: VideoPlace) {
        places.removeAll { $0.view == nil || $0.view === place }
        places.append(WeakPlace(view: place))
        move()
    }

    fileprivate func leave(_ place: VideoPlace) {
        places.removeAll { $0.view == nil || $0.view === place }
        move()
    }

    private func move() {
        guard let content, let place = places.last?.view, content.superview !== place else { return }
        content.frame = place.bounds
        content.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        place.addSubview(content)
    }
}

/// A place for the picture of a video.
struct VideoSurface: UIViewRepresentable {
    let screen: VideoScreen

    func makeUIView(context: Context) -> VideoPlace { VideoPlace(screen) }

    func updateUIView(_ view: VideoPlace, context: Context) {}
}

/// The view behind a ``VideoSurface``.
final class VideoPlace: UIView {
    private let screen: VideoScreen

    fileprivate init(_ screen: VideoScreen) {
        self.screen = screen
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        clipsToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { screen.leave(self) } else { screen.enter(self) }
    }
}
