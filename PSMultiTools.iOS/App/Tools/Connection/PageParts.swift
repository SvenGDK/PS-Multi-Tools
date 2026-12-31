import SwiftUI

/// A value of the core that views can watch. It changes on the main thread, whichever thread the core uses.
@MainActor @Observable
final class LiveValue<T> {
    private(set) var value: T
    @ObservationIgnored private let source: StateValue<T>
    @ObservationIgnored private var watcher: Closeable?

    init(_ source: StateValue<T>) {
        self.source = source
        value = source.value
        // Changes of two threads can arrive in another order, so the view always gets the newest value.
        watcher = source.observe { [weak self] _ in DispatchQueue.main.async { MainActor.assumeIsolated { self?.refresh() } } }
    }

    deinit { watcher?.close() }

    private func refresh() { value = source.value }
}

/// Shows its content only on wide pages, or only on narrow ones. Wide pages have two columns, so a list moves from the middle of the page to the right one.
struct OnPage<Content: View>: View {
    private let isWide: Bool
    private let content: () -> Content
    @Environment(\.pageWidth) private var width

    init(isWide: Bool, @ViewBuilder content: @escaping () -> Content) {
        self.isWide = isWide
        self.content = content
    }

    var body: some View { if (width >= Metrics.widePage) == isWide { content() } }
}

/// Leads the user to a part of a page. The part can also appear later: it scrolls into view as soon as it is there.
@MainActor @Observable
final class PagePlace<Part: Hashable> {
    fileprivate var wanted: Part?

    func show(_ part: Part) { wanted = part }
}

extension View {
    /// Gives a part of a page the name that ``PagePlace/show(_:)`` looks for.
    func part<Part: Hashable>(_ part: Part, of place: PagePlace<Part>) -> some View {
        background(ScrollTarget(isWanted: place.wanted == part) { if place.wanted == part { place.wanted = nil } })
    }
}

/// Moves the scroll view around it until the part is visible. A view inside of a page has no other way to do that.
private struct ScrollTarget: UIViewRepresentable {
    let isWanted: Bool
    let onShown: () -> Void

    final class State {
        var isOnTheWay = false
    }

    func makeCoordinator() -> State { State() }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        let state = context.coordinator, onShown = onShown
        if !isWanted || state.isOnTheWay { return }
        state.isOnTheWay = true
        // A new part gets its size with the next frames.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            MainActor.assumeIsolated {
                state.isOnTheWay = false
                Self.scroll(to: view)
                onShown()
            }
        }
    }

    private static func scroll(to view: UIView) {
        var parent = view.superview
        while let current = parent, !(current is UIScrollView) { parent = current.superview }
        guard let page = parent as? UIScrollView else { return }
        let visible = page.bounds.inset(by: page.adjustedContentInset)
        var area = view.convert(view.bounds, to: page).insetBy(dx: 0, dy: -Metrics.gap)
        // Of a part that is higher than the screen, the beginning counts.
        area.size.height = min(area.height, visible.height)
        page.scrollRectToVisible(area, animated: !UIAccessibility.isReduceMotionEnabled)
    }
}
