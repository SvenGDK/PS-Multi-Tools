import Foundation
import Network
import UIKit

/// The app may not talk to devices in the local network yet.
final class LocalNetworkException: UserException, @unchecked Sendable {
    init() { super.init(t("iOS has to allow the app to talk to devices in your local network. Open Settings > Privacy & Security > Local Network and turn on PS Multi Tools.")) }
}

/// Asks iOS for the permission to connect to consoles. iOS has no function for it: the question appears when an app looks for devices the first time.
@MainActor
enum NetworkPermission {
    private static let type = "_psmultitools._tcp"
    private static var isKnown = false
    private static var check: Task<Bool, Never>?

    /// Waits for the answer of the user when iOS asks for the permission.
    static func isAllowed() async -> Bool {
        if isKnown { return true }
        let running = check ?? Task { await search() }
        check = running
        let result = await running.value
        check = nil
        isKnown = result
        return result
    }

    /// The app announces a service and looks for it. It only finds itself with the permission.
    private static func search() async -> Bool {
        let name = UUID().uuidString
        let parameters = NWParameters.tcp
        parameters.includePeerToPeer = false
        guard let listener = try? NWListener(using: parameters) else { return true }
        listener.service = NWListener.Service(name: name, type: type)
        listener.newConnectionHandler = { $0.cancel() }
        listener.stateUpdateHandler = { _ in }
        let browser = NWBrowser(for: .bonjour(type: type, domain: nil), using: parameters)
        let found = Atomic(false), denied = Atomic(false), failed = Atomic(false)
        browser.stateUpdateHandler = { state in
            switch state {
            case let .waiting(error): if case let .dns(code) = error, code == DNSServiceErrorType(kDNSServiceErr_PolicyDenied) { denied.value = true }
            case .ready: denied.value = false
            case .failed: failed.value = true
            default: break
            }
        }
        browser.browseResultsChangedHandler = { results, _ in
            if results.contains(where: { if case let .service(found, _, _, _) = $0.endpoint { found == name } else { false } }) { found.value = true }
        }
        listener.start(queue: .global())
        browser.start(queue: .global())
        defer {
            browser.cancel()
            listener.cancel()
        }
        var quiet = 0
        while true {
            if found.value { return true }
            // Without a network there is nothing to ask for. The connection itself tells what is wrong.
            if failed.value { return true }
            // While iOS shows its question, the app is not active.
            quiet = UIApplication.shared.applicationState == .active ? quiet + 1 : 0
            if denied.value && quiet > 15 { return false }
            if quiet > 40 { return !denied.value }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }
}

/// Servers of the app that iOS can stop while the app is in the background.
enum NetServices {
    private static let actions = Atomic<[String: () -> Void]>([:])

    /// Adds a server, or removes it with nil.
    static func set(_ name: String, _ restart: (() -> Void)?) { actions.run { $0[name] = restart } }

    /// Opens all servers again that do not work any more.
    static func restartIfNeeded() {
        let all = Array(actions.value.values)
        if !all.isEmpty { DispatchQueue.global().async { all.forEach { $0() } } }
    }
}
