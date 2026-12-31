import SwiftUI

/// The page of the network server: first the folder, and while the server runs the address for the PS3.
struct NetServerPage: View {
    let tool: NetServerTool

    var body: some View {
        ToolPage(tool, hasPanel: false) {
            if let server = tool.server { NetServerRunningCard(tool: tool, server: server) } else { NetServerStartCard(tool: tool) }
        } side: {
            if tool.server == nil {
                NetServerOptionsCard(tool: tool)
                NetServerListsCard(tool: tool)
                ExpandCard(t("What belongs in which folder"), summary: Texts.firstOf(NetServerFolders.contents.map(\.name))) {
                    DetailList(rows: NetServerFolders.contents.map { DetailRow(label: $0.name, value: $0.description) })
                }
            } else {
                NetServerSetupCard(tool: tool)
                LogCard(log: tool.log)
            }
        }
    }
}

/// A sentence of the page.
private struct NetServerText: View {
    private let text: String

    init(_ text: String) { self.text = text }

    var body: some View { Text(Texts.inOrder(text)).font(.subheadline).foregroundStyle(palette.fg).fixedSize(horizontal: false, vertical: true) }
}

/// iOS stops apps in the background, so this has to be clear before the user begins to play.
private func stayHere() -> String { t("Keep this app open while the PS3 plays. iOS can end the connection when you open another app or lock the screen.") }

// MARK: Before the start

private struct NetServerStartCard: View {
    let tool: NetServerTool

    var body: some View {
        AppCard {
            let help = t("The PS3 looks for backups in the subfolders GAMES, PS3ISO, PS2ISO, PSXISO, PSPISO and others.")
            FolderInput(t("Folder for the backups"), tool.folder, help: help, enabled: !tool.isBusy, canClear: !tool.lists.isEmpty) { _ in tool.look() }
            if tool.folder.folder != nil, let found = tool.found { NetServerSubfolders(tool: tool, found: found) }
        }
        if tool.isBusy, let job = tool.job {
            ProgressCard(job: job) { tool.cancel() }
        } else {
            PrimaryButton(t("Start sharing"), icon: .play, enabled: !tool.isStarted, isWide: true) { tool.start() }
            Hint(stayHere())
        }
        if let result = tool.result, !result.isEmpty { ResultCard(result: result) { tool.result = nil } }
    }
}

/// What the chosen folder has for the PS3.
private struct NetServerSubfolders: View {
    let tool: NetServerTool
    let found: [NetServerTool.Found]

    var body: some View {
        if found.isEmpty {
            Notice(t("This folder has none of these subfolders yet. Create them and copy your backups into them."), .info, palette.warn, palette.warnSoft) {
                LinkButton(t("Create the subfolders"), icon: .folderPlus, enabled: !tool.isBusy) { tool.createStructure() }
            }
        } else {
            let filled = found.filter { $0.count > 0 }
            NetServerStateLine(
                filled.isEmpty ? .info : .circleCheck, filled.isEmpty ? palette.warn : palette.ok,
                filled.isEmpty ? t("The subfolders are still empty. Copy your backups into them.") : Texts.listOf(filled.map { "\($0.name) (\($0.count))" })
            )
        }
    }
}

/// A sentence behind an icon that tells whether it is good.
private struct NetServerStateLine: View {
    private let icon: AppIcon
    private let color: Color
    private let text: String
    private let detail: String

