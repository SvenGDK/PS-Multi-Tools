import SwiftUI

/// An entry of a list to choose from.
struct DialogChoice<T> {
    let value: T
    let title: String
    var text = ""
    var icon: AppIcon?
}

/// Asks questions and waits for the answer. The app shows one dialog at a time.
@MainActor
final class Dialogs {
    private var isBusy = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func message(_ title: String, _ text: String) async {
        _ = await alert(title, text, t("OK"), isDangerous: false, cancel: nil)
    }

    /// - Parameter action: Text of the button that says what happens, for example "Delete".
    func confirm(_ title: String, _ text: String, _ action: String, isDangerous: Bool = false) async -> Bool {
        await alert(title, text, action, isDangerous: isDangerous, cancel: t("Cancel"))
    }

    private func alert(_ title: String, _ text: String, _ action: String, isDangerous: Bool, cancel: String?) async -> Bool {
        await present(false) { close in
            let alert = UIAlertController(title: title, message: text, preferredStyle: .alert)
            if let cancel { alert.addAction(UIAlertAction(title: cancel, style: .cancel) { _ in close(false) }) }
            let main = UIAlertAction(title: action, style: isDangerous ? .destructive : .default) { _ in close(true) }
            alert.addAction(main)
            if !isDangerous { alert.preferredAction = main }
            return alert
        }
    }

    /// Asks for a text. Nil when the user cancels. `check` returns the error of a wrong text.
    func prompt(_ title: String, _ label: String, value: String = "", action: String, text: String = "", isCode: Bool = false, check: @escaping (String) -> String? = { _ in nil }) async -> String? {
        await present(nil) { close in
            let alert = UIAlertController(title: title, message: text.isEmpty ? nil : text, preferredStyle: .alert)
            let main = UIAlertAction(title: action, style: .default) { [weak alert] _ in close(Texts.withoutMarks(alert?.textFields?.first?.text ?? "")) }
            alert.addTextField { [unowned alert] field in
                field.text = value
                field.placeholder = label
                field.accessibilityLabel = label
                field.clearButtonMode = .whileEditing
                field.autocorrectionType = isCode ? .no : .default
                field.autocapitalizationType = isCode ? .none : .sentences
                field.smartQuotesType = .no
                field.smartDashesType = .no
                // The user sees the reason of a wrong text at once and cannot go on with it.
                let update = { [weak field] in
                    let error = check(Texts.withoutMarks(field?.text ?? ""))
                    main.isEnabled = error == nil
                    alert.message = error ?? (text.isEmpty ? nil : text)
                }
                field.addAction(UIAction { _ in update() }, for: .editingChanged)
                DispatchQueue.main.async {
                    if !value.isEmpty { update() } else { main.isEnabled = check("") == nil }
                    // The name without its ending is selected, so the user can type at once.
                    let end = field.position(from: field.beginningOfDocument, offset: FileNames.stem(value).utf16.count) ?? field.endOfDocument
                    field.selectedTextRange = field.textRange(from: field.beginningOfDocument, to: end)
                }
            }
            alert.addAction(UIAlertAction(title: t("Cancel"), style: .cancel) { _ in close(nil) })
            alert.addAction(main)
            alert.preferredAction = main
            return alert
        }
    }

    /// Lets the user choose from a list. Nil when the user cancels.
    func choose<T>(_ title: String, _ choices: [DialogChoice<T>], text: String = "") async -> T? {
        let index: Int? = await present(nil) { close in
            let list = ChoiceList(title: title, text: text, choices: choices.map { ($0.title, $0.text, $0.icon) }) { close($0) }
            #if DEBUG
            TestHooks.openList = (choices.map(\.title), close)
            #endif
            return SheetController(rootView: list.themed, onClose: { close(nil) })
        }
        return index.map { choices[$0].value }
    }

    /// Asks from a worker thread and waits for the answer. The question disappears when the user cancels the job.
    nonisolated func ask<T>(_ operation: Operation, _ question: @escaping @MainActor (Dialogs) async -> T) throws -> T {
        let answer = Atomic<T?>(nil)
        let done = CountDown()
        let task = Task { @MainActor in
            let value = await question(self)
            answer.value = value
            done.countDown()
        }
        return try operation.watch(CloseAction {
            task.cancel()
            DispatchQueue.main.async { MainActor.assumeIsolated { self.dismiss?() } }
            done.countDown()
        }) { _ in
            done.wait()
            try operation.throwIfCancelled()
            guard let value = answer.value else { throw CancellationException() }
            return value
        }
    }

