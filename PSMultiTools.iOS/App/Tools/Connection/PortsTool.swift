import SwiftUI

/// Shows which services of a PS5 answer, and opens the page that uses one of them.
@MainActor @Observable
final class PortsTool: Tool {
    let console = ConsoleState(.ps5)
    @ObservationIgnored private let ports: PortCheck
    let results: LiveValue<[PortResult]>
    var own: Int? { didSet { ownError = nil } }
    private(set) var ownError: String?
    @ObservationIgnored private var isShown = false

    override init(_ info: ToolInfo) {
        ports = PortCheck()
        results = LiveValue(ports.results)
        super.init(info)
    }

    override var page: AnyView { AnyView(PortsPage(tool: self)) }

    /// The check starts by itself when the address is known.
    override func onShown() {
        isShown = true
        if HostNames.isValid(console.host) { checkAll() }
    }

    override func onHidden() {
        isShown = false
        cancel()
    }

    /// Another address has other results.
    func reset() {
        ports.reset()
        result = nil
    }

    func checkAll() {
        guard let host = console.require()?.host else { return }
        let ports = ports
        check(host) { try ports.checkAll(host, $0) }
    }

    func checkOwn() {
        Keyboard.close()
        let port = own.flatMap { HostNames.isValidPort($0) ? $0 : nil }
        ownError = port == nil ? t("Enter a port from 1 to 65535.") : nil
        guard let host = console.require()?.host, let port else { return }
        let ports = ports
        check(host) { try ports.checkOwn(host, port, $0) }
    }

    private func check(_ host: String, _ work: @escaping (Operation) throws -> String) {
        launch { [self] in
            if await !NetworkPermission.isAllowed() { return showError(LocalNetworkException()) }
            // The user can have left the page while iOS asked for the permission.
            if !isShown || isBusy { return }
            let ports = ports
            await perform(t("Checking {0}", host), kind: .short) { operation in
                let summary = try work(operation)
                return ToolResult(summary, state: ports.results.value.contains { $0.state == .open } ? .good : .warning)
            }
            if job?.state != .cancelled { return }
            result = nil
            // The user is back on the page already. This check has kept the new one from starting.
            if isShown && HostNames.isValid(console.host) { checkAll() }
        }
    }

    /// Opens the page for a service that answers, already with its port.
    func opener(_ port: Int) -> (() -> Void)? {
        let host = AppHost.shared, console = console
        func page(_ id: String, _ prepare: @escaping (inout ConsoleAddress) -> Void = { _ in }) -> () -> Void {
            {
                var address = console.address
                prepare(&address)
                host.settings.setConsole(.ps5, address)
                host.settings.update { $0.lastConsole = .ps5 }
                // A page from before can still show another console.
                if let tool = host.tools.find(id).map(host.tools.page), !tool.isBusy {
                    let state = (tool as? PayloadTool)?.console ?? (tool as? SenderTool)?.console ?? (tool as? FtpTool)?.console
                    state?.choose(.ps5)
                    if let ftp = tool as? FtpTool, ftp.session.map({ $0.console != .ps5 }) == true, !ftp.isTransferring, ftp.editor == nil { ftp.disconnect() }
                }
                host.openTool(id)
            }
        }
        switch port {
        case 9020, 9021: return page("payload.sender") { $0.payloadPort = port }
        case 50000: return page("payload.sender")
        case 1337, 2121: return page("ftp.browser") { $0.ftpPort = port }
        case 3232, 9081: return { KernelLogTool.show(port) }
        case 2323: return page("ps5.status")
        case 9090, 12800: return page("ps5.pkg-sender")
        case 8080, 8084: return { FileActions.browse("http://\(console.host):\(port)/") }
        default: return nil
        }
    }
}

private struct PortsPage: View {
    @Bindable var tool: PortsTool

    var body: some View {
        ToolPage(tool, hasPanel: false) {
            AppCard {
                ConsoleField(state: tool.console, enabled: !tool.isBusy) { tool.reset() }
                PrimaryButton(t("Check ports"), icon: .refreshCw, enabled: !tool.isBusy, isWide: true) { tool.checkAll() }
            }
            if tool.isBusy, let job = tool.job {
                AppCard {
                    Hint(job.title)
                    JobBar(fraction: nil)
                }
            } else if let result = tool.result, !result.isEmpty {
                ResultCard(result: result)
            }
            OnPage(isWide: false) { Services(tool: tool) }
            AppCard {
                NumberInput(t("Other port"), value: $tool.own, error: tool.ownError, enabled: !tool.isBusy)
                SecondaryButton(t("Check"), icon: .search, enabled: !tool.isBusy) { tool.checkOwn() }
            }
        } side: {
            OnPage(isWide: true) { Services(tool: tool) }
        }
    }
}

private struct Services: View {
    let tool: PortsTool

    var body: some View {
        ListCard {
            ForEach(Array(tool.results.value.enumerated()), id: \.element.service.port) { i, item in
                if i > 0 { RowDivider() }
                let service = item.service
                let open = item.state == .open ? tool.opener(service.port) : nil
                ListRow(service.name, text: Texts.listOf([service.provider, item.state.text]), leading: { StateIcon(state: item.state) }, trailing: {
                    HStack(spacing: 8) {
                        Text(String(service.port)).font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(item.state == .closed ? palette.fgMuted : palette.fg)
                        if open != nil { IconView(.chevronRight, size: 18).foregroundStyle(palette.fgMuted) }
                    }
                }, action: open)
            }
        }
    }
}

private struct StateIcon: View {
    let state: PortState

    var body: some View {
        Group {
            switch state {
            case .open: IconView(.circleCheck).foregroundStyle(palette.ok)
            case .closed: IconView(.circleX).foregroundStyle(palette.fgMuted)
            case .checking: ProgressView().controlSize(.small).tint(palette.accentText)
            case .unknown: IconView(.circle).foregroundStyle(palette.fgMuted)
            }
        }
        .frame(minWidth: 24)
    }
}
