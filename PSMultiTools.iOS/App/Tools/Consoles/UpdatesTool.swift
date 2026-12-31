import SwiftUI

private let packageSender = "ps5.pkg-sender"
private let addressesKey = "ps5.patches.addresses"
private let namesKey = "ps5.patches.names"

/// Finds official game updates on prosperopatches.com, loads their packages and joins their parts.
@MainActor @Observable
final class UpdatesTool: Ps5FilesTool {
    @ObservationIgnored let updates = GameUpdates()
    let downloads: UpdateDownloads
    @ObservationIgnored private var following: Closeable?

    private(set) var state = UpdatesState()
    /// The packages of the list by their update.
    private(set) var sets: [UpdateSet] = []

    var searchText = "" { didSet { searchError = nil } }
    private(set) var searchError: String?
    private(set) var searching: Operation?
    private(set) var cover: [UInt8]?
    /// Names of the found games by their title ID.
    private(set) var names: [String: String] = [:]

    private(set) var visit = SiteVisit(UpdateSite.address) { _ in false }
    var isSiteOpen = false
    /// The update that the page moves to, "" for the start of the list.
    var target: String?
    /// What the last tap on the site has done, nil before the first one.
    private(set) var message: String?
    var loadsAtOnce = false

    var pasted = "" { didSet { pasteError = nil } }
    private(set) var pasteError: String?

    /// The update of the last merge. Progress and result stand below it.
    private(set) var merged: String?
    @ObservationIgnored private var measured: Set<Int> = []
    @ObservationIgnored private var isScanning = false

    override var page: AnyView { AnyView(UpdatesPage(tool: self)) }

    override init(_ info: ToolInfo) {
        downloads = UpdateDownloads(info.id, updates)
        super.init(info)
        visit = newVisit(UpdateSite.address)
        // iOS can end the app at any time. The packages of the list are still there after the next start.
        let settings = AppHost.shared.settings
        settings.value(addressesKey)?.lines().forEach { updates.addAddress($0) }
        for line in settings.value(namesKey)?.lines() ?? [] { names[line.substringBefore(" ")] = line.substringAfter(" ") }
        downloads.onChange = { [weak self] in
            guard let self else { return }
            keepList()
            launch { await self.scan() }
        }
        following = updates.state.follow { [weak self] in self?.take($0) }
    }

    private func take(_ next: UpdatesState) {
        state = next
        sets = UpdateSet.of(next.items)
    }

    private func newVisit(_ address: String) -> SiteVisit { SiteVisit(address) { [weak self] in self?.take($0) ?? false } }

    override func onShown() {
        launch { [self] in
            await scan()
            await measure(updates.state.value.items)
        }
    }

    // MARK: Search

    /// Looks for the updates of a game or package on this device.
    override func open(_ files: [StorageEntry]) { if let first = files.first { launch { [self] in await findFor(first) } } }

    func choosePackage() { launch { [self] in if let file = await AppHost.shared.pickers.file(["pkg"]) { await findFor(file) } } }

    /// Looks for the updates of a title.
    func search(_ titleId: String) {
        searchText = titleId
        search()
    }

    func search() {
        Keyboard.close()
        launch { [self] in await find() }
    }

    private func findFor(_ source: StorageEntry) async {
        let updates = updates
        do {
            searchText = try await inBackgroundThrowing { try updates.titleIdOf(source) }
        } catch {
            // iOS hands over one part of an update without the others. Then the name of the file tells the game.
            guard let titleId = UpdatePackage.parse(source.name)?.titleId else {
                searchError = describe(error)
                return
            }
            searchText = titleId
        }
        await find()
    }

    private func find() async {
        let before = searching, operation = Operation()
        searching = operation
        searchError = nil
        cover = nil
        let updates = updates, text = searchText, toolId = info.id
        do {
            let title = try await inBackgroundThrowing {
                before?.cancel()
                return try updates.search(text, operation)
            }
            names[title.titleId] = title.name
            visit = newVisit(updates.state.value.page ?? UpdateSite.address)
            let picture = await inBackground { Self.coverOf(title, toolId) }
            if searching === operation { cover = picture }
        } catch is CancellationException {
            // The user has started another search.
        } catch {
            if searching === operation { searchError = describe(error) }
        }
        if searching === operation { searching = nil }
    }

