import SwiftUI

/// Creates small PS5 apps that open a web page, a homebrew app or a page of the system, with a preview of the home screen.
@MainActor @Observable
final class ShortcutTool: PackageTool {
    /// A picture or sound of the shortcut.
    enum Part: CaseIterable {
        case icon, background, music

        fileprivate var path: WritableKeyPath<ShortcutForm, ShortcutFile?> {
            switch self {
            case .icon: \.icon
            case .background: \.background
            case .music: \.music
            }
        }
    }

    private nonisolated static let mostBytes = 64 << 20
    /// The pictures that iOS and the app can read.
    static let pictures = ["png", "jpg", "jpeg", "heic", "heif", "webp", "gif", "bmp", "tif", "tiff", "ico", "dds", "jxr"]

    @ObservationIgnored private let store = ShortcutStore()
    @ObservationIgnored private var timer: Task<Void, Never>?
    private(set) var projects: [ShortcutForm]
    private(set) var form: ShortcutForm
    @ObservationIgnored private let states: [Part: FileState]

    /// Fields show what is wrong after a build that could not start.
    private(set) var isChecked = false
    /// The first wrong field. The page scrolls to it.
    var wrong: ShortcutForm.Field?
    /// Changes when the card with the details has to open, because something in it is wrong.
    private(set) var openings = 0
    /// Changes with every project, so the page starts at its top again.
    private(set) var starts = 0
    var isListShown = false

    override init(_ info: ToolInfo) {
        let saved = store.read()
        projects = saved.projects
        form = saved.form ?? ShortcutForm(contentId: Self.newContentId(saved.projects))
        states = Dictionary(uniqueKeysWithValues: Part.allCases.map { ($0, FileState()) })
        super.init(info)
        Part.allCases.forEach(show)
    }

    override var page: AnyView { AnyView(ShortcutPage(tool: self)) }

    override func onHidden() { remember() }

    private func remember() {
        timer?.cancel()
        store.write(ShortcutList(form: form, projects: projects))
    }

    /// The app remembers the inputs a moment after the last change.
    private func changed() {
        timer?.cancel()
        timer = Task {
            try? await Task.sleep(for: .milliseconds(1500))
            if !Task.isCancelled { remember() }
        }
    }

    func edit(_ change: (inout ShortcutForm) -> Void) {
        change(&form)
        changed()
    }

    func choose(_ kind: ShortcutForm.Kind) {
        // Nobody has had the chance to fill the new field.
        isChecked = false
        edit { $0.kind = kind }
    }

    /// The console tells apps apart by their title ID, so every shortcut gets one that no other one has.
    private static func newContentId(_ projects: [ShortcutForm]) -> String {
        let used = Set(projects.map { Ps5ParamInfo.titleIdOf($0.contentId) })
        while true {
            let id = Ps5Shortcut.newContentId()
            if !used.contains(Ps5ParamInfo.titleIdOf(id)) { return id }
        }
    }

    func renewContentId() { edit { $0.contentId = Self.newContentId(projects) } }

    // Pictures and music

    func state(_ part: Part) -> FileState { states[part]! }

    private func show(_ part: Part) { state(part).set(form[keyPath: part.path].map(ShortcutStore.find)) }

    private nonisolated static func check(_ part: Part, _ name: String, _ data: [UInt8]) throws {
        // A damaged picture gives its error now and not at the end of the form.
        if part != .music { return _ = try ShortcutPictures.decode(data, 16, 16) }
        if (try? SoundInfo.read(RiffFile.read(MemorySource(data), name), name))?.isAtrac9 != true { throw UserException(t("{0} is not an AT9 file.", name)) }
    }

    /// Takes over a file that the user has chosen, or removes the one before.
    func choose(_ part: Part, _ file: StorageFile?) {
        guard let file else {
            edit { $0[keyPath: part.path] = nil }
            return show(part)
        }
        take(part, file.name) { try file.readAll(maxSize: Self.mostBytes) }
    }

    private func take(_ part: Part, _ name: String, _ read: @escaping () throws -> [UInt8]) {
        launch {
            let kept = await self.load(t("Reading {0}", name)) { _ in
                let data = try read()
                try Self.check(part, name, data)
                return try ShortcutStore.keep(name, data)
            }
            if let kept { self.edit { $0[keyPath: part.path] = kept } }
            self.show(part)
            if kept == nil { self.state(part).error = self.takeError() }
        }
    }

