import SwiftUI

private let repositoryKey = "payload.repository"
private let branchKey = "payload.branch"

/// Builds two payloads with own settings in a GitHub repository of the user and restores the icons that "App titles" has changed.
@MainActor @Observable
final class PayloadBuilderTool: Tool {
    /// What the page does.
    enum Work: CaseIterable {
        case decrypter, titles, restore

        var title: String {
            switch self {
            case .decrypter: t("SELF decrypter")
            case .titles: t("App titles")
            case .restore: t("Restore original icons")
            }
        }

        var help: String {
            switch self {
            case .decrypter: t("Dumps decrypted programs and libraries of the PS5.")
            case .titles: t("Writes the name of each app on its icon on the home screen.")
            case .restore: t("Removes the names that \"App titles\" has written on the icons. This works over FTP and needs no build.")
            }
        }
    }

    static let sizes = 8...200

    private(set) var work = Work.decrypter
    var host = ""
    var port: Int?
    var toUsb = false
    var withSystem = false
    var fontSize: Int? = 60
    var place = TitlePlace.bottom
    var repository = AppHost.shared.settings.value(repositoryKey) ?? ""
    var branch = AppHost.shared.settings.value(branchKey) ?? "main"
    /// Only kept in memory, so it is gone when the app closes.
    var token = ""
    let console = ConsoleState(.ps5, port: .ftp)

    /// Fields show what is wrong after the first try.
    private(set) var isChecked = false

    override var page: AnyView { AnyView(PayloadBuilderPage(tool: self)) }

    func choose(_ value: Work) {
        if value == work { return }
        work = value
        isChecked = false
        result = nil
        log.clear()
    }

    // MARK: Checks

    private var cleanHost: String { host.trim() }

    var hostError: String? { cleanHost.isEmpty || HostNames.isValid(cleanHost) ? nil : t("Enter an IP address such as 192.168.0.10.") }

    var portError: String? { port.map(HostNames.isValidPort) ?? true ? nil : t("Enter a port from 1 to 65535.") }

    var sizeError: String? { fontSize.map(Self.sizes.contains) ?? false ? nil : t("Enter a number from {0} to {1}.", Self.sizes.lowerBound, Self.sizes.upperBound) }

    var repositoryError: String? { PayloadRepository.parseName(repository) == nil ? t("Enter the repository as owner/name.") : nil }

    var branchError: String? { branch.isBlank ? t("Enter a value.") : nil }

    var tokenError: String? { token.isBlank ? t("Enter a value.") : nil }

    var source: PayloadSource {
        if work == .titles { return AppTitleSource(fontSize: fontSize ?? Self.sizes.lowerBound, place: place) }
        return SelfDecrypterSource(host: cleanHost.nilIfEmpty, port: port, toUsb: toUsb, withSystem: withSystem)
    }

    // MARK: Jobs

    func build() {
        launch { [self] in
            isChecked = true
            let own = work == .titles ? [sizeError] : [hostError, portError]
            guard (own + [repositoryError, branchError, tokenError]).allSatisfy({ $0 == nil }), let name = PayloadRepository.parseName(repository) else { return }
            AppHost.shared.settings.setValue(repositoryKey, repository.trim())
            AppHost.shared.settings.setValue(branchKey, branch.trim())
            let payload = source, target = PayloadRepository(name: name, branch: branch.trim(), token: token.trim())
            let output = AppHost.shared.output
            // The page of the decrypter shows what the payload prints.
            let sender = AppHost.shared.tools.find(payload is SelfDecrypterSource ? "ps5.self" : "payload.sender")
            await perform(t("Building the payload")) { operation in
                let folder = try output.open().folder("Payloads")
                let archive: StorageFile
                do {
                    archive = try PayloadBuild(repository: target).run(payload, folder, folder.uniqueName(payload.downloadName), operation)
                } catch let error as PayloadBuildException {
                    let address = error.logAddress
                    let actions = address.isEmpty ? [] : [ResultAction(label: t("Open the build on GitHub"), icon: .globe) { FileActions.browse(address) }]
                    return ToolResult(error.message, state: .bad, actions: actions)
                }
                let content = try folder.folder(folder.uniqueName(FileNames.stem(archive.name), isFolder: true))
                _ = try ArchiveExtractor.extract(archive, content, operation)
                quietly { try archive.delete() }
                let program = try content.walk(operation).lazy.compactMap { $0.entry as? StorageFile }.first { FileNames.ending($0.name) == ".elf" }
                var actions: [ResultAction] = []
                if let program, let sender { actions.append(ResultAction(label: t("Send to the PS5"), icon: sender.icon) { AppHost.shared.openTool(sender.id, [program]) }) }
                return ToolResult(t("The payload was built and downloaded."), files: [content], actions: actions)
            }
        }
    }