    /// The page is complete without a cover, so an error only goes to the log.
    private nonisolated static func coverOf(_ title: UpdateTitle, _ toolId: String) -> [UInt8]? {
        do {
            return try title.coverUrl.flatMap { try Web.bytes($0) }
        } catch {
            AppLog.info(toolId, "No cover for \(title.titleId)", error)
            return nil
        }
    }

    // MARK: The list

    func openSite() {
        message = nil
        isSiteOpen = true
    }

    func showDownloads() {
        target = ""
        isSiteOpen = false
    }

    /// Takes over the address of a package from the site. False when it leads to something else.
    private func take(_ address: String) -> Bool {
        replaceVersion(address)
        guard let item = updates.addAddress(address) else { return false }
        message = messageFor(item)
        added([item])
        return true
    }

    private func messageFor(_ item: UpdateItem) -> String {
        item.file == nil ? updates.state.value.message : t("{0} is already on this device. Delete it first if you want another version.", item.fileName)
    }

    /// The packages of all versions of a game have the same names. The last chosen one counts, as long as the other one is not on its way.
    private func replaceVersion(_ address: String) {
        guard let name = UpdateSite.packageName(address), let known = updates.state.value.items.first(where: { $0.fileName.equalsIgnoreCase(name) }) else { return }
        if known.canLoad && known.address != address && !downloads.isActive(known) { updates.delete([known.id]) }
    }

    func addPasted() {
        let new: [UpdateItem]
        do {
            for word in pasted.split(whereSeparator: \.isWhitespace) { replaceVersion(String(word).trimEnd(".,;:)]")) }
            new = try updates.addText(pasted)
        } catch {
            pasteError = describe(error)
            return
        }
        pasted = ""
        // The list is sorted, so the new packages can be far away from this field.
        target = UpdateSet.nameOf(new[0])
        let count = new.count
        let text = count == 1 ? messageFor(new[0]) : t(count, "{0} package is in the Downloads list now.", "{0} packages are in the Downloads list now.", count)
        AppHost.shared.toast(text)
        added(new)
    }

    private func added(_ items: [UpdateItem]) {
        keepList()
        if loadsAtOnce { download(items) } else { launch { [self] in await measure(items) } }
    }

    private func keepList() {
        let items = updates.state.value.items
        keep(addressesKey, items.filter { $0.canLoad || $0.state == .loading }.compactMap(\.address))
        keep(namesKey, items.map(\.titleId).distinct().compactMap { id in names[id].map { id + " " + $0 } })
    }

    private func keep(_ key: String, _ lines: [String]) {
        let text = lines.joined(separator: "\n").nilIfEmpty
        if text != AppHost.shared.settings.value(key) { AppHost.shared.settings.setValue(key, text) }
    }

    /// Asks the servers for the sizes, so the user sees them before the download.
    private func measure(_ items: [UpdateItem]) async {
        let toolId = info.id
        for item in items {
            guard item.canLoad, item.size == 0, let address = item.address, measured.insert(item.id).inserted else { continue }
            let size: Int? = await inBackground {
                do {
                    return try FileDownload().probe(address).size
                } catch {
                    AppLog.info(toolId, "The size of \(item.fileName) is unknown", error)
                    return nil
                }
            }
            if let size { updates.setSize(item.id, size) }
        }
    }

    /// Lists the packages of the output folder. Files that are still loading would appear twice.
    private func scan() async {
        if isScanning || downloads.isRunning { return }
        isScanning = true
        defer { isScanning = false }
        let output = AppHost.shared.output, updates = updates
        do {
            try await inBackgroundThrowing { if let folder = output.find() { try updates.scan(folder, Operation()) } }
        } catch {
            AppLog.warn(info.id, "The app could not search the output folder", error)
        }
    }

    // MARK: Packages

