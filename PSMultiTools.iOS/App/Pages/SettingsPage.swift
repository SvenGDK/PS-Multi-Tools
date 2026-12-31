import SwiftUI

struct SettingsPage: View {
    var body: some View {
        PageFrame(t("Settings")) {
            ScrollContent {
                Hint(t("Changes are saved immediately."))
                AppearanceCard()
                CardSection(t("Console addresses"), help: t("Used by all tools that connect to a console. The IP address is shown in the network settings of the console.")) {
                    ForEach(ConsoleInfo.connected, id: \.self) { console in
                        if console != ConsoleInfo.connected[0] { RowDivider() }
                        ConsoleAddressFields(console: console)
                    }
                }
                CardSection(t("Files")) { OutputRow() }
                DataFilesCard()
                DownloadsCard()
                SpaceCard()
                CardSection(t("About")) { CardRow(t("About PS Multi Tools"), t("Version, updates, help and licenses"), .info, inset: 0) { AppHost.shared.navigator.open(.about) } }
            }
        }
    }
}

private struct AppearanceCard: View {
    /// The guide in the language of the app.
    private static var translations: String {
        let language = Texts.current
        return "https://github.com/SvenGDK/PS-Multi-Tools/blob/main/Docs/\(language == .english ? "" : language.code + "/")Translations.md"
    }

    var body: some View {
        let store = AppHost.shared.settings
        CardSection(t("Appearance and system")) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 10)], spacing: 10) {
                ForEach(ThemeChoice.allCases) { choice in ThemeTile(choice: choice, isSelected: store.current.theme == choice) { store.update { $0.theme = choice } } }
            }
            Hint(store.current.theme.description)
            ChoiceInput(t("Language"), selected: Binding { Language.find(store.current.language) } set: { language in
                Languages.choose(store, language)
                AppHost.shared.onLanguageChanged()
            }, choices: [nil] + Language.all) { $0?.name ?? t("Automatic") }
            LinkButton(t("Improve the translation"), icon: .externalLink) { FileActions.browse(Self.translations) }
            CardRow(t("Notifications and permissions"), t("Opens the page of this app in the iOS settings"), .bell, trailing: .externalLink, inset: 0) { FileActions.browse(UIApplication.openSettingsURLString) }
        }
    }
}

/// A small picture of the app in the colors of a theme.
private struct ThemeTile: View {
    let choice: ThemeChoice
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        let colors = choice.palette(isSystemDark: AppHost.shared.isSystemDark)
        Button(action: action) {
            VStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 5) {
                        Circle().fill(colors.accent).frame(width: 10, height: 10)
                        Capsule().fill(colors.fgDim).frame(width: 26, height: 5)
                    }
                    ForEach(0..<2, id: \.self) { _ in RoundedRectangle(cornerRadius: 4).fill(colors.bgCard).frame(height: 12) }
                }
                .padding(8)
                .frame(height: 62)
                .background(colors.background, in: .rect(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(isSelected ? palette.accent : palette.lineStrong, lineWidth: isSelected ? 2 : 1) }
                HStack(spacing: 4) {
                    if isSelected { IconView(.circleCheck, size: 14) }
                    Text(choice.label).font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
                }
                .foregroundStyle(isSelected ? palette.accentText : palette.fgDim)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(choice.label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct DownloadsCard: View {
    @State private var server = AppHost.shared.settings.current.downloadServer

    var body: some View {
        let store = AppHost.shared.settings
        CardSection(t("Downloads")) {
            TextInput(
                t("Download server"),
                text: Binding { server } set: { value in
                    server = value
                    if value.isBlank || Web.isAddress(value.trim()) { store.update { $0.downloadServer = value.trim() } }
                },
                placeholder: "https://",
                help: t("Used for older firmware and files that have no official page. Leave it empty to use the server of this build."),
                error: server.isBlank || Web.isAddress(server.trim()) ? nil : t("Enter an address that starts with http:// or https://."),
                isCode: true,
                keyboard: .URL
            )
            SwitchRow(t("Check for new versions of PS Multi Tools at startup"), isOn: Binding { store.current.checksForUpdates } set: { value in store.update { $0.checksForUpdates = value } })
            SwitchRow(t("Download missing covers from the internet"), isOn: Binding { store.current.loadsCovers } set: { value in store.update { $0.loadsCovers = value } })
        }
    }
}

private struct SpaceCard: View {
    @State private var size = 0

    var body: some View {
        CardSection(t("Storage space")) {
            Hint(t("Covers and temporary files: {0}", ByteSize.format(size)))
            SecondaryButton(t("Delete temporary files"), icon: .trash, enabled: size > 0 && AppHost.shared.jobs.running.isEmpty) {
                Task {
                    size = await inBackground {
                        TemporaryFiles.deleteAll()
                        return TemporaryFiles.size
                    }
                }
            }
        }
        .task { size = await inBackground { TemporaryFiles.size } }
    }
}