    func restore() {
        launch { [self] in
            guard let address = console.require()?.ftp else { return }
            let dialogs = AppHost.shared.dialogs
            await perform(t("Restoring icons"), kind: .console) { operation in
                try operation.begin(t("Connecting to the PS5"))
                // Without `guarded`: after "Cancel" the connection still has to remove the unfinished file.
                return try use(ConsoleFtp.connectToAny(address, operation)) { ftp in
                    try operation.begin(t("Looking for icons"))
                    let icons = try OriginalIcons.find(ftp, operation)
                    if icons.isEmpty { throw UserException(t("There are no original icons in /user/appmeta on the console.")) }
                    let question = t(
                        icons.count, "The icon0.png file of {0} app in /user/appmeta will be replaced by its original picture.",
                        "The icon0.png files of {0} apps in /user/appmeta will be replaced by their original pictures.", icons.count
                    )
                    let isAllowed = try dialogs.ask(operation) { await $0.confirm(t("Restore the icons?"), question, t("Restore")) }
                    return isAllowed ? ToolResult(try OriginalIcons.restore(ftp, icons, operation)) : ToolResult(t("Nothing was changed."), state: .warning)
                }
            }
        }
    }
}

private struct PayloadBuilderPage: View {
    let tool: PayloadBuilderTool

    var body: some View {
        ToolPage(tool) {
            AppCard {
                ChipChoice(selected: Binding { tool.work } set: { tool.choose($0) }, choices: PayloadBuilderTool.Work.allCases, enabled: !tool.isBusy) { $0.title }
                Hint(tool.work.help)
                switch tool.work {
                case .decrypter: DecrypterFields(tool: tool)
                case .titles: TitleFields(tool: tool)
                case .restore:
                    ConsoleField(state: tool.console, enabled: !tool.isBusy)
                    PrimaryButton(t("Restore icons"), icon: .rotateCcw, enabled: !tool.isBusy, isWide: true) { tool.restore() }
                }
            }
            if tool.work != .restore { BuildCard(tool: tool) }
        }
    }
}

private struct DecrypterFields: View {
    @Bindable var tool: PayloadBuilderTool

    var body: some View {
        ChoiceInput(t("Save the files to"), selected: $tool.toUsb, choices: [false, true], enabled: !tool.isBusy) {
            $0 ? t("USB drive (/mnt/usb0/PS5)") : t("Internal storage (/data/dump)")
        }
        SwitchRow(t("Also dump kernel files and system libraries"), isOn: $tool.withSystem, enabled: !tool.isBusy)
        TextInput(
            t("Computer that receives the messages"), text: $tool.host, placeholder: "192.168.0.10", help: t("Empty: the address in the source is kept."),
            error: tool.isChecked ? tool.hostError : nil, enabled: !tool.isBusy, isCode: true, keyboard: .URL
        )
        NumberInput(t("Port on this computer"), value: $tool.port, help: t("Empty: the port in the source is kept."), error: tool.isChecked ? tool.portError : nil, enabled: !tool.isBusy)
    }
}

private struct TitleFields: View {
    @Bindable var tool: PayloadBuilderTool

    var body: some View {
        NumberInput(t("Font size"), value: $tool.fontSize, error: tool.sizeError, enabled: !tool.isBusy)
        Hint(t("Position of the name"))
        ChipChoice(selected: $tool.place, choices: TitlePlace.allCases, enabled: !tool.isBusy) { $0.label }
    }
}

private struct BuildCard: View {
    @Bindable var tool: PayloadBuilderTool

    var body: some View {
        let payload = tool.source
        CardSection(t("Build on GitHub")) {
            Hint(t(
                "The repository has to contain {0} and the workflow .github/workflows/{1}. The settings are saved there as a commit, then GitHub Actions builds the payload.",
                payload.sourcePath, payload.workflow
            ))
            TextInput(
                t("Repository"), text: $tool.repository, placeholder: "owner/name", error: tool.isChecked ? tool.repositoryError : nil, enabled: !tool.isBusy, isCode: true, keyboard: .URL
            )
            TextInput(t("Branch"), text: $tool.branch, error: tool.isChecked ? tool.branchError : nil, enabled: !tool.isBusy, isCode: true, keyboard: .URL)
            PasswordInput(
                t("Access token"), text: $tool.token,
                help: t("Needs the rights to read and write contents and actions of this repository. It is only sent to GitHub and forgotten when the program closes."),
                error: tool.isChecked ? tool.tokenError : nil, enabled: !tool.isBusy
            )
            OutputRow(enabled: !tool.isBusy)
            PrimaryButton(t("Build payload"), icon: .hammer, enabled: !tool.isBusy, isWide: true) { tool.build() }
        }
    }
}