    func download(_ items: [UpdateItem]) { launch { [self] in await downloads.add(items) } }

    var hasSender: Bool { AppHost.shared.tools.find(packageSender) != nil }

    func send(_ files: [StorageEntry]) { AppHost.shared.openTool(packageSender, files) }

    func merge(_ update: UpdateSet) {
        launch { [self] in
            guard let part = update.parts.last(where: { $0.file != nil }) else { return }
            if let question = updates.mergeQuestion(part.id), await !AppHost.shared.dialogs.confirm(t("Merge again"), question, t("Merge again")) { return }
            merged = update.id
            let output = AppHost.shared.output, updates = updates, hasSender = hasSender
            await perform(t("Merge parts")) { operation in
                let outcome = try updates.merge(part.id, output.open(), operation)
                let send = ResultAction(label: t("Send to console"), icon: .send) { AppHost.shared.openTool(packageSender, outcome.files) }
                return ToolResult(outcome, actions: hasSender ? [send] : [])
            }
            await scan()
        }
    }

    func delete(_ items: [UpdateItem]) {
        launch { [self] in
            let ids = items.map(\.id), updates = updates
            if let question = updates.deleteQuestion(ids), await !AppHost.shared.dialogs.confirm(t("Delete packages"), question, t("Delete"), isDangerous: true) { return }
            let problems = await inBackground { updates.delete(ids) }
            // Without its update, the message of the last merge is of no use.
            if !updates.state.value.items.contains(where: { UpdateSet.nameOf($0).lowercased() == merged }) { forgetResult() }
            if !problems.isEmpty { refuse(problems.joined(separator: "\n")) }
            keepList()
            await scan()
        }
    }
}

private struct UpdatesPage: View {
    @Bindable var tool: UpdatesTool

    var body: some View {
        PageFrame(tool.info.name) { UpdatesContent(tool: tool) } actions: {
            BarAction(.externalLink, t("Open in browser")) { FileActions.browse(tool.updates.browserPage(tool.searchText)) }
        }
        .cover(isPresented: $tool.isSiteOpen) {
            UpdateSiteView(
                visit: tool.visit, title: tool.state.title?.name.nilIfEmpty ?? SiteVisit.host, message: tool.message ?? UpdatesState().message, downloads: tool.state.downloadsLabel,
                onDownloads: tool.showDownloads
            ) { tool.isSiteOpen = false }
        }
    }
}

/// The search and the list of the packages. Wide screens show them beside each other.
private struct UpdatesContent: View {
    private static let title = "title"

    let tool: UpdatesTool
    @Environment(\.pageWidth) private var width

    var body: some View {
        let isWide = width >= Metrics.widePage
        ScrollViewReader { reader in
            HStack(alignment: .top, spacing: 0) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: Metrics.gap) {
                        VStack(alignment: .leading, spacing: Metrics.gap) {
                            Hint(tool.info.summary)
                            SearchCard(tool: tool)
                            FoundCard(tool: tool)
                        }
                        if !isWide { packages }
                        AddressesCard(tool: tool)
                    }
                    .listMargins(isWide: isWide, trailing: isWide ? Metrics.gap / 2 : Metrics.edge)
                }
                .scrollDismissesKeyboard(.interactively)
                if isWide {
                    ScrollView { LazyVStack(alignment: .leading, spacing: Metrics.gap) { packages }.listMargins(isWide: true, leading: Metrics.gap / 2) }
                        .scrollDismissesKeyboard(.interactively)
                }
            }
            .movesToPanel(of: tool, reader)
            .onChange(of: tool.target) { move(reader) }
        }
    }

    /// Moves the page to new packages. The list gets them with the next frames, and the site has to slide away first.
    private func move(_ reader: ScrollViewProxy) {
        guard let wanted = tool.target else { return }
        tool.target = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            let set = tool.sets.first { $0.id == wanted.lowercased() }
            withAnimation(.snappy) { reader.scrollTo(set?.id ?? Self.title, anchor: .top) }
        }
    }

    @ViewBuilder
    private var packages: some View {
        let sets = tool.sets, downloads = tool.downloads
        let new = tool.state.items.filter { $0.canLoad && !downloads.isActive($0) }
        GroupTitle(tool.state.downloadsLabel) {
            if downloads.isBusy {
                LinkButton(t("Cancel"), icon: .x) { downloads.cancelAll() }
            } else if new.count > 1 {
                LinkButton(t("Download all"), icon: .download) { tool.download(new) }
            }
        }
        .id(Self.title)
        // The progress and result of a merge stand below its update.
        if !sets.contains(where: { $0.id == tool.merged }) { JobPanel(tool: tool).id(PanelPlace.id) }
        if sets.isEmpty {
            AppCard { Hint(t("No packages yet. Click the download buttons on the site, or copy their addresses from your browser. Update packages in your download folder are listed here as well.")) }
        }
        ForEach(sets) { update in
            VStack(alignment: .leading, spacing: Metrics.gap) {
                UpdateCard(tool: tool, update: update)
                if update.id == tool.merged { JobPanel(tool: tool).id(PanelPlace.id) }
            }
        }
    }
}