    init(_ icon: AppIcon, _ color: Color, _ text: String, detail: String = "") {
        self.icon = icon
        self.color = color
        self.text = text
        self.detail = detail
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            IconView(icon, size: 18).foregroundStyle(color)
            VStack(alignment: .leading, spacing: 2) {
                NetServerText(text)
                if !detail.isEmpty { Hint(detail).monospacedDigit() }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct NetServerOptionsCard: View {
    let tool: NetServerTool

    var body: some View {
        let isFree = !tool.isBusy
        ExpandCard(t("Options"), summary: summary) {
            NumberInput(
                t("Port"), value: Binding { tool.port } set: { tool.changePort($0) }, help: t("webMAN MOD uses 38008 if nothing else is set."),
                error: (1024...65535).contains(tool.port ?? 0) ? nil : t("Enter a port from 1024 to 65535."), enabled: isFree
            )
            SwitchRow(t("Only the PS3 from the settings may connect"), isOn: Binding { tool.isOnlyForPs3 } set: { tool.restrict($0) }, enabled: isFree)
            if tool.isOnlyForPs3 { ConsoleField(state: tool.console, enabled: isFree) }
            SwitchRow(
                t("The PS3 may change files"), isOn: Binding { tool.allowsChanges } set: { tool.allowChanges($0) },
                help: t("Programs on the PS3 can copy files into the shared folders and delete them."), enabled: isFree
            )
            if tool.folder.folder != nil { SecondaryButton(t("Create the subfolders"), icon: .folderPlus, enabled: isFree) { tool.createStructure() } }
        }
    }

    private var summary: String {
        let port = t("Port")
        return Texts.listOf([
            "\(port) \(tool.port.map(String.init) ?? "?")",
            tool.isOnlyForPs3 ? t("Only the PS3 from the settings may connect") : nil,
            tool.allowsChanges ? t("The PS3 may change files") : nil,
        ])
    }
}

private struct NetServerListsCard: View {
    let tool: NetServerTool

    var body: some View {
        ExpandCard(t("Folder lists"), summary: tool.lists.summary()) {
            Hint(t("With these lists, folders from different drives appear as one folder on the PS3. The files stay where they are."))
            ForEach((tool.listed ?? []).groupedBy(\.list), id: \.key) { list, folders in
                VStack(alignment: .leading, spacing: 0) {
                    Heading(list)
                    ForEach(folders) { NetServerListRow(tool: tool, entry: $0) }
                }
            }
            SecondaryButton(t("Add folder"), icon: .folderPlus, enabled: !tool.isBusy) { tool.addToList() }
        }
    }
}

private struct NetServerListRow: View {
    let tool: NetServerTool
    let entry: NetServerTool.Listed

    var body: some View {
        HStack(spacing: 12) {
            IconView(.folder, size: 20).foregroundStyle(entry.problem == nil ? palette.fgDim : palette.warn)
            VStack(alignment: .leading, spacing: 1) {
                NetServerText(entry.place)
                if let problem = entry.problem { Text(problem).font(.footnote).foregroundStyle(palette.warn).fixedSize(horizontal: false, vertical: true) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            IconAction(.x, t("Remove from list"), enabled: !tool.isBusy) { tool.removeFromList(entry) }
        }
    }
}

// MARK: While the server runs

private struct NetServerRunningCard: View {
    let tool: NetServerTool
    let server: NetServer

    var body: some View {
        AppCard {
            HStack(spacing: 12) {
                IconPlate(.server, palette.ok, palette.okSoft)
                VStack(alignment: .leading, spacing: 2) {
                    Heading(t("The PS3 can use the shared folders"))
                    Hint(server.options.share.folder == nil ? t("Folder lists") : server.options.share.location, maxLines: 2)
                }
            }
            Notice(stayHere(), .info, palette.accentText, palette.accentSoft)
            if tool.addresses?.isEmpty == true {
                Notice(t("This device has no network connection. Connect it to the Wi-Fi network that the console uses."), .unplug, palette.warn, palette.warnSoft)
            }
            if !tool.missing.isEmpty { Notice(tool.missing.joined(separator: "\n"), .triangleExclamationPoint, palette.warn, palette.warnSoft) }
            ForEach(tool.addresses ?? [], id: \.self) { NetServerValue(label: t("IP address"), value: $0) }
            NetServerValue(label: t("Port"), value: String(server.port))
            NetServerTraffic(tool: tool)
            let isStopping = tool.job?.isStopping == true
            PrimaryButton(isStopping ? t("Stopping") : t("Stop sharing"), icon: .circleStop, enabled: !isStopping, isWide: true) { tool.cancel() }
        }
    }
}

/// Who is connected and how much it has read. This changes every second, so it is a view of its own.
private struct NetServerTraffic: View {
    let tool: NetServerTool

    var body: some View {
        if tool.clients.isEmpty {
            NetServerStateLine(.circle, palette.fgMuted, t("No console is connected at the moment."), detail: sent)
        } else {
            NetServerStateLine(.circleCheck, palette.ok, t("Connected: {0}", Texts.listOf(tool.clients)), detail: sent)
        }
    }

    private var sent: String {
        if tool.bytesSent == 0 { return "" }
        let speed = tool.speed > 0 && !tool.clients.isEmpty ? ByteSize.formatSpeed(Double(tool.speed)) : nil
        return Texts.listOf([t("Sent: {0}", ByteSize.format(tool.bytesSent)), speed])
    }
}

/// A value that the user types on the PS3. It is large, can be selected and has a button that copies it.
private struct NetServerValue: View {
    let label: String
    let value: String

    var body: some View {
        HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 0) {
                Text(label).font(.caption).foregroundStyle(palette.fgDim)
                Text(value).font(.title.weight(.semibold).monospacedDigit()).foregroundStyle(palette.fg).lineLimit(1).minimumScaleFactor(0.6).textSelection(.enabled)
                    .environment(\.layoutDirection, .leftToRight)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            CopyAction { value }
        }
        .padding(EdgeInsets(top: 6, leading: 14, bottom: 6, trailing: 4))
        .background(palette.bgSunken, in: .rect(cornerRadius: Metrics.controlCorner))
    }
}

/// What the user has to do in webMAN MOD, or what is next when it knows this device.
private struct NetServerSetupCard: View {
    let tool: NetServerTool

    var body: some View {
        CardSection(t("On the PS3")) {
            if case let .entered(name) = tool.setup {
                let text = t("webMAN MOD on the PS3 knows this device as {0}. After a scan for games the backups are on the XMB.", name)
                Notice(text, .circleCheck, palette.ok, palette.okSoft)
                if tool.isScanning {
                    HStack(spacing: 12) {
                        ProgressView()
                        Hint(t("Waiting for the PS3"))
                    }
                    .frame(minHeight: 46)
                } else {
                    SecondaryButton(t("Scan for games"), icon: .folderSync, isWide: true) { tool.scanGames() }
                }
                if let scan = tool.scan { NetServerText(scan) }
                SecondaryButton(t("Open webMAN MOD"), icon: .gamepad2, isWide: true) { AppHost.shared.openTool("ps3.webman") }
            } else {
                NetServerText(
                    t("Open the setup of webMAN MOD, turn on one of the network servers (net0 to net4) and enter the address and the port shown above. After a scan for games the backups are on the XMB.")
                )
                ConsoleField(state: tool.console) { tool.forgetSetup() }
                if tool.console.host.isEmpty {
                    Hint(t("With the address of the PS3 you can open the setup on this device and paste the address of the server."))
                } else {
                    if tool.setup == .missing { Hint(t("webMAN MOD answers, but this device is not in its setup yet.")) }
                    let hasAddress = tool.addresses?.isEmpty == false
                    SecondaryButton(t("Copy the address and open the setup"), icon: .externalLink, enabled: hasAddress, isWide: true) { tool.openSetup() }
                }
            }
        }
    }
}
