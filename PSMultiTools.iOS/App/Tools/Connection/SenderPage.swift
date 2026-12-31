import SwiftUI

/// The page of the package sender: the console, the packages and one button. Exactly one button has the color of the app, the one for the next step.
struct SenderPage: View {
    let tool: SenderTool
    @State private var width: CGFloat = 0
    @Environment(\.verticalSizeClass) private var height

    var body: some View {
        // On a phone the button stays at the bottom, so it is in reach with every number of packages. A tablet has room for it below the list.
        let isWide = width >= Metrics.widePage
        let hasBar = width > 0 && (!isWide || height == .compact)
        ToolPage(tool, hasPanel: false) {
            ConsoleCard(tool: tool)
            OnPage(isWide: false) { Packages(tool: tool, hasButton: !hasBar) }
            Options(tool: tool)
        } side: {
            OnPage(isWide: true) { Packages(tool: tool, hasButton: !hasBar) }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if hasBar {
                HStack(spacing: 0) {
                    if isWide { Color.clear.frame(maxWidth: .infinity, maxHeight: 1).allowsHitTesting(false) }
                    SendBar(tool: tool)
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onChange(of: tool.result?.id) { if tool.result?.isEmpty == false { tool.place.show(.result) } }
    }
}

/// A button in the color of the app when it is the next step, and a plain one before and after that.
private struct StepButton: View {
    let text: String
    let icon: AppIcon
    let isNext: Bool
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        if isNext { PrimaryButton(text, icon: icon, enabled: enabled, action: action) } else { SecondaryButton(text, icon: icon, enabled: enabled, action: action) }
    }
}

private struct ConsoleCard: View {
    let tool: SenderTool

    var body: some View {
        let status = tool.status
        CardSection(t("Console")) {
            ConsoleField(state: tool.console, enabled: !tool.isLocked, help: status == nil ? tool.preparation : "")
            if let status {
                Notice(status.text, status.isReady ? .circleCheck : .info, status.isReady ? palette.ok : palette.warn, status.isReady ? palette.okSoft : palette.warnSoft)
            }
            if tool.console.host.isEmpty {
                StepButton(text: t("Find consoles"), icon: .satelliteDish, isNext: tool.nextStep == .console, enabled: !tool.isLocked) { tool.findConsole() }
            } else {
                LinkButton(t("Check the installer"), icon: .plugZap, enabled: !tool.isLocked) { tool.check() }
            }
        }
        .part(.console, of: tool.place)
    }
}

/// The list, and everything that belongs to it.
private struct Packages: View {
    let tool: SenderTool
    let hasButton: Bool
    /// The user holds files over the card.
    @State private var isTarget = false

    var body: some View {
        let rows = tool.rows
        let first = tool.waiting.first?.id
        let help = t("Add .pkg files from this device, a USB drive or a network folder. The app sorts the game, its update and its add-ons for you.")
        CardSection(t("Packages"), help: rows.isEmpty ? help : "") {
            if tool.isSending {
                let text = t("Leave this app open and the screen on until the console has loaded everything. In the background, iOS can pause the transfer.")
                Notice(text, .smartphone, palette.accentText, palette.accentSoft)
            }
            ForEach(rows) { row in
                if row.id != rows.first?.id { RowDivider() }
                PackageRow(tool: tool, row: row, isFirst: row.id == first).part(.row(row.id), of: tool.place)
            }
            if tool.isReading {
                Hint(t("Reading the files"))
                JobBar(fraction: nil)
            }
            FlowRow {
                StepButton(text: t("Add files"), icon: .filePlus, isNext: tool.nextStep == .packages && !tool.isLocked, enabled: !tool.isReading) { tool.chooseFiles() }
                SecondaryButton(t("Add address"), icon: .link, enabled: !tool.isReading) { tool.askForAddress() }
            }
            ErrorText(tool.packagesError)
            if rows.contains(where: \.isFinished) { LinkButton(t("Clear finished"), icon: .listChecks) { tool.clearFinished() } }
        }
        .overlay { if isTarget { RoundedRectangle(cornerRadius: Metrics.corner).strokeBorder(palette.accent, lineWidth: 2) } }
        .onDrop(of: FileOpener.dropTypes, isTargeted: $isTarget) { tool.drop($0) }
        .part(.packages, of: tool.place)
        if hasButton { if tool.isBusy { AppCard { Transfer(tool: tool) } } else { SendButton(tool: tool) } }
        if let result = tool.result, !result.isEmpty { ResultCard(result: result) { tool.result = nil }.part(.result, of: tool.place) }
        if tool.hasLog { LogCard(log: tool.log) }
    }
}

/// A package with its picture, its progress and its buttons.
private struct PackageRow: View {
    let tool: SenderTool
    let row: SenderRow
    /// The first one that waits cannot move further up.
    let isFirst: Bool
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let content = row.item.content, progress = row.progress
        VStack(alignment: .leading, spacing: 8) {
            if textSize.isAccessibilitySize {
                HStack(spacing: 0) {
                    icon
                    Spacer(minLength: 12)
                    buttons
                }
                texts
            } else {
                HStack(spacing: 12) {
                    icon
                    texts
                    buttons
                }
            }
            if progress.state.isActive {
                let isAsking = progress.state == .asking
                let amount = Texts.listOf([progress.state == .paused ? t("Paused") : nil, progress.describe()])
                JobBar(fraction: isAsking || progress.loaded == 0 ? nil : progress.fraction)
                Hint(isAsking ? t("Asking the console to install the package") : amount).monospacedDigit()
            }
            if !progress.message.isEmpty {
                note(progress.message, progress.state == .failed ? palette.bad : palette.fgDim).textSelection(.enabled)
            } else if row.state == .waiting && content.isForPs5 && tool.console.console == .ps4 {
                note(t("The console does not accept this kind of package."), palette.warn)
            }
        }
        .padding(.vertical, 2)
    }

    private func note(_ text: String, _ color: Color) -> some View { Text(Texts.inOrder(text)).font(.footnote).foregroundStyle(color).fixedSize(horizontal: false, vertical: true) }

    private var icon: some View { GameIcon(row.item.content.icon, .package, size: 52) }

    private var texts: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(Texts.inOrder(row.item.content.title)).font(.subheadline.weight(.semibold)).foregroundStyle(palette.fg).lineLimit(2)
            Hint(details)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var details: String {
        let content = row.item.content
        let size = content.size > 0 ? ByteSize.format(content.size) : nil
        switch row.state {
        case .waiting: return Texts.listOf([content.kindText, size])
        case .asking, .loading, .paused: return content.kindText
        case .done: return Texts.listOf([t("Sent"), size])
        case .failed: return t("Failed")
        case .cancelled: return t("Canceled")
        }
    }

    private var buttons: some View {
        HStack(spacing: 0) {
            switch row.state {
            case .done: IconView(.circleCheck, size: 22).foregroundStyle(palette.ok).frame(width: 44, height: 44)
            case .failed, .cancelled: IconAction(.rotateCw, t("Try again")) { tool.retry(row) }
            case .loading: if row.item.canPause { IconAction(.pause, t("Pause")) { tool.pause(row) } }
            case .paused: IconAction(.play, t("Continue")) { tool.pause(row) }
            case .waiting: if !isFirst { IconAction(.arrowUp, t("Move up")) { tool.moveUp(row) } }
            case .asking: EmptyView()
            }
            if row.state != .done { IconAction(.x, row.state.isActive ? t("Cancel") : t("Remove from the list")) { tool.remove(row) } }
        }
    }
}

/// The main button, or the progress of the transfer, over the lower end of a page.
private struct SendBar: View {
    let tool: SenderTool