private struct SearchCard: View {
    @Bindable var tool: UpdatesTool

    var body: some View {
        CardSection(t("Search for a game by its title ID")) {
            TitleIdInput(
                t("Title ID"), text: $tool.searchText, placeholder: "PPSA01650", help: t("A title ID has four letters and five digits, for example PPSA01650."), error: tool.searchError
            ) { tool.search() }
            if tool.searching != nil { JobBar(fraction: nil) }
            FlowRow {
                PrimaryButton(t("Search"), icon: .search) { tool.search() }
                SecondaryButton(t("Choose a package of the game"), icon: .package) { tool.choosePackage() }
            }
        }
    }
}

/// The found game, and the way to the site. Without a game the site opens with its start page, which finds games by their names.
private struct FoundCard: View {
    @Bindable var tool: UpdatesTool

    var body: some View {
        AppCard {
            let title = tool.state.title
            if let title {
                HStack(spacing: 14) {
                    GameIcon(tool.cover, .gamepad2, size: 84)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Texts.inOrder(title.name)).font(.headline).foregroundStyle(palette.fg).fixedSize(horizontal: false, vertical: true)
                        Hint(title.details)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Hint(t("The updates come from prosperopatches.com. Choose an update on the page and click its download buttons: every numbered part and SC. The packages are collected in the Downloads list."))
            if title != nil {
                PrimaryButton(t("Choose updates"), icon: .globe) { tool.openSite() }
            } else {
                SecondaryButton(t("Open website"), icon: .globe) { tool.openSite() }
            }
            SwitchRow(t("Download immediately"), isOn: $tool.loadsAtOnce, help: t("Otherwise the packages wait in the Downloads list"))
        }
    }
}

private struct AddressesCard: View {
    @Bindable var tool: UpdatesTool

    var body: some View {
        ExpandCard(t("Add addresses"), summary: t("For download links that you have copied in your browser"), isOpenAtFirst: !tool.pasted.isEmpty) {
            TextInput(t("Addresses of .pkg files"), text: $tool.pasted, error: tool.pasteError, isCode: true, lines: 6, keyboard: .URL)
            SecondaryButton(t("Add"), icon: .plus) {
                // The new packages are somewhere else.
                Keyboard.close()
                tool.addPasted()
            }
        }
    }
}

/// One update with its parts.
private struct UpdateCard: View {
    let tool: UpdatesTool
    let update: UpdateSet

    var body: some View {
        ListCard {
            VStack(alignment: .leading, spacing: 3) {
                Heading(tool.names[update.titleId] ?? update.titleId.nilIfEmpty ?? update.name)
                if !details.isEmpty { Hint(details) }
                if !update.titleId.isEmpty && update.items.allSatisfy(update.isShort) { Hint(update.name) }
            }
            .padding(EdgeInsets(top: 14, leading: 16, bottom: 8, trailing: 16))
            ForEach(update.items, id: \.id) { item in
                RowDivider()
                PackageRow(item: item, name: update.shortNameOf(item), downloads: tool.downloads) { tool.download([item]) } onDelete: { tool.delete([item]) }
            }
            buttons
        }
    }

