import SwiftUI
import WebKit

/// Why there is no page to see.
struct SiteProblem {
    let title: String
    /// The words of the browser engine.
    var details = ""
}

/// A visit of prosperopatches.com. The user can close the site and go on at the same place later.
@MainActor @Observable
final class SiteVisit {
    static let host = "prosperopatches.com"

    let address: String
    /// Takes over the address of a package. False when it leads to something else.
    @ObservationIgnored fileprivate let onPackage: (String) -> Bool
    @ObservationIgnored private var view: WKWebView?
    @ObservationIgnored private var events: SiteEvents?
    @ObservationIgnored private var watchers: [NSKeyValueObservation] = []

    /// How much of the page is there, from 0 to 1.
    private(set) var progress = 0.0
    private(set) var canGoBack = false
    fileprivate(set) var problem: SiteProblem?

    init(_ address: String, onPackage: @escaping (String) -> Bool) {
        self.address = address
        self.onPackage = onPackage
    }

    var current: String { view?.url?.absoluteString ?? address }

    func back() { view?.goBack() }

    func reload() {
        problem = nil
        guard let view else { return }
        // Without a page there is nothing that could be loaded again, for example after a start without internet.
        if view.url == nil { load(address) } else { view.reload() }
    }

    fileprivate func load(_ address: String) { if let url = URL(string: address) { view?.load(URLRequest(url: url)) } }

    /// Puts the site into a view of the page.
    fileprivate func show(in place: UIView) {
        let view = view ?? create()
        if view.superview === place { return }
        place.subviews.forEach { $0.removeFromSuperview() }
        view.frame = place.bounds
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        place.addSubview(view)
    }