    /// Asks for a picture and takes it over.
    func pick(_ part: Part, fromPhotos: Bool) {
        launch {
            if !fromPhotos {
                if let file = await AppHost.shared.pickers.file(Self.pictures) { self.choose(part, file) }
            } else if let photo = try await PhotoPicker.choose() {
                self.take(part, photo.name) { photo.data }
            }
        }
    }

    /// A picture in the size of its place, nil until there is one.
    func picture(_ file: ShortcutFile?, _ width: Int, _ height: Int) async -> CGImage? {
        guard let file else { return nil }
        return await inBackground { try? ShortcutPictures.decode(ShortcutStore.find(file).readAll(), width, height).cgImage() }
    }

    // Projects

    private func show(_ project: ShortcutForm) {
        form = project
        starts += 1
        isChecked = false
        result = nil
        log.clear()
        Part.allCases.forEach(show)
        changed()
    }

    private func save(_ project: ShortcutForm) {
        projects = [project] + projects.filter { $0.contentId != project.contentId }
        remember()
    }

    func startNew() {
        launch { if await self.mayLeave() { self.show(ShortcutForm(contentId: Self.newContentId(self.projects))) } }
    }

    func open(_ project: ShortcutForm) {
        launch { if await self.mayLeave() { self.show(project) } }
    }

    /// Asks about inputs that are in none of the projects.
    private func mayLeave() async -> Bool {
        // A field that is still open would write its text into the next project.
        Keyboard.close()
        let current = form.cleaned
        if projects.contains(current) || current == ShortcutForm(contentId: current.contentId) { return true }
        let choices = [DialogChoice(value: true, title: t("Save"), icon: .save), DialogChoice(value: false, title: t("Discard"), icon: .trash)]
        guard let saves = await AppHost.shared.dialogs.choose(t("Save the changes?"), choices, text: t("The project has changes that are not saved.")) else { return false }
        if saves { save(current) }
        return true
    }

    func remove(_ project: ShortcutForm) {
        launch {
            guard await AppHost.shared.dialogs.confirm(t("Remove {0}?", project.shownTitle), project.target, t("Remove"), isDangerous: true) else { return }
            self.projects.removeAll { $0 == project }
            if self.projects.isEmpty { self.isListShown = false }
            self.remember()
        }
    }

    // Package

    var errors: [ShortcutForm.Field: String] { isChecked ? form.findErrors() : [:] }

    func build() {
        guard isFree() else { return }
        let project = form.cleaned
        form = project
        let errors = project.findErrors()
        let first = ShortcutForm.Field.allCases.first { errors[$0] != nil }
        isChecked = first != nil
        if let first {
            if first.isDetail { openings += 1 }
            wrong = first
            return
        }
        let output = AppHost.shared.output
        launch {
            guard let name = await self.packageName(FileNames.clean(project.title) + ".pkg") else { return }
            let end = await self.perform(t("Building the package")) { operation in
                let built = try Self.shortcutOf(project).build(packagesFolder(output), name, ShortcutPictures(), operation)
                built.notes.forEach(operation.log)
                let file = [built.file]
                return ToolResult(
                    t("The package was built ({0}). The console needs kstuff to install it.", ByteSize.format(built.file.size)), files: file,
                    actions: [nextStep(sender, t("Send to console"), file), nextStep("ps5.pkg.viewer", t("Show package"), file)].compactMap { $0 }
                )
            }
            if end != nil { self.save(project) }
        }
    }

    private nonisolated static func shortcutOf(_ project: ShortcutForm) throws -> Ps5Shortcut {
        func read(_ file: ShortcutFile) throws -> [UInt8] { try ShortcutPictures.forBuilder(ShortcutStore.find(file).readAll()) }
        let shortcut = Ps5Shortcut()
        shortcut.title = project.title
        shortcut.link = project.link
        shortcut.isMedia = project.isMedia
        shortcut.contentId = project.contentId
        shortcut.version = project.version
        shortcut.requiredFirmware = Ps5Shortcut.parseFirmware(project.firmware) ?? ""
        shortcut.usesHttpCache = project.usesHttpCache
        shortcut.isTwinTurbo = project.isTwinTurbo
        shortcut.icon = try project.icon.map(read)
        shortcut.background = try project.background.map(read)
        shortcut.music = project.music.map(ShortcutStore.find)
        return shortcut
    }
}
