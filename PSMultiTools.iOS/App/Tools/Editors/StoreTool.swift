import SwiftUI

/// Shows the PlayStation Store entry of a package: picture, text, category and product code.
@MainActor @Observable
final class StoreTool: Tool {
    @ObservationIgnored private let store = StorePage()
    private(set) var contentId = ""
    /// The language and country of the chosen store, for example "en-us".
    private(set) var locale = StorePage.stores[0].locale
    private(set) var entry: StoreEntry?
    private(set) var picture: CGImage?
    /// The look up was asked for without a usable content ID.
    private(set) var isMissing = false

    override var page: AnyView { AnyView(StoreToolPage(tool: self)) }

    override func open(_ files: [StorageEntry]) {
        guard let file = files.onlyFiles.first else { return }
        launch {
            let found = await self.load(t("Reading the package")) { _ in
                try use(Ps4Package.open(file)) { package in (id: package.contentId, title: try package.readSfo()?.text("TITLE") ?? "") }
            }
            if let found { self.show(found.id, found.title.nilIfEmpty ?? file.name) }
        }
    }

    func choosePackage() {
        launch { if let file = await AppHost.shared.pickers.file(["pkg"]) { self.open([file]) } }
    }

    /// Takes over what the user types. The store follows a complete content ID.
    func type(_ text: String) {
        contentId = text.uppercased()
        if !StorePage.isContentId(contentId.trim()) { return }
        locale = StorePage.storeFor(contentId).locale
        isMissing = false
    }

    func choose(_ locale: String) {
        self.locale = locale
        if entry != nil || result != nil { look() }
    }

    /// Looks up a content ID in the store of its region.
    private func show(_ id: String, _ title: String) {
        contentId = id.trim()
        isMissing = false
        entry = nil
        if !StorePage.isContentId(contentId) {
            result = ToolResult(StorePage.missingContentId(title), state: .warning)
            return
        }
        locale = StorePage.storeFor(contentId).locale
        look()
    }

    func look() {
        let id = contentId.trim(), store = store
        isMissing = !StorePage.isContentId(id)
        guard !isMissing, let place = StorePage.stores.first(where: { $0.locale == locale }) else { return }
        entry = nil
        picture = nil
        launch {
            let found = await self.load(t("Asking the PlayStation Store")) { operation -> (StoreEntry, CGImage?) in
                let entry = try store.find(id, place, operation: operation)
                // The entry is worth showing without its picture, too.
                let picture = (try? store.findPicture(entry, operation: operation)).flatMap { Bitmaps.decode($0, 512) }
                return (entry, picture)
            }
            if let (entry, picture) = found { (self.entry, self.picture) = (entry, picture) }
        }
    }
}

private struct StoreToolPage: View {
    let tool: StoreTool

    var body: some View { PageFrame(tool.info.name) { StoreColumns(tool: tool) } }
}

/// Wide pages show the entry beside the question as soon as there is one.
private struct StoreColumns: View {
    let tool: StoreTool
    @Environment(\.pageWidth) private var width

    var body: some View {
        let isWide = width >= Metrics.widePage && (tool.entry != nil || tool.hasPanel)
        ScrollViewReader { reader in
            HStack(alignment: .top, spacing: 0) {
                ScrollContent(maxWidth: isWide ? .infinity : Metrics.column, trailing: isWide ? Metrics.gap / 2 : Metrics.edge) {
                    Hint(tool.info.summary)
                    StoreQuestion(tool: tool)
                    if !isWide { StoreAnswer(tool: tool) }
                }
                if isWide { ScrollContent(maxWidth: .infinity, leading: Metrics.gap / 2) { StoreAnswer(tool: tool) } }
            }
            .onChange(of: tool.entry?.address) { if tool.entry != nil { show("entry", .top, reader) } }
            .onChange(of: tool.result?.id) { if tool.result?.isEmpty == false { show("panel", .bottom, reader) } }
        }
    }

    /// The new part gets its size with the next frame.
    private func show(_ part: String, _ anchor: UnitPoint, _ reader: ScrollViewProxy) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { withAnimation(.snappy) { reader.scrollTo(part, anchor: anchor) } }
    }
}

private struct StoreQuestion: View {
    let tool: StoreTool

    var body: some View {
        let contentId = Binding { tool.contentId } set: { tool.type($0) }
        let locale = Binding { tool.locale } set: { tool.choose($0) }
        AppCard {
            EditorInput(
                t("Content ID"), text: contentId, placeholder: "UP0000-CUSA00000_00-…", help: t("Every PS4 package has one."),
                error: tool.isMissing ? t("Enter a content ID such as IV9999-NPXS12345_00-XXXXXXXXXXXXXXXX.") : nil, enabled: !tool.isBusy
            )
            LinkButton(t("Read it from a PS4 package"), icon: .package, enabled: !tool.isBusy) { tool.choosePackage() }
            ChoiceInput(
                t("Store"), selected: locale, choices: StorePage.stores.map(\.locale), help: t("A product is only sold in the stores of its region."), enabled: !tool.isBusy
            ) { locale in StorePage.stores.first { $0.locale == locale }?.name ?? "" }
            PrimaryButton(t("Look up"), icon: .search, enabled: !tool.isBusy, isWide: true) {
                Keyboard.close()
                tool.look()
            }
        }
    }
}

private struct StoreAnswer: View {
    let tool: StoreTool

    var body: some View {
        JobPanel(tool: tool).id("panel")
        if let entry = tool.entry { StoreEntryCard(entry: entry, picture: tool.picture).id("entry") }
    }
}

private struct StoreEntryCard: View {
    let entry: StoreEntry
    let picture: CGImage?

    var body: some View {
        AppCard {
            HStack(spacing: 14) {
                SquareIcon(picture: picture, fallback: .image, size: 84)
                VStack(alignment: .leading, spacing: 4) {
                    Text(Texts.inOrder(entry.name)).font(.title3.weight(.semibold)).foregroundStyle(palette.fg).textSelection(.enabled)
                    Hint([entry.category, entry.price].filter { !$0.isEmpty }.joined(separator: "  "))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            DetailList(rows: details)
            if !entry.description.isEmpty {
                Text(entry.description).font(.subheadline).foregroundStyle(palette.fgDim).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
            }
            FlowRow(spacing: 10) {
                SecondaryButton(t("Open in browser"), icon: .externalLink) { FileActions.browse(entry.address) }
                if !entry.sku.isEmpty { SecondaryButton(t("Copy product code"), icon: .copy) { FileActions.copy(entry.sku) } }
            }
        }
    }

    private var details: [DetailRow] {
        let details = Details()
        details.add(t("Product code"), entry.sku)
        details.add(t("Platforms"), entry.platforms)
        details.add(t("Release date"), entry.released)
        details.add(t("Publisher"), entry.publisher)
        details.add(t("Genres"), entry.genres)
        details.add(t("Languages"), entry.languages)
        return details.rows
    }
}
