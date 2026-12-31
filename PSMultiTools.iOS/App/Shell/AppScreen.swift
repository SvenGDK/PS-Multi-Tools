import SwiftUI

/// Everything that the app draws.
struct AppScreen: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var phase
    @SceneStorage("pages") private var pages = ""

    var body: some View {
        let host = AppHost.shared
        MainTabs()
            // After a change of the language, every text has to be read again.
            .id(host.textVersion)
            .environment(\.layoutDirection, Texts.current.isRightToLeft ? .rightToLeft : .leftToRight)
            .environment(\.locale, Texts.current.locale)
            .tint(palette.accentText)
            .overlay(alignment: .bottom) { ToastView() }
            .preferredColorScheme(host.settings.current.theme == .automatic ? nil : palette.isDark ? .dark : .light)
            .background(SystemAppearance())
            .onOpenURL { FileOpener.open(url: $0) }
            .onChange(of: phase, initial: true) { old, new in
                host.isVisible = new != .background
                if new == .background {
                    pages = host.navigator.saved
                    BackgroundWork.shared.leaveScreen()
                }
                if new == .active {
                    BackgroundWork.shared.enterScreen()
                    host.refreshLanguage()
                    NetServices.restartIfNeeded()
                }
            }
            .task { if !pages.isEmpty && !ProcessInfo.processInfo.arguments.contains("-FreshStart") { host.navigator.saved = pages } }
            .task { AppIconMenu.update() }
    }
}

/// Tells the app about the appearance of iOS, also while the app itself uses another one.
private struct SystemAppearance: UIViewRepresentable {
    final class Watcher: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            read()
            registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: Watcher, _) in view.read() }
        }

        private func read() {
            guard let screen = window?.windowScene?.screen else { return }
            let isDark = screen.traitCollection.userInterfaceStyle == .dark
            DispatchQueue.main.async { if AppHost.shared.isSystemDark != isDark { AppHost.shared.isSystemDark = isDark } }
        }
    }

    func makeUIView(context: Context) -> Watcher { Watcher() }

    func updateUIView(_ view: Watcher, context: Context) {}
}

/// The main menu: at the bottom of a phone, at the top or side of an iPad.
private struct MainTabs: View {
    var body: some View {
        @Bindable var navigator = AppHost.shared.navigator
        let running = AppHost.shared.jobs.running.count
        if #available(iOS 18, *) {
            TabView(selection: $navigator.tab) {
                ForEach(Navigator.Tab.allCases) { tab in
                    Tab(value: tab) { TabPages(tab: tab) } label: { Label { Text(tab.label) } icon: { Image(icon: tab.icon) } }
                        .badge(tab == .activity ? running : 0)
                }
            }
            .tabViewStyle(.sidebarAdaptable)
        } else {
            TabView(selection: $navigator.tab) {
                ForEach(Navigator.Tab.allCases) { tab in
                    TabPages(tab: tab)
                        .tabItem { Label { Text(tab.label) } icon: { Image(icon: tab.icon) } }
                        .badge(tab == .activity ? running : 0)
                        .tag(tab)
                }
            }
        }
    }
}

/// What stands on a page.
struct PageContent: View {
    let page: Page

    var body: some View {
        switch page {
        case .home: HomePage()
        case .tools: ToolsPage()
        case .downloads: DownloadsPage()
        case .activity: ActivityPage()
        case .search: SearchPage()
        case .settings: SettingsPage()
        case .about: AboutPage()
        case let .license(name): LicensePage(name: name)
        case let .console(id): ConsolePage(id: id)
        case let .guides(id): GuidesPage(id: id)
        case let .tool(id): ToolContent(id: id)
        case let .detail(id): ToolDetail(id: id)
        }
    }
}

/// The second page of a tool.
private struct ToolDetail: View {
    let id: String

    var body: some View { if let info = AppHost.shared.tools.find(id) { AppHost.shared.tools.page(info).detail } }
}

private struct ToolContent: View {
    let id: String
    @Environment(\.scenePhase) private var phase
    /// Tells this page from another one of the same tool.
    @State private var key = UUID()
    /// False for a page with another one above it.
    @State private var isOnTop = false

    var body: some View {
        if let info = AppHost.shared.tools.find(id) {
            let tool = AppHost.shared.tools.page(info)
            tool.page
                .onAppear {
                    isOnTop = true
                    tool.pageAppeared(key)
                }
                .onDisappear {
                    isOnTop = false
                    tool.pageDisappeared(key)
                }
                .onChange(of: phase) { old, new in
                    if !isOnTop { return }
                    if new == .background { tool.pageDisappeared(key) } else if old == .background { tool.pageAppeared(key) }
                }
        }
    }
}
