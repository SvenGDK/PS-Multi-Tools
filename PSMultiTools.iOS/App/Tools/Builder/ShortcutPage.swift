import SwiftUI

struct ShortcutPage: View {
    @Bindable var tool: ShortcutTool
    /// The project that opens as soon as the list is closed. Its question could not appear before.
    @State private var next: ShortcutForm?

    var body: some View {
        ScrollViewReader { reader in
            ToolPage(tool) {
                OnPage(isWide: false) { ShortcutPreview(tool: tool) }
                AppCard { ShortcutTarget(tool: tool) }
                ShortcutParts(tool: tool)
                ExpandCard(t("Details"), summary: Texts.listOf([tool.form.contentId, tool.form.version]), isOpenAtFirst: tool.isChecked) { ShortcutDetails(tool: tool) }
                    .id(tool.openings)
                AppCard {
                    OutputRow(enabled: !tool.isBusy)
                    Hint(t("The files go into the folder {0}.", packages))
                    PrimaryButton(t("Build package"), icon: .packagePlus, enabled: !tool.isBusy, isWide: true) { tool.build() }
                }
            } side: {
                OnPage(isWide: true) { ShortcutPreview(tool: tool) }
            } actions: {
                if !tool.projects.isEmpty { BarAction(.folderOpen, t("Open project")) { tool.isListShown = true }.disabled(tool.isBusy) }
                BarAction(.filePlus, t("New project")) { tool.startNew() }.disabled(tool.isBusy)
            }
            // Another project starts at the top again.
            .id(tool.starts)
            .onChange(of: tool.wrong) {
                guard let wrong = tool.wrong else { return }
                tool.wrong = nil
                Keyboard.close()
                // The card with the details opens with the next frame.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { withAnimation(.snappy) { reader.scrollTo(ShortcutInput.idOf(wrong), anchor: .center) } }
            }
        }
        .window(isPresented: $tool.isListShown, onDismiss: openNext) { ShortcutProjects(tool: tool) { next = $0 } }
    }

    private func openNext() {
        let project = next
        next = nil
        if let project { tool.open(project) }
    }
}

/// The home screen with the pictures of the user.
private struct ShortcutPreview: View {
    let tool: ShortcutTool
    @State private var icon: CGImage?
    @State private var background: CGImage?

    var body: some View {
        HomeScreenPreview(form: tool.form, icon: icon, background: background, enabled: !tool.isBusy) { tool.pick($0, fromPhotos: $1) }
            .task(id: tool.form.icon) { icon = await tool.picture(tool.form.icon, 512, 512) }
            .task(id: tool.form.background) { background = await tool.picture(tool.form.background, 1920, 1080) }
    }
}

/// Title, area and what the shortcut opens.
private struct ShortcutTarget: View {
    let tool: ShortcutTool

    var body: some View {
        let form = tool.form
        ShortcutInput(tool: tool, field: .title, label: t("Title"), path: \.title, placeholder: t("My app"), isCode: false, most: 127)
        VStack(alignment: .leading, spacing: 6) {
            Hint(t("Show in"))
            ChipChoice(selected: Binding { form.isMedia } set: { isMedia in tool.edit { $0.isMedia = isMedia } }, choices: [false, true], enabled: !tool.isBusy) {
                $0 ? t(mark("area of the PS5 home screen", "Media")) : t(mark("area of the PS5 home screen", "Games"))
            }
        }
        ChoiceInput(t("What it opens"), selected: Binding { form.kind } set: { tool.choose($0) }, choices: ShortcutForm.Kind.allCases, enabled: !tool.isBusy) { $0.label }
        switch form.kind {
        case .web: ShortcutInput(tool: tool, field: .web, label: t("Address"), path: \.web, placeholder: "https://example.org", isAddress: true)
        case .homebrew:
            ShortcutInput(
                tool: tool, field: .program, label: t("Program on the console"), path: \.program, help: t("The websrv payload has to be running on the console."),
                placeholder: "/data/homebrew/App/app.elf", isAddress: true
            )
            ShortcutInput(tool: tool, label: t("Arguments"), path: \.arguments, placeholder: t("Empty: none"))
        case .system:
            let page = Binding { form.page } set: { page in tool.edit { $0.page = page } }
            ChoiceInput(t("Page"), selected: page, choices: ShortcutForm.SystemPage.allCases, enabled: !tool.isBusy) { $0.label }
        case .other:
            ShortcutInput(tool: tool, field: .other, label: t("Address or action"), path: \.other, placeholder: ShortcutForm.SystemPage.debugSettings.link, isAddress: true)
        }
    }
}

