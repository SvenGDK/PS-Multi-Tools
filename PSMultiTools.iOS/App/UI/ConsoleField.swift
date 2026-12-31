import SwiftUI

/// The part of the address that a tool needs.
enum ConsolePort { case none, ftp, payload }

/// The console that a tool talks to. The address is the one of the settings, so all tools share it.
@MainActor @Observable
final class ConsoleState {
    @ObservationIgnored let choices: [ConsoleId]
    @ObservationIgnored let port: ConsolePort
    private(set) var console: ConsoleId
    private(set) var hostError: String?
    private(set) var portError: String?

    init(_ choices: ConsoleId..., port: ConsolePort = .none) {
        self.choices = choices
        self.port = port
        console = AppHost.shared.settings.current.lastConsole.flatMap { choices.contains($0) ? $0 : nil } ?? choices[0]
    }

    var address: ConsoleAddress { AppHost.shared.settings.current.console(console) }

    var host: String { address.host }

    var portNumber: Int {
        switch port {
        case .ftp: address.ftpPort
        case .payload: address.payloadPort
        case .none: 0
        }
    }

    func choose(_ value: ConsoleId) {
        if !choices.contains(value) || value == console { return }
        console = value
        clearErrors()
        AppHost.shared.settings.update { $0.lastConsole = value }
    }

    func setHost(_ value: String) {
        clearErrors()
        var address = address
        address.host = value.trim()
        AppHost.shared.settings.setConsole(console, address)
    }

    func setPort(_ value: Int?) {
        clearErrors()
        var address = address
        if port == .ftp { address.ftpPort = value ?? 0 } else { address.payloadPort = value ?? 0 }
        AppHost.shared.settings.setConsole(console, address)
    }

    /// Takes over a console that the search has found: its address, and also which console it is, when the device says that.
    func use(_ found: FoundConsole) {
        if let console = found.console { choose(console) }
        setHost(found.address)
    }

    /// The address, or nil with an error at the field when something is missing.
    func require() -> ConsoleAddress? {
        let address = address
        hostError = address.host.isEmpty ? t("Enter the IP address of the console.") : HostNames.isValid(address.host) ? nil : t("Enter an IP address such as 192.168.0.20.")
        portError = port != .none && !HostNames.isValidPort(portNumber) ? t("Enter a port from 1 to 65535.") : nil
        return hostError == nil && portError == nil ? address : nil
    }

    private func clearErrors() {
        hostError = nil
        portError = nil
    }
}

/// Lets the user choose the console and enter its address, search for it in the network and test the connection.
struct ConsoleField: View {
    let state: ConsoleState
    var enabled = true
    var help = ""
    var onChange: () -> Void = {}
    @State private var test: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if state.choices.count > 1 {
                ChipChoice(selected: Binding { state.console } set: { state.choose($0); changed() }, choices: state.choices, enabled: enabled) { ConsoleInfo.of($0).name }
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 10) {
                    host.frame(minWidth: 200)
                    if state.port != .none { port.frame(width: 120) }
                }
                VStack(alignment: .leading, spacing: 10) {
                    host
                    if state.port != .none { port }
                }
            }
            if !help.isEmpty { Hint(help) }
            if state.port != .none && !state.host.isEmpty {
                HStack(spacing: 10) {
                    LinkButton(t("Test"), icon: .plugZap, enabled: enabled) { Task { await check() } }
                    if let test { Hint(test) }
                }
            }
        }
    }

    private func changed() {
        test = nil
        onChange()
    }

    private var host: some View {
        HostInput(console: state.console, host: Binding { state.host } set: { state.setHost($0); changed() }, error: state.hostError, enabled: enabled, choices: state.choices) {
            state.use($0)
            changed()
        }
    }

    private var port: some View { PortInput(state.port == .ftp ? t("FTP port") : t("Payload port"), port: Binding { state.portNumber } set: { state.setPort($0); changed() }, error: state.portError, enabled: enabled) }

    private func check() async {
        if state.require() == nil { return }
        if state.port == .payload && state.console == .ps4 {
            // Even a connection without data ends the BinLoader, so the test would break what it tests.
            test = t("Not tested, because GoldHEN turns its BinLoader off after every connection")
            return
        }
        if await !NetworkPermission.isAllowed() {
            test = describe(LocalNetworkException())
            return
        }
        test = t("Testing")
        let console = state.console, host = state.host, port = state.portNumber
        let isOpen = await inBackground { (try? Connections.resolve(host)).map { Connections.isOpen($0, port, 3000) } ?? false }
        // The answer belongs to the old address when the user has changed it in the meantime.
        if (console, host, port) != (state.console, state.host, state.portNumber) { return }
        test = isOpen ? t("Reachable") : t("No answer on port {0}", port)
    }
}

/// The IP address of a console, with a button that searches the network.
struct HostInput: View {
    let console: ConsoleId
    @Binding var host: String
    var error: String?
    var enabled = true
    /// The consoles that the search offers. Nil: only the one of the field.
    var choices: [ConsoleId]?
    /// Gets the result of the search. Without it, only the address changes.
    var onFound: ((FoundConsole) -> Void)?

    var body: some View {
        TextInput(t("{0} address", ConsoleInfo.of(console).name), text: Binding { host } set: { host = $0.replacingOccurrences(of: ",", with: ".").trim() }, placeholder: "192.168.0.20", error: error, enabled: enabled, isCode: true, keyboard: .numbersAndPunctuation) {
            IconAction(.satelliteDish, t("Find consoles"), enabled: enabled, tint: palette.accentText) { Task { await find() } }
        }
    }

    private func find() async {
        guard let found = await ConsoleSearch.choose(choices ?? [console]) else { return }
        if let onFound { onFound(found) } else { host = found.address }
    }
}

struct PortInput: View {
    private let label: String
    @Binding private var port: Int
    private let error: String?
    private let enabled: Bool

    init(_ label: String, port: Binding<Int>, error: String? = nil, enabled: Bool = true) {
        self.label = label
        _port = port
        self.error = error
        self.enabled = enabled
    }

    var body: some View { NumberInput(label, value: Binding { port > 0 ? port : nil } set: { port = $0 ?? 0 }, error: error, enabled: enabled) }
}

/// Address, ports and sign-in data of one console, for the settings and the page of the console.
struct ConsoleAddressFields: View {
    let console: ConsoleId
    @State private var isOpen = false

    var body: some View {
        let store = AppHost.shared.settings
        let address = Binding { store.current.console(console) } set: { store.setConsole(console, $0) }
        VStack(alignment: .leading, spacing: 10) {
            HostInput(console: console, host: address.host, error: address.wrappedValue.host.isEmpty || HostNames.isValid(address.wrappedValue.host) ? nil : t("Enter an IP address such as 192.168.0.20."))
            if isOpen {
                HStack(alignment: .top, spacing: 10) {
                    PortInput(t("FTP port"), port: address.ftpPort, error: check(address.wrappedValue.ftpPort))
                    if console != .ps3 { PortInput(t("Payload port"), port: address.payloadPort, error: check(address.wrappedValue.payloadPort)) }
                }
                HStack(alignment: .top, spacing: 10) {
                    TextInput(t("FTP user"), text: address.user, placeholder: "anonymous", isCode: true)
                    PasswordInput(t("FTP password"), text: address.password)
                }
            }
            LinkButton(t("Ports and sign-in"), icon: isOpen ? .chevronUp : .chevronDown) { withAnimation(.snappy) { isOpen.toggle() } }
        }
    }

    private func check(_ port: Int) -> String? { HostNames.isValidPort(port) ? nil : t("Enter a port from 1 to 65535.") }
}