    /// Closes the open question.
    private var dismiss: (() -> Void)?

    /// Shows a window and waits until it reports its result. Only the first report counts.
    private func present<R>(_ cancelled: R, _ create: (@escaping (R) -> Void) -> UIViewController) async -> R {
        if isBusy { await withCheckedContinuation { waiting.append($0) } }
        isBusy = true
        defer {
            dismiss = nil
            if waiting.isEmpty { isBusy = false } else { waiting.removeFirst().resume() }
        }
        guard let top = await Screens.settledTop() else { return cancelled }
        return await withCheckedContinuation { next in
            var isDone = false
            let close = { (value: R) in
                if isDone { return }
                isDone = true
                next.resume(returning: value)
            }
            let window = create(close)
            dismiss = { [weak window] in
                window?.dismiss(animated: true)
                close(cancelled)
            }
            top.present(window, animated: true)
        }
    }
}

/// A page in a window that slides up from below. It reports when the user closes it with a swipe.
final class SheetController: UIHostingController<AnyView>, UIAdaptivePresentationControllerDelegate {
    private let onClose: () -> Void

    init(rootView: AnyView, isLarge: Bool = false, onClose: @escaping () -> Void) {
        self.onClose = onClose
        super.init(rootView: rootView)
        modalPresentationStyle = .pageSheet
        sheetPresentationController?.detents = isLarge ? [.large()] : [.medium(), .large()]
        sheetPresentationController?.prefersGrabberVisible = true
        presentationController?.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func presentationControllerDidDismiss(_ controller: UIPresentationController) { onClose() }
}

extension View {
    /// Colors, language and direction for pages in their own window.
    var themed: AnyView {
        AnyView(
            tint(palette.accentText)
                .environment(\.layoutDirection, Texts.current.isRightToLeft ? .rightToLeft : .leftToRight)
                .environment(\.locale, Texts.current.locale)
                .preferredColorScheme(palette.isDark ? .dark : .light)
        )
    }
}

private struct ChoiceList: View {
    let title: String
    let text: String
    let choices: [(title: String, text: String, icon: AppIcon?)]
    let onChoose: (Int?) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if !text.isEmpty { Hint(text) }
                    ListCard {
                        ForEach(choices.indices, id: \.self) { i in
                            if i > 0 { RowDivider() }
                            CardRow(choices[i].title, choices[i].text, choices[i].icon, trailing: nil) { choose(i) }
                        }
                    }
                }
                .padding(16)
            }
            .background(palette.solid)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(t("Cancel")) { choose(nil) } } }
        }
    }

    private func choose(_ index: Int?) {
        dismiss()
        onChoose(index)
    }
}

/// What the user wants to do with files that exist already.
enum Existing { case keepBoth, replace }

extension Dialogs {
    /// Asks what to do with files that exist already. Nil when the user cancels.
    /// - Parameter free: Name of the new file when the user keeps both.
    func askToReplace(_ title: String, _ text: String, free: String = "") async -> Existing? {
        await choose(title, [DialogChoice(value: Existing.replace, title: t("Replace"), icon: .replace), DialogChoice(value: .keepBoth, title: t("Keep both"), text: free, icon: .copy)], text: text)
    }

    /// The name for a new file: `name`, or another one when the user keeps an existing file. Nil when the user cancels.
    /// - Parameters:
    ///   - folder: The folder for the new file, nil when it does not exist yet.
    ///   - find: The entry that is in the way.
    ///   - free: Another name for the new file.
    func nameFor(_ folder: StorageFolder?, _ name: String, find: ((StorageFolder) throws -> StorageEntry?)? = nil, free: ((StorageFolder) throws -> String)? = nil) async -> String? {
        guard let folder else { return name }
        let found: (StorageEntry, String)? = await inBackground {
            guard let old = try? find.map({ try $0(folder) }) ?? folder.find(name) else { return nil }
            return (old, (try? free.map { try $0(folder) } ?? folder.uniqueName(name)) ?? name)
        }
        guard let (old, other) = found else { return name }
        // The app cannot replace the file, so there is nothing to ask.
        if (old as? StorageFile)?.isLocked == true { return other }
        switch await askToReplace(t("File already exists"), t("{0} is already in {1}.", old.name, folder.location), free: other) {
        case .replace: return name
        case .keepBoth: return other
        case nil: return nil
        }
    }
}