    private func create() -> WKWebView {
        let settings = WKWebViewConfiguration()
        settings.userContentController.addUserScript(WKUserScript(source: UpdateSite.layoutScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        let view = WKWebView(frame: .zero, configuration: settings)
        let events = SiteEvents(self)
        view.navigationDelegate = events
        view.uiDelegate = events
        view.allowsBackForwardNavigationGestures = true
        // Until the page is there, the colors of the app are visible and not a white area.
        view.isOpaque = false
        view.backgroundColor = .clear
        watchers = [
            view.observe(\.estimatedProgress) { [weak self] view, _ in MainActor.assumeIsolated { self?.progress = view.estimatedProgress } },
            view.observe(\.canGoBack) { [weak self] view, _ in MainActor.assumeIsolated { self?.canGoBack = view.canGoBack } },
        ]
        self.view = view
        self.events = events
        // The page is being drawn right now, so its values must not change before the next frame.
        DispatchQueue.main.async { self.load(self.address) }
        return view
    }
}

/// Decides what the site may open. Packages go to the list of the tool, other sites to the browser.
private final class SiteEvents: NSObject, WKNavigationDelegate, WKUIDelegate {
    private weak var visit: SiteVisit?

    init(_ visit: SiteVisit) { self.visit = visit }

    private static func isSite(_ url: URL) -> Bool {
        let host = url.host()?.lowercased() ?? ""
        return host == SiteVisit.host || host.hasSuffix("." + SiteVisit.host)
    }

    private static func isWebAddress(_ url: URL) -> Bool { ["http", "https"].contains(url.scheme?.lowercased()) }

    /// Shows only the site itself. A tap on another link opens the browser, and pages cannot start other apps.
    func webView(_ view: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        // Parts of the page, for example the check that a human is visiting.
        if let frame = action.targetFrame, !frame.isMainFrame { return decisionHandler(.allow) }
        guard let visit, let url = action.request.url, Self.isWebAddress(url) else { return decisionHandler(.cancel) }
        let isNewWindow = action.targetFrame == nil
        if visit.onPackage(url.absoluteString) { return decisionHandler(.cancel) }
        if Self.isSite(url) {
            // There is only one window.
            if isNewWindow { view.load(action.request) }
            return decisionHandler(isNewWindow ? .cancel : .allow)
        }
        if isNewWindow || action.navigationType == .linkActivated { FileActions.browse(url.absoluteString) }
        decisionHandler(.cancel)
    }

    /// Files that the engine cannot show are downloads. The address of a package can come with a redirection.
    func webView(_ view: WKWebView, decidePolicyFor response: WKNavigationResponse, decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void) {
        let isAttachment = (response.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")?.lowercased().hasPrefix("attachment") == true
        if response.canShowMIMEType && !isAttachment { return decisionHandler(.allow) }
        decisionHandler(.cancel)
        guard let url = response.response.url, Self.isWebAddress(url) else { return }
        if visit?.onPackage(url.absoluteString) == false { FileActions.browse(url.absoluteString) }
    }

    func webView(_ view: WKWebView, didStartProvisionalNavigation navigation: WKNavigation?) { visit?.problem = nil }

    func webView(_ view: WKWebView, didFailProvisionalNavigation navigation: WKNavigation?, withError error: Error) { show(error) }

    func webView(_ view: WKWebView, didFail navigation: WKNavigation?, withError error: Error) { show(error) }

    private func show(_ error: Error) {
        let error = error as NSError
        // The app has stopped these pages itself: a package was tapped, or the next page is on its way.
        if error.code == NSURLErrorCancelled || error.domain == "WebKitErrorDomain" { return }
        let isCertificate = (NSURLErrorClientCertificateRequired...NSURLErrorSecureConnectionFailed).contains(error.code)
        let title = isCertificate ? t("The certificate is not trusted") : t("The server cannot be reached. Check the internet connection.")
        visit?.problem = SiteProblem(title: title, details: isCertificate ? "" : error.localizedDescription)
    }

    /// The engine is a program of its own. iOS ends it, for example when the page needs too much memory.
    func webViewWebContentProcessDidTerminate(_ view: WKWebView) { visit?.problem = SiteProblem(title: t("Web pages cannot be shown here. Use your browser.")) }

    func webView(
        _ view: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor () -> Void
    ) {
        Task {
            await AppHost.shared.dialogs.message(SiteVisit.host, message)
            completionHandler()
        }
    }

    func webView(
        _ view: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor (Bool) -> Void
    ) {
        Task { completionHandler(await AppHost.shared.dialogs.confirm(SiteVisit.host, message, t("OK"))) }
    }
}

private struct SitePage: UIViewRepresentable {
    let visit: SiteVisit

    func makeUIView(context: Context) -> UIView { UIView() }

    func updateUIView(_ view: UIView, context: Context) { visit.show(in: view) }
}

/// The site over the whole page of the tool.
struct UpdateSiteView: View {
    let visit: SiteVisit
    /// Name of the game, or of the site.
    let title: String
    /// What to do on the site, or what the last tap has done.
    let message: String
    let downloads: String
    let onDownloads: () -> Void
    let onClose: () -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // The bar moves until the server answers, so everybody sees that something happens.
                ZStack { if visit.problem == nil && visit.progress < 1 { JobBar(fraction: visit.progress > 0.1 ? visit.progress : nil) } }.frame(height: 6)
                ZStack {
                    SitePage(visit: visit)
                    if let problem = visit.problem { ProblemView(visit: visit, problem: problem) }
                }
            }
            .background(palette.solid)
            .safeAreaInset(edge: .bottom, spacing: 0) { ChangesBar(message) { SecondaryButton(downloads, icon: .list, action: onDownloads) } }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarLeading) {
                    BarAction(.x, t("Close"), action: onClose)
                    if visit.canGoBack { BarAction(.arrowLeft, t("Back")) { visit.back() } }
                }
                ToolbarItem(placement: .principal) { SiteTitle(title: title) }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    BarAction(.refreshCw, t("Reload the page")) { visit.reload() }
                    BarAction(.externalLink, t("Open in browser")) { FileActions.browse(visit.current) }
                }
            }
        }
        .themed
    }
}

private struct SiteTitle: View {
    let title: String

    var body: some View {
        VStack(spacing: 0) {
            Text(Texts.inOrder(title)).font(.subheadline.weight(.semibold)).foregroundStyle(palette.fg).lineLimit(1)
            if title != SiteVisit.host { Text(SiteVisit.host).font(.caption2).foregroundStyle(palette.fgDim).lineLimit(1) }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct ProblemView: View {
    let visit: SiteVisit
    let problem: SiteProblem

    var body: some View {
        ScrollView {
            EmptyState(.globe, problem.title, problem.details) {
                FlowRow {
                    PrimaryButton(t("Try again"), icon: .refreshCw) { visit.reload() }
                    SecondaryButton(t("Open in browser"), icon: .externalLink) { FileActions.browse(visit.current) }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.solid)
    }
}
