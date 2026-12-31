import SwiftUI

/// Finds the consoles in the network and saves their addresses for all tools.
@MainActor @Observable
final class FinderTool: Tool {
    @ObservationIgnored let finder = FinderState()

    override var page: AnyView { AnyView(FinderPage(tool: self)) }

    /// The first search starts by itself.
    override func onShown() { if !finder.hasRun { finder.start() } }

    override func onHidden() { finder.stop() }

    /// The address is saved for the console, or for every console when the device does not say what it is.
    func isUsed(_ item: FoundConsole) -> Bool {
        AppHost.shared.settings.current.consoles.contains { $0.value.host == item.address && (item.console == nil || $0.key == item.console?.rawValue) }
    }

    func use(_ item: FoundConsole) {
        launch {
            let host = AppHost.shared
            var console = item.console
            if console == nil {
                let choices = ConsoleInfo.connected.map(ConsoleInfo.of).map { DialogChoice(value: $0.id, title: $0.name, text: $0.fullName) }
                console = await host.dialogs.choose(t("Which console is {0}?", item.address), choices)
            }
            guard let console else { return }
            var address = host.settings.current.console(console)
            address.host = item.address
            host.settings.setConsole(console, address)
            host.settings.update { $0.lastConsole = console }
            host.toast(t("{0} is the address of your {1} now.", item.address, ConsoleInfo.of(console).name))
        }
    }
}

private struct FinderPage: View {
    let tool: FinderTool

    var body: some View {
        let finder = tool.finder
        ToolPage(tool) {
            AppCard {
                if finder.isRunning || finder.hasRun { FinderStatus(finder: finder) } else { Hint(t("This device and the consoles have to use the same network.")) }
                if finder.isRunning {
                    SecondaryButton(t("Stop"), icon: .circleStop) { finder.stop() }
                } else {
                    PrimaryButton(finder.hasRun ? t("Search again") : t("Search"), icon: .satelliteDish) { finder.start() }
                }
            }
            ForEach(finder.found, id: \.address) { FoundCard(tool: tool, item: $0) }
        }
    }
}

private struct FoundCard: View {
    let tool: FinderTool
    let item: FoundConsole

    var body: some View {
        let isUsed = tool.isUsed(item)
        AppCard {
            HStack(spacing: 14) {
                ConsolePicture(console: item.console)
                VStack(alignment: .leading, spacing: 2) {
                    Heading(item.title)
                    Hint(item.details)
                }
            }
            FlowRow {
                SecondaryButton(isUsed ? t("Saved address") : t("Use this address"), icon: isUsed ? .check : .save, enabled: !isUsed) { tool.use(item) }
                if isUsed && item.console == .ps5 { SecondaryButton(t("Port check"), icon: .network) { AppHost.shared.openTool("ps5.ports") } }
            }
        }
    }
}
