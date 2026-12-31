import UIKit
import WebKit

/// WebM videos. AVFoundation does not know this format, but WebKit does.
enum WebVideo {
    static func plays(_ name: String) -> Bool { FileNames.ending(name) == ".webm" }

    static var isSupported: Bool { if #available(iOS 17.4, *) { true } else { false } }

    /// The file is fine, but this version of iOS cannot play it.
    /// - Parameter version: The first version of iOS that can.
    static func tooOld(_ version: String = "17.4") -> UserException { UserException(t("iOS {0} and newer versions play this format. You can open the file with another app.", version)) }
}

/// What the page of a player tells the app.
struct PageMessage {
    let name: String
    let value: Any?

    var number: Double { (value as? NSNumber)?.doubleValue ?? 0 }
}

/// Receives the messages of a page. The web view keeps this object, so it must not be the owner of the web view.
private final class PageMessages: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    private let onMessage: @MainActor (PageMessage) -> Void

    init(_ onMessage: @escaping @MainActor (PageMessage) -> Void) { self.onMessage = onMessage }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let name = body["name"] as? String else { return }
        onMessage(PageMessage(name: name, value: body["value"]))
    }

    /// iOS ends the process of a page that needs too much memory.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { onMessage(PageMessage(name: "gone", value: nil)) }
}

/// The page of ``WebVideoPage`` with its file, for the player and for the pictures of a list. Every page has a process of iOS for itself. iOS can end it at any time, and now and then a new process believes that
/// the device cannot play these videos. Another page takes its place then.
@MainActor
final class WebPlayer {
    /// How often a page can be replaced within a short time.
    private static let most = 4
    /// True as soon as a process has known the format. After that, a process that does not know it is a bad one.
    private static var knowsFormat = false
    /// The last sign of life of any page, in milliseconds since the start of the device.
    private static var lastSign: Int?
    /// True while a page is open and a short time after it. WebKit can still have the loudspeaker then.
    static var wasActive: Bool { lastSign.map { uptime - $0 < 5000 } ?? false }

    /// Gives the page its text and the parts of the video.
    let file: WebVideoFile
    /// Puts a page on the screen, also every new one.
    var onView: (WKWebView) -> Void = { _ in }
    /// The message "loaded" says that the page can take the video, "lost" that new pages do not help any more.
    var onMessage: (PageMessage) -> Void = { _ in }
    private(set) var web: WKWebView
    /// The page has its text and can take the video.
    private(set) var isLoaded = false
    private var isClosed = false
    /// The times of the last new pages, in milliseconds since the start of the device.
    private var renewals: [Int] = []

    init(onError: @escaping (Error) -> Void = { _ in }) {
        file = WebVideoFile(onError: onError)
        web = Self.view(file)
    }

    /// A web view for the page. The user cannot touch it, because the app has its own controls.
    private static func view(_ file: WebVideoFile) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.allowsAirPlayForMediaPlayback = false
        configuration.allowsPictureInPictureMediaPlayback = false
        configuration.websiteDataStore = .nonPersistent()
        configuration.setURLSchemeHandler(file, forURLScheme: WebVideoFile.scheme)
        let web = WKWebView(frame: .zero, configuration: configuration)
        web.isUserInteractionEnabled = false
        web.accessibilityElementsHidden = true
        web.backgroundColor = .black
        web.scrollView.backgroundColor = .black
        web.scrollView.isScrollEnabled = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        return web
    }

    func open() {
        let messages = PageMessages { [weak self, weak web] in if let self, web === self.web { self.receive($0) } }
        web.navigationDelegate = messages
        web.configuration.userContentController.add(messages, name: WebVideoPage.messages)
        onView(web)
        web.load(URLRequest(url: WebVideoFile.address))
    }

    private func receive(_ message: PageMessage) {
        Self.lastSign = uptime
        switch message.name {
        case "loaded":
            let knowsFormat = message.value as? Bool ?? true
            // Without a process that knows the format, the device may really not play it. One more try shows that.
            if !knowsFormat && (Self.knowsFormat || renewals.isEmpty) { return renew("the process of the page does not know the format") }
            if knowsFormat { Self.knowsFormat = true }
            isLoaded = true
            onMessage(message)
        case "more": file.sendMore()
        case "gone": renew("iOS has ended the process of the page")
        default: onMessage(message)
        }
    }

    /// Takes a new page with a new process.
    func renew(_ reason: String) {
        AppLog.info("Player", "New page for a video: \(reason)")
        takeDown()
        let now = uptime
        renewals = renewals.filter { now - $0 < 30_000 } + [now]
        if renewals.count > Self.most { return onMessage(PageMessage(name: "lost", value: nil)) }
        // The device is often busy in this moment, so every new page waits a little longer.
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(100 * renewals.count)) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.isClosed else { return }
                self.web = Self.view(self.file)
                self.open()
            }
        }
    }

    private func takeDown() {
        Self.lastSign = uptime
        isLoaded = false
        file.cancel()
        web.stopLoading()
        web.navigationDelegate = nil
        web.configuration.userContentController.removeAllScriptMessageHandlers()
        web.removeFromSuperview()
    }

    func close() {
        if isClosed { return }
        isClosed = true
        takeDown()
        file.use(nil)
    }
}
