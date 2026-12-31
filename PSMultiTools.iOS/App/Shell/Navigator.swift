import SwiftUI

/// A page of the app.
enum Page: Hashable, Codable {
    case home, tools, downloads, activity
    case search, settings, about
    case license(String)
    case console(ConsoleId)
    case tool(String)
    /// The second page of a tool, for example with one entry of its list.
    case detail(String)
    case guides(ConsoleId)
}

/// The way through the app: each entry of the main menu has its own pages above it.
///
/// ``paths`` is what the app wants. iOS 17 ignores a new path that arrives while pages still move, and then the screen shows another page than the app believes. So iOS gets the next path when the movement is over.
@MainActor @Observable
final class Navigator {
    enum Tab: String, CaseIterable, Codable, Identifiable {
        case home, tools, downloads, activity

        var id: Self { self }

        var page: Page {
            switch self {
            case .home: .home
            case .tools: .tools
            case .downloads: .downloads
            case .activity: .activity
            }
        }

        var label: String {
            switch self {
            case .home: t("Home")
            case .tools: t("Tools")
            case .downloads: t("Downloads")
            case .activity: t("Activity")
            }
        }

        var icon: AppIcon {
            switch self {
            case .home: .house
            case .tools: .wrench
            case .downloads: .download
            case .activity: .activity
            }
        }
    }

    var tab = Tab.home {
        didSet {
            if tab == oldValue { return }
            front[tab] = nil
            watch()
        }
    }
    var paths: [Tab: [Page]] = [:] { didSet { update() } }

    var current: Page { paths[tab]?.last ?? tab.page }

    // MARK: The pages on the screen

    /// What the app knows about the controller of iOS that moves the pages of an entry.
    private struct Mover {
        weak var controller: UINavigationController?
        /// The pages that have come completely, by their marks.
        var visible: [ObjectIdentifier: Page] = [:]
        /// True until iOS has seen the last path. It can still change without a movement.
        var isFresh = false
        /// When the app and iOS had to agree on the pages again.
        var repaired: Int?
    }

    /// So many checks without any change mean that iOS shows a wrong page. A number and not a time, because the app itself can be slow, too.
    private static let mostChecks = 50
    /// Pages that are wrong again stay as they are for this time, in milliseconds, so nothing flickers.
    private static let calmTime = 5000

    /// The paths that iOS has got.
    private var shown: [Tab: [Page]] = [:]
    /// The pages on top that have come completely.
    private var front: [Tab: Page] = [:]
    @ObservationIgnored private var movers: [Tab: Mover] = [:]
    @ObservationIgnored private var isWatching = false
    @ObservationIgnored private var isFollowing = false
    /// How many checks have found nothing new.
    @ObservationIgnored private var checks = 0

    /// The path of an entry for iOS, which changes it when the user goes back.
    func path(_ tab: Tab) -> Binding<[Page]> { Binding { self.shown[tab] ?? [] } set: { self.take($0, tab) } }

    /// The user has gone back to one of the pages before.
    private func take(_ next: [Page], _ tab: Tab) {
        let closed = (shown[tab] ?? []).filter { !next.contains($0) }
        show(next, tab)
        if closed.isEmpty { return }
        for case let .detail(id) in closed { toolOf(id)?.closeDetail() }
        paths[tab]?.removeAll(where: closed.contains)
    }

    /// True for the page that the user sees, as soon as it has come completely. After a page has tried to open a window too early, iOS 17 shows none at all any more.
    func isInFront(_ page: Page, _ tab: Tab) -> Bool { tab == self.tab && page == front[tab] }

    /// A page has come completely, or it begins to leave when there is no controller.
    /// - Parameter mark: Tells the page from another one with the same content.
    func pageMoved(_ page: Page, _ tab: Tab, _ mark: ObjectIdentifier, _ controller: UINavigationController?) {
        if let controller, movers[tab]?.controller !== controller { movers[tab] = Mover(controller: controller) }
        movers[tab]?.visible[mark] = controller == nil ? nil : page
        checks = 0
        watch()
    }

    /// After a change of the language, iOS builds all pages again.
    func restart() {
        movers = [:]
        front = [:]
        // iOS 17 ignores a path that is there from the start. It gets the path when the first page has come.
        if #unavailable(iOS 18) { shown = [:] }
    }

    private func toolOf(_ id: String) -> Tool? { AppHost.shared.tools.find(id).map(AppHost.shared.tools.page) }

    /// The path that the app wants. The second page of a tool lies above its first one.
    private func wanted(_ tab: Tab) -> [Page] {
        (paths[tab] ?? []).flatMap { page -> [Page] in if case let .tool(id) = page, toolOf(id)?.hasDetail == true { [page, .detail(id)] } else { [page] } }
    }

    /// Hands new paths over to iOS. They wait where pages still move or a window is open, and where nobody sees them, because iOS 17 mixes up the pages then.
    private func update() {
        follow()
        for tab in Tab.allCases {
            let path = wanted(tab), old = shown[tab] ?? []
            if path == old { continue }
            // The windows of a page close when another one takes its place. They come back with their page.
            if topOf(path, tab) != topOf(old, tab) { front[tab] = nil }
            guard let mover = movers[tab], let controller = controller(tab) else { continue }
            watch()
            if (mover.isFresh || !isMoving(in: tab)) && windowAbove(controller) == nil { give(path, to: tab) }
        }
    }