    var body: some View {
        Group {
            if tool.isBusy {
                Transfer(tool: tool)
                    .padding(14)
                    .background(palette.bgPopup, in: .rect(cornerRadius: Metrics.corner))
                    .overlay { RoundedRectangle(cornerRadius: Metrics.corner).strokeBorder(palette.lineStrong) }
                    .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
            } else {
                SendButton(tool: tool).background(palette.solid, in: .rect(cornerRadius: Metrics.controlCorner))
            }
        }
        .frame(maxWidth: Metrics.column)
        .padding(.horizontal, Metrics.edge)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        // The list fades out below the button.
        .background {
            LinearGradient(colors: [palette.solid.opacity(0), palette.solid], startPoint: .top, endPoint: .center).ignoresSafeArea(edges: .bottom).allowsHitTesting(false)
        }
    }
}

private struct SendButton: View {
    let tool: SenderTool

    var body: some View {
        let waiting = tool.waiting
        let size = waiting.reduce(0) { $0 + $1.item.content.size }
        let text = size == 0 ? t(mark("button", "Send packages")) : t(waiting.count, "Send {0} package ({1})", "Send {0} packages ({1})", waiting.count, ByteSize.format(size))
        PrimaryButton(text, icon: .send, enabled: tool.nextStep == .send && !tool.isReading && !tool.isLocked, isWide: true) { tool.send() }
    }
}

/// What the transfer does now, and the button that ends it. With several packages also the progress of all of them.
private struct Transfer: View {
    let tool: SenderTool
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        if let job = tool.job {
            let total = tool.total
            let isLoading = tool.rows.contains { $0.state.isActive }
            let title = total.map { t("Package {0} of {1}", $0.number, $0.count) } ?? (isLoading ? job.title : job.status)
            let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 12))
            VStack(alignment: .leading, spacing: 10) {
                layout {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Texts.inOrder(title)).font(.subheadline.weight(.semibold)).foregroundStyle(palette.fg).lineLimit(3)
                        if let total, !total.text.isEmpty { Hint(total.text).monospacedDigit() }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    SecondaryButton(job.isStopping ? t("Stopping") : t("Stop"), icon: .circleStop, enabled: !job.isStopping) { tool.cancel() }
                }
                // A single package shows its progress in its own line.
                if let total { JobBar(fraction: total.fraction) } else if !isLoading { JobBar(fraction: nil) }
            }
        }
    }
}