    private var details: String {
        let state = update.parts.isEmpty ? nil : update.isMerged ? t("Merged") : t("Not merged")
        return Texts.listOf([tool.names[update.titleId] == nil ? nil : update.titleId, update.version.map { t("Version {0}", $0) }, state])
    }

    @ViewBuilder
    private var buttons: some View {
        let downloads = tool.downloads
        let new = update.items.filter { $0.canLoad && !downloads.isActive($0) }
        let isActive = update.items.contains(where: downloads.isActive)
        let file = update.items.lazy.compactMap(\.file).first
        // While all packages are on their way, only their own buttons are of use.
        if !isActive || !new.isEmpty || file != nil {
            RowDivider()
            FlowRow {
                if !new.isEmpty { PrimaryButton(t("Download"), icon: .download) { tool.download(new) } }
                if update.isComplete {
                    if update.isMerged {
                        SecondaryButton(t("Merge again"), icon: .combine, enabled: !tool.isBusy) { tool.merge(update) }
                    } else {
                        PrimaryButton(t("Merge parts"), icon: .combine, enabled: !tool.isBusy) { tool.merge(update) }
                    }
                }
                let whole = update.whole
                if !whole.isEmpty && tool.hasSender { SecondaryButton(t("Send to console"), icon: .send) { tool.send(whole.compactMap(\.file)) } }
                if let file { SecondaryButton(t("Show in folder"), icon: .folderOpen) { FileActions.showFolder(file) } }
                // After the merge the parts are of no use anymore, and the merged package has its own button in its row.
                if !isActive && update.isMerged && !update.parts.isEmpty {
                    SecondaryButton(t("Delete parts"), icon: .trash, enabled: !tool.isBusy, isDangerous: true) { tool.delete(update.parts) }
                } else if !isActive && update.items.count > 1 {
                    SecondaryButton(t("Delete"), icon: .trash, enabled: !tool.isBusy, isDangerous: true) { tool.delete(update.items) }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }
}

/// One file of an update with its state.
private struct PackageRow: View {
    let item: UpdateItem
    let name: String
    let downloads: UpdateDownloads
    let onDownload: () -> Void
    let onDelete: () -> Void

    var body: some View {
        let isActive = downloads.isActive(item)
        HStack(spacing: 12) {
            icon(isActive)
            VStack(alignment: .leading, spacing: 3) {
                Text(Texts.inOrder(name)).font(.body).foregroundStyle(palette.fg).lineLimit(3)
                if let job = downloads.jobOf(item) {
                    Hint(job.status, maxLines: 2)
                    JobBar(fraction: job.progress.fraction).padding(.vertical, 2)
                    if !job.amount.isEmpty && !job.isStopping { Hint(job.amount, maxLines: 2).monospacedDigit() }
                } else if isActive {
                    Hint(t("Waiting"))
                } else {
                    Hint(Texts.listOf([item.state.text, item.sizeText]))
                    ErrorText(downloads.problemOf(item))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if isActive {
                IconAction(.x, t("Cancel")) { downloads.cancel(item) }
            } else {
                HStack(spacing: 0) {
                    if item.canLoad { IconAction(.download, t("Download"), tint: palette.accentText, action: onDownload) }
                    IconAction(.trash, t("Delete"), action: onDelete)
                }
            }
        }
        .padding(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 6))
        .frame(minHeight: 56)
    }

    @ViewBuilder
    private func icon(_ isActive: Bool) -> some View {
        if isActive { IconView(.cloudDownload, size: 20).foregroundStyle(palette.accentText) } else {
            switch item.state {
            case .loaded: IconView(.circleCheck, size: 20).foregroundStyle(palette.ok)
            case .failed: IconView(.circleExclamationPoint, size: 20).foregroundStyle(palette.bad)
            default: IconView(.circle, size: 20).foregroundStyle(palette.fgMuted)
            }
        }
    }
}
