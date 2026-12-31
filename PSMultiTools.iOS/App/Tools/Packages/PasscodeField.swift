import SwiftUI
import UniformTypeIdentifiers

/// Most tools build packages with this passcode.
let usualPasscode = String(repeating: "0", count: 32)

/// The passcode of a package and what came out of it.
@MainActor @Observable
final class PasscodeState {
    @ObservationIgnored private let onChange: () -> Void
    private(set) var text = ""

    /// Why the app cannot read the files of the package.
    var problem: String?

    /// The usual keys do not open the package. The field stays in its place after that.
    private(set) var isNeeded = false

    /// - Parameter onChange: Runs for a complete passcode and for an empty field.
    init(onChange: @escaping () -> Void = {}) { self.onChange = onChange }

    /// What is wrong with the input.
    var error: String? {
        switch text.count {
        case 0: nil
        case usualPasscode.count: problem
        default: t("The passcode needs {0} characters, but this one has {1}.", usualPasscode.count, text.count)
        }
    }

    /// The error for a closed card with the field in it.
    var hiddenError: String? { isNeeded ? nil : error }

    /// Takes over what the user has typed or pasted.
    func enter(_ input: String) {
        let clean = String(input.filter { !$0.isWhitespace }.prefix(usualPasscode.count))
        // The field only takes back letters that are too many when the value changes.
        if clean == text && clean != input { text = "" }
        text = clean
        if clean.count == usualPasscode.count || clean.isEmpty { onChange() }
    }

    /// Starts again for another package.
    func clear() {
        text = ""
        problem = nil
        isNeeded = false
    }

    /// Tells from the first error of a package whether a passcode would help.
    func judge() {
        isNeeded = [
            t("This is not a fake package. It can only be extracted with its passcode."),
            t(mark("LibProsperoPkg", "The passcode or the key is wrong.")),
            t(mark("LibProsperoPkg", "The package is encrypted. Its passcode or its image key is needed.")),
        ].contains(problem)
    }

    /// What to show in front of the field while it is empty.
    var notice: String? {
        if !text.isEmpty { return nil }
        // Nobody has entered a wrong one yet.
        return problem == t(mark("LibProsperoPkg", "The passcode or the key is wrong.")) ? t("This package needs its passcode.") : problem
    }
}

/// The button at the end of a field for keys, which nobody types letter by letter. It pastes into an empty field and clears a filled one.
/// The button to paste is the one of iOS, because iOS asks for a permission each time when an app reads the clipboard by itself.
struct PasteAction: View {
    /// No key is longer. The clipboard could have a whole book.
    private static let mostLetters = 4096

    private let value: String
    private let enabled: Bool
    private let onChange: (String) -> Void

    init(_ value: String, enabled: Bool = true, onChange: @escaping (String) -> Void) {
        self.value = value
        self.enabled = enabled
        self.onChange = onChange
    }

    init(_ text: Binding<String>, enabled: Bool = true) { self.init(text.wrappedValue, enabled: enabled) { text.wrappedValue = $0 } }

    var body: some View {
        if value.isEmpty {
            PasteButton(payloadType: String.self) { texts in
                let text = String((texts.first ?? "").trim().prefix(Self.mostLetters))
                DispatchQueue.main.async { onChange(Texts.withoutMarks(text)) }
            }
            .labelStyle(.iconOnly)
            .buttonBorderShape(.roundedRectangle(radius: 10))
            .tint(palette.accent)
            .disabled(!enabled)
        } else {
            IconAction(.x, t("Clear"), enabled: enabled) { onChange("") }
        }
    }
}

/// The field for a passcode.
struct PasscodeInput: View {
    private let state: PasscodeState
    private let help: String
    private let enabled: Bool

    init(_ state: PasscodeState, help: String = "", enabled: Bool = true) {
        self.state = state
        self.help = help
        self.enabled = enabled
    }

    var body: some View {
        TextInput(t("Passcode"), text: Binding { state.text } set: { state.enter($0) }, placeholder: t("32 characters"), help: help, error: state.error, enabled: enabled, isCode: true) {
            PasteAction(state.text, enabled: enabled) { state.enter($0) }
        }
    }
}
