import SwiftUI

/// Looks for new versions of the app. The user installs them, the app only tells about them.
@MainActor @Observable
final class Updates {
    static let shared = Updates()

    private(set) var isChecking = false
    private(set) var found: NewVersion?
    private var hasRun = false
    private var error: Error?

    /// What the last check has found, in words for the user.
    var text: String {
        if isChecking { return t("Checking for a new version") }
        if let error { return t("The check failed. {0}", describe(error)) }
        if let found { return t("Version {0} is available.", found.name) }
        return hasRun ? t("You have the latest version.") : ""
    }

    /// A silent check only reports when there is a new version.
    func check(isSilent: Bool) {
        if isChecking { return }
        isChecking = true
        error = nil
        Task {
            do {
                let version = try await inBackgroundThrowing { try UpdateCheck.find(AppHost.version) }
                found = version
                hasRun = true
                if isSilent, let version { AppHost.shared.toast(t("PS Multi Tools {0} is available.", version.name), t("Show")) { AppHost.shared.navigator.open(.about) } }
            } catch {
                AppLog.info("Updates", "The check failed", error)
                if !isSilent { self.error = error }
            }
            isChecking = false
        }
    }
}

/// One of the most common actions. The start page shows them, and so does the menu of the app icon on the home screen.
struct HomeAction: Identifiable {
    let tool: ToolInfo
    let title: String
    let text: String

    var id: String { tool.id }

    @MainActor
    static var all: [HomeAction] {
        [
            ("ps5.pkg-sender", t("Send packages"), t("Install games and updates on a PS4 or PS5")),
            ("payload.sender", t("Send payloads"), t("Start homebrew on a PS4 or PS5")),
            ("ftp.browser", t("Console files"), t("Browse, copy and edit over FTP")),
            ("ps3.netsrv", t("Share games"), t("Play games of this device on a PS3")),
        ].compactMap { id, title, text in AppHost.shared.tools.find(id).map { HomeAction(tool: $0, title: title, text: text) } }
    }
}

/// The menu that appears when the user holds the app icon.
@MainActor
enum AppIconMenu {
    /// iOS only draws its own symbols in this menu.
    private static let symbols = ["ps5.pkg-sender": "shippingbox", "payload.sender": "paperplane", "ftp.browser": "folder", "ps3.netsrv": "server.rack"]

    /// Writes the actions in the current language.
    static func update() {
        UIApplication.shared.shortcutItems = HomeAction.all.map {
            UIApplicationShortcutItem(type: $0.tool.id, localizedTitle: $0.title, localizedSubtitle: nil, icon: symbols[$0.tool.id].map { UIApplicationShortcutIcon(systemImageName: $0) })
        }
    }

    @discardableResult
    static func open(_ item: UIApplicationShortcutItem) -> Bool {
        guard AppHost.shared.tools.find(item.type) != nil else { return false }
        DispatchQueue.main.async { AppHost.shared.openTool(item.type) }
        return true
    }
}