    private func give(_ path: [Page], to tab: Tab) {
        show(path, tab)
        movers[tab]?.isFresh = true
        DispatchQueue.main.async { self.movers[tab]?.isFresh = false }
    }

    private func show(_ path: [Page], _ tab: Tab) {
        if topOf(path, tab) != topOf(shown[tab] ?? [], tab) { front[tab] = nil }
        shown[tab] = path
        checks = 0
    }

    private func topOf(_ path: [Page], _ tab: Tab) -> Page { path.last ?? tab.page }

    private func windowAbove(_ controller: UINavigationController) -> UIViewController? { controller.view.window?.rootViewController?.presentedViewController }

    private func isMoving(_ window: UIViewController) -> Bool { window.isBeingPresented || window.isBeingDismissed || window.presentedViewController.map(isMoving) == true }

    /// The tools open and close their second pages themselves.
    private func follow() {
        if isFollowing { return }
        isFollowing = true
        withObservationTracking { for tab in Tab.allCases { _ = wanted(tab) } } onChange: { [weak self] in
            MainActor.assumeIsolated { self?.isFollowing = false }
            DispatchQueue.main.async { self?.update() }
        }
    }

    /// The controller of an entry that the user sees.
    private func controller(_ tab: Tab) -> UINavigationController? { movers[tab]?.controller.flatMap { $0.viewIfLoaded?.window == nil ? nil : $0 } }

    /// True while a page slides in or out.
    var isMoving: Bool { Tab.allCases.contains { isMoving(in: $0) } }

    /// True until iOS shows the last page of its path completely.
    private func isMoving(in tab: Tab) -> Bool {
        guard let controller = controller(tab) else { return false }
        let path = shown[tab] ?? []
        return controller.transitionCoordinator != nil || controller.viewControllers.count != path.count + 1 || movers[tab]?.visible.values.contains(topOf(path, tab)) != true
    }

    /// Follows the movements until iOS shows the right pages.
    private func watch() {
        if isWatching { return }
        isWatching = true
        checks = 0
        Task {
            defer { isWatching = false }
            while true {
                try? await Task.sleep(for: .milliseconds(isMoving ? 30 : 60))
                update()
                let seen = Tab.allCases.filter { controller($0) != nil }, moving = seen.filter { isMoving(in: $0) }
                for tab in seen where !moving.contains(tab) { settle(tab) }
                if moving.isEmpty && !seen.contains(where: { wanted($0) != shown[$0] ?? [] }) { return }
                checks = moving.isEmpty || moving.contains(where: isHeld) ? 0 : checks + 1
                if checks > Self.mostChecks && !moving.map(repair).contains(true) {
                    // Windows are more important than the right order.
                    moving.forEach(settle)
                    return
                }
            }
        }
    }

    /// The page on top can open windows now, unless another one follows.
    private func settle(_ tab: Tab) {
        let page = topOf(shown[tab] ?? [], tab)
        if front[tab] != page && topOf(wanted(tab), tab) == page { front[tab] = page }
    }

    /// True while the user holds a page with a finger, and while a window opens or closes.
    private func isHeld(_ tab: Tab) -> Bool {
        guard let controller = controller(tab) else { return false }
        return controller.transitionCoordinator?.isInteractive == true || windowAbove(controller).map(isMoving) == true
    }

    /// Brings the app and iOS together again, for example after a tap on "Back" at the moment of a change. What the user sees counts. Returns false when that has not helped before.
    private func repair(_ tab: Tab) -> Bool {
        guard let controller = controller(tab), let mover = movers[tab], mover.repaired.map({ uptime - $0 > Self.calmTime }) != false else { return false }
        let path = shown[tab] ?? [], count = controller.viewControllers.count - 1
        AppLog.warn("Navigator", "iOS shows \(mover.visible.values.map { "\($0)" }), \(count) pages, and not \(path)")
        movers[tab]?.repaired = uptime
        // The right pages follow in the next moment.
        if count < path.count { take(Array(path.prefix(max(count, 0))), tab) } else { give([], to: tab) }
        return true
    }

    // MARK: Opening and closing

    func open(_ page: Page) {
        if let tab = Tab.allCases.first(where: { $0.page == page }) {
            self.tab = tab
            paths[tab] = []
            return
        }
        // A page that is open already comes to the front, so no tool is twice in the list.
        if current == page { return }
        paths[tab] = (paths[tab] ?? []).filter { $0 != page } + [page]
    }

    /// The pages for the next start of the app.
    var saved: String {
        get { (try? JSONEncoder().encode(Saved(tab: tab, path: paths[tab] ?? []))).map { String(decoding: $0, as: UTF8.self) } ?? "" }
        set {
            guard let saved = try? JSONDecoder().decode(Saved.self, from: Data(newValue.utf8)) else { return }
            tab = saved.tab
            paths = [saved.tab: saved.path]
        }
    }

    private struct Saved: Codable {
        let tab: Tab
        let path: [Page]
    }
}
