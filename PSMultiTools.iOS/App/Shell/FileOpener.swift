import SwiftUI
import UniformTypeIdentifiers

/// Recognizes files and opens the matching tool.
@MainActor
enum FileOpener {
    private static let endings = "at3 at9 bin card ccd cfg chd cht ciso conf cso cu2 cue cxml dat dax db dds dec dkey edat elf esbak exfat ffpkg gim gnf gp4 gp5 gtf gxt id img ini "
        + "ird iso jxr key lsd lua mc2 mcd mdf mds metas p3t pak pam pamf pbp pkg pnach prx ps2 psbak pup rap raw rco rif sbi sbin sdat self sfb sfo sfv sprx star sub sys toc trp ucp "
        + "uibl vag vcd vm2 vmc vpk ziso zso"

    /// What the pages take. iOS makes up a type for each ending that it does not know. Some apps send only this type, and it does not say that it belongs to a file.
    static let dropTypes: [UTType] = [.item, .folder] + withoutEnding + endings.split(separator: " ").compactMap { UTType(tag: String($0), tagClass: .filenameExtension, conformingTo: nil) }.filter(\.isDynamic)

    /// The type that iOS makes up for a file without an ending, for example a program with the name EBOOT.
    private static let withoutEnding = [UTType("dyn.age8u")].compactMap { $0 }

    /// A file from another app, a link to a package, or psmultitools://tool/ID, which opens the page of a tool.
    static func open(url: URL) {
        switch url.scheme {
        case "file": read(nil) { [try PickedFiles.entry(url)] }
        case "http", "https": AppHost.shared.openLink(url.absoluteString)
        case "psmultitools": if url.host() == "tool" { AppHost.shared.openTool(url.lastPathComponent) }
        default: break
        }
    }

    static func open(_ entries: [StorageEntry]) { read(nil) { entries } }

    /// Files, folders and links that the user has dropped on a page. A tool page takes files when it can use them. iOS only hands them over during this call.
    static func open(dropped: [NSItemProvider]) {
        dropped.filter(\.isLink).forEach { $0.loadLink(open(url:)) }
        let files = dropped.filter(\.isFile)
        if files.isEmpty { return }
        var preferred: ToolInfo?
        if case let .tool(id) = AppHost.shared.navigator.current { preferred = AppHost.shared.tools.find(id) }
        // Files of the Files app stay in their place. iOS copies the ones of other apps, which can take a while.
        let hint = Task {
            try await Task.sleep(for: .seconds(1))
            AppHost.shared.toast(t("Reading the files"))
        }
        DroppedFiles.load(files) { entries, error in
            hint.cancel()
            if !entries.isEmpty { read(preferred) { entries } }
            guard let error else { return }
            if entries.isEmpty { Task { await AppHost.shared.dialogs.message(t("The file could not be opened."), describe(error)) } } else { AppHost.shared.toast(describe(error)) }
        }
    }

    /// Opens entries with the tool `preferred` when it fits. Otherwise the user chooses.
    private static func read(_ preferred: ToolInfo?, _ read: @escaping () throws -> [StorageEntry]) {
        Task {
            do {
                await show(try await inBackgroundThrowing { FileInspector.identify(try read()) }, preferred)
            } catch {
                await AppHost.shared.dialogs.message(t("The file could not be opened."), describe(error))
            }
        }
    }

    private static func show(_ files: [(entry: StorageEntry, kind: FileKind)], _ preferred: ToolInfo?) async {
        let host = AppHost.shared
        // Several files can be of different kinds. The tool on the screen decides, otherwise the first file that the app knows.
        guard let first = files.first(where: { preferred?.accepts.contains($0.kind) == true }) ?? files.first(where: { $0.kind != .unknown }) ?? files.first else { return }
        let tools = host.tools.accepting(first.kind)
        if tools.isEmpty {
            await host.dialogs.message(
                t("No matching tool"),
                first.kind == .unknown ? t("This program does not know the file type of {0}.", first.entry.name) : t("{0} is recognized as: {1}. There is no tool for it.", first.entry.name, first.kind.label)
            )
            return
        }
        var tool = tools.count == 1 ? tools[0] : tools.first { $0.id == preferred?.id }
        if tool == nil { tool = await host.dialogs.choose(first.entry.name, tools.map { DialogChoice(value: $0, title: $0.name, text: $0.summary, icon: $0.icon) }, text: first.kind.label) }
        guard let tool else { return }
        // Parts of a split package have no kind of their own, so files of an unknown kind stay in the list.
        let fitting = files.filter { tool.accepts.contains($0.kind) || $0.kind == .unknown }
        host.openTool(tool.id, fitting.map(\.entry))
        let skipped = files.count - fitting.count
        if skipped > 0 { host.toast(t(skipped, "{0} item was skipped", "{0} items were skipped", skipped)) }
    }
}

extension NSItemProvider {
    private var types: [UTType] { registeredTypeIdentifiers.compactMap { UTType($0) } }

    /// The address of a web page.
    var isLink: Bool { types.first.map { $0.conforms(to: .url) && !$0.conforms(to: .fileURL) } ?? false }

    /// A file or folder.
    var isFile: Bool { fileType != nil }

    /// The type to ask for when this is a file or folder. Nil for links and pieces of text.
    var fileType: String? {
        let types = types
        guard !isLink, let content = registeredTypeIdentifiers.first(where: Self.isContent) else { return nil }
        // Not every app tells the name of a file, but some also give its address.
        if suggestedName != nil || types.contains(where: { $0.conforms(to: .fileURL) }) { return content }
        // A piece of text, which the user drags from one place to another, has neither a name nor a place.
        let isText = types.contains { $0.conforms(to: .text) }
        return !isText || hasRepresentationConforming(toTypeIdentifier: UTType.item.identifier, fileOptions: .openInPlace) ? content : nil
    }

    /// iOS makes up a type for a file with an ending that it does not know, for example PARAM.SFO. This type does not always tell that it belongs to a file.
    private static func isContent(_ identifier: String) -> Bool {
        if identifier.hasPrefix("dyn.") { return true }
        guard let type = UTType(identifier) else { return false }
        return type.conforms(to: .item) && !type.conforms(to: .url)
    }

    /// Asks for the address of a link.
    func loadLink(_ onEnd: @escaping @MainActor (URL) -> Void) {
        _ = loadObject(ofClass: URL.self) { url, _ in
            guard let url, Web.isAddress(url.absoluteString) else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { onEnd(url) } }
        }
    }
}

private struct FileDrop: DropDelegate {
    func validateDrop(info: DropInfo) -> Bool { info.itemProviders(for: FileOpener.dropTypes).contains { $0.isFile || $0.isLink } }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .copy) }

    func performDrop(info: DropInfo) -> Bool {
        FileOpener.open(dropped: info.itemProviders(for: FileOpener.dropTypes))
        return true
    }
}

extension View {
    /// Takes files, folders and links that the user drags into the window from another app.
    func opensDroppedFiles() -> some View { onDrop(of: FileOpener.dropTypes, delegate: FileDrop()) }
}