/// Settings that most people never need.
private struct Options: View {
    let tool: SenderTool

    var body: some View {
        let console = tool.console.console
        let automatic = console == .ps4 ? t("Remote Package Installer when it is open, otherwise GoldHEN") : t("The first installer that answers on the PS5")
        ExpandCard(t("Options"), summary: Texts.titled(t("Installer"), tool.installer?.label ?? t("Automatic"))) {
            ChoiceInput(
                t("Installer"), selected: Binding { tool.installer } set: { tool.installer = $0 }, choices: [nil] + InstallerKind.of(console),
                help: tool.installer?.help ?? automatic, enabled: !tool.isLocked
            ) { $0?.label ?? t("Automatic") }
            if console == .ps5 {
                Hint(t("Sends the receiver of the project pkg-sender to the ELF loader of the PS5. With it, the PS5 installs packages without etaHEN."))
                SecondaryButton(t("Start the receiver"), icon: .rocket, enabled: !tool.isLocked) { tool.startReceiver() }
            }
            NumberInput(
                t("Port of the web server"), value: Binding { tool.port } set: { tool.setPort($0) },
                help: t("The console downloads the package from a small web server in this program."), error: tool.portError, enabled: !tool.isLocked
            )
            SwitchRow(
                t("Download packages from the internet through this device"), isOn: Binding { tool.isRelaying } set: { tool.setRelaying($0) },
                help: t("For consoles without access to the internet. It applies to addresses that you add from now on.")
            )
        }
    }
}