private struct ShortcutDetails: View {
    let tool: ShortcutTool

    var body: some View {
        let form = tool.form
        ShortcutInput(
            tool: tool, field: .contentId, label: t("Content ID"), path: \.contentId,
            help: t("Every app on the console needs its own content ID. The nine characters after the hyphen are the title ID."), isNewIdOffered: true
        )
        ShortcutInput(tool: tool, field: .version, label: t("Version"), path: \.version)
        ShortcutInput(tool: tool, field: .firmware, label: t("Required firmware"), path: \.firmware, placeholder: t("Any"))
        SwitchRow(t("Keep data of the web page (HTTP cache)"), isOn: Binding { form.usesHttpCache } set: { isOn in tool.edit { $0.usesHttpCache = isOn } }, enabled: !tool.isBusy)
        SwitchRow(t("More power for the page (Twin Turbo)"), isOn: Binding { form.isTwinTurbo } set: { isOn in tool.edit { $0.isTwinTurbo = isOn } }, enabled: !tool.isBusy)
    }
}

private struct ShortcutInput: View {
    let tool: ShortcutTool
    /// The place for an error, nil for an input that cannot be wrong.
    var field: ShortcutForm.Field?
    let label: String
    let path: WritableKeyPath<ShortcutForm, String>
    var help = ""
    var placeholder = ""
    var isCode = true
    /// Nobody types a long address on a phone when it is in the clipboard.
    var isAddress = false
    var isNewIdOffered = false
    /// Most letters.
    var most = Int.max

    var body: some View {
        let text = Binding { tool.form[keyPath: path] } set: { new in tool.edit { $0[keyPath: path] = String(new.prefix(most)) } }
        let error = field.flatMap { tool.errors[$0] }
        EditorInput(label, text: text, placeholder: placeholder, help: help, error: error, enabled: !tool.isBusy, isCode: isCode, keyboard: isAddress ? .URL : .default) { _ in
            if isAddress { PasteAction(text, enabled: !tool.isBusy) }
            if isNewIdOffered { IconAction(.refreshCw, t("New content ID"), enabled: !tool.isBusy) { tool.renewContentId() } }
        }
        .id(field.map(Self.idOf) ?? label)
    }

    static func idOf(_ field: ShortcutForm.Field) -> String { String(describing: field) }
}

/// The pictures and the sound of the shortcut.
private struct ShortcutParts: View {
    let tool: ShortcutTool

    var body: some View {
        CardSection(t("Pictures and music")) {
            picture(.icon, t("Icon"), t("Saved as PNG with 512 x 512 pixels."))
            picture(.background, t("Background"), t("Best with 3840 x 2160 pixels."))
            FileInput(
                t("Music"), tool.state(.music), help: t("An AT9 file such as snd0.at9 in the folder sce_sys of a game. It plays on the home screen."), enabled: !tool.isBusy,
                canClear: true, endings: ["at9"]
            ) { tool.choose(.music, $0) }
        }
    }

    private func picture(_ part: ShortcutTool.Part, _ label: String, _ help: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            FileInput(label, tool.state(part), help: help, enabled: !tool.isBusy, canClear: true, endings: ShortcutTool.pictures) { tool.choose(part, $0) }
            LinkButton(t("Photos"), icon: .images, enabled: !tool.isBusy) { tool.pick(part, fromPhotos: true) }
        }
    }
}

/// The shortcuts that the user has built or saved.
private struct ShortcutProjects: View {
    let tool: ShortcutTool
    let onOpen: (ShortcutForm) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        EditorSheet(t("Open project")) {
            ListCard {
                ForEach(Array(tool.projects.enumerated()), id: \.element.contentId) { i, project in
                    if i > 0 { RowDivider() }
                    HStack(spacing: 0) {
                        ListRow(project.shownTitle, text: project.target, leading: { ShortcutIcon(tool: tool, project: project) }, action: {
                            onOpen(project)
                            dismiss()
                        })
                        IconAction(.trash, t("Remove")) { tool.remove(project) }.padding(.trailing, 6)
                    }
                }
            }
        }
    }
}

private struct ShortcutIcon: View {
    let tool: ShortcutTool
    let project: ShortcutForm
    @State private var picture: CGImage?

    var body: some View {
        Group {
            if let picture {
                SquareIcon(picture: picture, fallback: tool.info.icon, size: 44)
            } else {
                IconPlate(tool.info.icon, palette.accentText, palette.accentSoft, size: 44)
            }
        }
        .task(id: project.icon) { picture = await tool.picture(project.icon, 176, 176) }
    }
}
