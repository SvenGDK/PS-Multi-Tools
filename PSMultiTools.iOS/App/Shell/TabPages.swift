import SwiftUI

/// One entry of the main menu with the pages above it.
struct TabPages: View {
    let tab: Navigator.Tab

    var body: some View {
        let navigator = AppHost.shared.navigator
        NavigationStack(path: navigator.path(tab)) {
            TabPage(page: tab.page, tab: tab)
                // Without the ID, a page that takes the place of another one would never learn that the user sees it now.
                .navigationDestination(for: Page.self) { TabPage(page: $0, tab: tab).id($0) }
        }
    }
}

private struct TabPage: View {
    let page: Page
    let tab: Navigator.Tab

    var body: some View { PageContent(page: page).environment(\.isInFront, AppHost.shared.navigator.isInFront(page, tab)).background(PageMark(page: page, tab: tab)) }
}

/// Tells the navigator when a page has come completely and when it leaves.
private struct PageMark: UIViewControllerRepresentable {
    final class Mark: UIViewController {
        private let page: Page
        /// The entry of the main menu.
        private let entry: Navigator.Tab

        init(_ page: Page, _ entry: Navigator.Tab) {
            self.page = page
            self.entry = entry
            super.init(nibName: nil, bundle: nil)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        override func viewDidLoad() {
            super.viewDidLoad()
            view.isUserInteractionEnabled = false
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            AppHost.shared.navigator.pageMoved(page, entry, ObjectIdentifier(self), navigationController)
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            AppHost.shared.navigator.pageMoved(page, entry, ObjectIdentifier(self), nil)
        }
    }

    let page: Page
    let tab: Navigator.Tab

    func makeUIViewController(context: Context) -> Mark { Mark(page, tab) }

    func updateUIViewController(_ controller: Mark, context: Context) {}
}
