import UIKit

/// Hands results over to other apps.
@MainActor
enum FileActions {
    static func canShare(_ entry: StorageEntry) -> Bool { urlOf(entry) != nil }

    static func share(_ entries: [StorageEntry]) {
        let urls = entries.compactMap(urlOf)
        if !urls.isEmpty { show(urls) }
    }

    /// Lets the user choose another app for a file, for example an emulator for a disc image.
    static func openWith(_ entry: StorageEntry) { share([entry]) }

    static func shareText(_ text: String) { show([text]) }

    private static func show(_ items: [Any]) { Task { await present(items) } }

    private static func present(_ items: [Any]) async {
        guard let top = await Screens.settledTop() else { return }
        let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
        // An iPad shows the sheet at a place of the window.
        sheet.popoverPresentationController?.sourceView = top.view
        sheet.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.maxY - 80, width: 1, height: 1)
        top.present(sheet, animated: true)
    }

    /// Opens the folder of a file, or the folder itself, in the Files app.
    static func showFolder(_ entry: StorageEntry) {
        guard let url = urlOf(entry) else { return }
        let folder = entry is StorageFolder ? url : url.deletingLastPathComponent()
        var address = URLComponents()
        address.scheme = "shareddocuments"
        address.host = ""
        address.path = folder.path
        guard let link = address.url else { return }
        UIApplication.shared.open(link) { isOpen in if !isOpen { AppHost.shared.toast(t("No app on this device can open this.")) } }
    }

    /// Opens a web page.
    static func browse(_ address: String) {
        guard let url = URL(string: address) ?? URL(string: WebAddress.encode(address)) else { return }
        UIApplication.shared.open(url) { isOpen in if !isOpen { AppHost.shared.toast(t("No app on this device can open this.")) } }
    }

    static func copy(_ text: String) {
        UIPasteboard.general.string = text
        AppHost.shared.toast(t("Copied to the clipboard."))
    }

    private static func urlOf(_ entry: StorageEntry) -> URL? {
        switch entry {
        case let file as DiskFile: URL(fileURLWithPath: file.path)
        case let folder as DiskFolder: URL(fileURLWithPath: folder.path, isDirectory: true)
        case let file as PickedFile: file.url
        default: nil
        }
    }
}

/// The windows of the app.
@MainActor
enum Screens {
    static var window: UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let active = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first { $0.activationState == .foregroundInactive } ?? scenes.first
        return active?.keyWindow ?? active?.windows.first
    }

    /// Like ``top``, but waits until a window that is still opening or closing has done that, and until the next page is there. iOS ignores new windows during this time.
    static func settledTop() async -> UIViewController? {
        for _ in 0..<60 {
            var page = window?.rootViewController
            var isMoving = page == nil || AppHost.shared.navigator.isMoving
            while let current = page {
                if current.isBeingPresented || current.isBeingDismissed || current.presentedViewController?.isBeingDismissed == true || current.presentedViewController?.isBeingPresented == true { isMoving = true }
                page = current.presentedViewController
            }
            if !isMoving { return top }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return top
    }

    /// The page or window that the user sees in front. New dialogs belong above it.
    static var top: UIViewController? {
        var top = window?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }
}
