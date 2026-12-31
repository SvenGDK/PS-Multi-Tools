import Foundation

/// One parameter of the form with everything that a page shows of it. Each kind of value has an own class. Changes go into the file at once.
/// A row does not change. After every change the form has new rows, and those that look the same are still the same objects.
class SfoRow: Hashable {
    let info: SfoKeyInfo
    /// False while the file does not have the parameter. Entering a value adds it.
    let isSet: Bool
    /// Why the value was not taken over. The file keeps the old one then, and saving is not possible.
    let error: String?
    /// What looks wrong, but the file can be saved. Nil while there is an error.
    let hint: String?
    fileprivate weak var form: SfoForm?

    fileprivate init(_ form: SfoForm, _ info: SfoKeyInfo, _ state: SfoRowState) {
        self.form = form
        self.info = info
        isSet = state.isSet
        error = state.error
        hint = state.hint
    }

    final var key: String { info.key }

    final var label: String { info.label }

    /// Removes the parameter from the file.
    final func remove() { form?.remove(key) }

    /// The text of the field, nil for rows without one.
    var shownText: String? { nil }

    /// True when everything that is shown of the value is the same.
    fileprivate func hasSameContent(_ other: SfoRow) -> Bool { true }

    static func == (a: SfoRow, b: SfoRow) -> Bool {
        if a === b { return true }
        let isSameField = type(of: a) == type(of: b) && a.form === b.form && isSameKey(a.info, b.info)
        return isSameField && a.isSet == b.isSet && a.error == b.error && a.hint == b.hint && a.hasSameContent(b)
    }

    /// Two consoles can have the same key with another size or example.
    private static func isSameKey(_ a: SfoKeyInfo, _ b: SfoKeyInfo) -> Bool {
        a === b || a.key == b.key && a.label == b.label && a.type == b.type && a.maxLength == b.maxLength && a.display == b.display && a.example == b.example
    }

    final func hash(into hasher: inout Hasher) { hasher.combine(key) }
}

/// What all kinds of rows have in common.
struct SfoRowState {
    let isSet: Bool
    let error: String?
    let hint: String?
}

/// A text.
final class SfoTextRow: SfoRow {
    let text: String
    /// "12 / 127": used and available bytes without the zero byte.
    let size: String
    let isMultiline: Bool

    init(_ form: SfoForm, _ info: SfoKeyInfo, _ state: SfoRowState, _ text: String, _ size: String, _ isMultiline: Bool) {
        self.text = text
        self.size = size
        self.isMultiline = isMultiline
        super.init(form, info, state)
    }

    /// The expected form, "" when there is none.
    var example: String { info.example }

    override var shownText: String? { text }

    func set(_ text: String) { form?.setText(self, text) }

    fileprivate override func hasSameContent(_ other: SfoRow) -> Bool {
        guard let other = other as? SfoTextRow else { return false }
        return other.text.isExactly(text) && other.size == size && other.isMultiline == isMultiline
    }
}

/// A number, decimal or with 0x in front.
final class SfoNumberRow: SfoRow {
    let text: String

    init(_ form: SfoForm, _ info: SfoKeyInfo, _ state: SfoRowState, _ text: String) {
        self.text = text
        super.init(form, info, state)
    }

    override var shownText: String? { text }

    func set(_ text: String) { form?.setNumber(self, text) }

    fileprivate override func hasSameContent(_ other: SfoRow) -> Bool { (other as? SfoNumberRow)?.text.isExactly(text) == true }
}

/// A version that is stored as hexadecimal number. It can be entered as 5.05, too.
final class SfoVersionRow: SfoRow {
    let text: String

    init(_ form: SfoForm, _ info: SfoKeyInfo, _ state: SfoRowState, _ text: String) {
        self.text = text
        super.init(form, info, state)
    }

    var example: String { info.example }

    /// The version in the usual form, "" while the text is no version.
    var meaning: String { SfoKeys.parseVersion(text).map(SfoKeys.versionText) ?? "" }

    override var shownText: String? { text }

    func set(_ text: String) { form?.setVersion(self, text) }

    fileprivate override func hasSameContent(_ other: SfoRow) -> Bool { (other as? SfoVersionRow)?.text.isExactly(text) == true }
}

/// A value that can be chosen.
struct SfoOption: Hashable, CustomStringConvertible {
    let value: String
    private let known: SfoChoice?
    private let hasCode: Bool

    init(value: String, known: SfoChoice?, hasCode: Bool) {
        self.value = value
        self.known = known
        self.hasCode = hasCode
    }

    /// True for a value of the file that nobody knows.
    var isUnknown: Bool { known == nil }

    var label: String {
        guard let known else { return value.isEmpty ? t("Empty") : t("{0} (unknown)", value) }
        return hasCode ? "\(known.label) (\(value))" : known.label
    }

    var description: String { label }

    static func == (a: SfoOption, b: SfoOption) -> Bool { a.value == b.value && a.known === b.known }

    func hash(into hasher: inout Hasher) { hasher.combine(value) }
}

/// One of several known values.
final class SfoChoiceRow: SfoRow {
    /// An unknown value of the file is the first one.
    let choices: [SfoOption]
    /// Nil while the file does not have the parameter.
    let selected: SfoOption?

    init(_ form: SfoForm, _ info: SfoKeyInfo, _ state: SfoRowState, _ choices: [SfoOption], _ selected: SfoOption?) {
        self.choices = choices
        self.selected = selected
        super.init(form, info, state)
    }

    func choose(_ choice: SfoOption) {
        if choice != selected { form?.choose(info, choice.value) }
    }

    fileprivate override func hasSameContent(_ other: SfoRow) -> Bool {
        guard let other = other as? SfoChoiceRow else { return false }
        return other.choices == choices && other.selected == selected
    }
}

/// A switch for one bit.
struct SfoSwitch: Hashable {
    let isOn: Bool
    fileprivate let flag: SfoFlag

    init(flag: SfoFlag, isOn: Bool) {
        self.flag = flag
        self.isOn = isOn
    }

    var label: String { flag.label }

    /// The value for people who know the format.
    var tip: String { "0x" + hex(flag.mask) }

    static func == (a: SfoSwitch, b: SfoSwitch) -> Bool { a.flag === b.flag && a.isOn == b.isOn }

    func hash(into hasher: inout Hasher) { hasher.combine(flag.mask) }
}

/// A number whose bits are switches. Bits without a name stay as they are.
final class SfoFlagsRow: SfoRow {
    let switches: [SfoSwitch]
    /// The whole number, for values without a switch.
    let text: String

    init(_ form: SfoForm, _ info: SfoKeyInfo, _ state: SfoRowState, _ switches: [SfoSwitch], _ text: String) {
        self.switches = switches
        self.text = text
        super.init(form, info, state)
    }

    /// Turns a switch on or off. Some need others, which are turned on together with them.
    func set(_ item: SfoSwitch, _ isOn: Bool) { form?.setFlag(info, item.flag, isOn) }

    override var shownText: String? { text }

    func set(_ text: String) { form?.setFlags(self, text) }

    fileprivate override func hasSameContent(_ other: SfoRow) -> Bool {
        guard let other = other as? SfoFlagsRow else { return false }
        return other.switches == switches && other.text.isExactly(text)
    }
}

/// A card of the form.
struct SfoRowGroup {
    let name: String
    let rows: [SfoRow]
}

/// A language that the file has no title for.
struct SfoLanguage {
    let key: String
    private let choice: SfoChoice
    private let isShort: Bool

    init(key: String, choice: SfoChoice, isShort: Bool) {
        self.key = key
        self.choice = choice
        self.isShort = isShort
    }

    var label: String { isShort ? t("{0}, short title", choice.label) : choice.label }
}

/// One line of the table with all parameters.
struct SfoTableRow: Hashable {
    let key: String
    let value: String
    let label: String
    let kind: String
    /// "12 / 128": used bytes and size of the field.
    let size: String
}

/// The types of values in the order of a list.
enum SfoKind: CaseIterable, Sendable {
    case text
    case number

    /// Save data uses it.
    case textUnterminated
    case data

    var label: String {
        switch self {
        case .text: t("Text")
        case .number: t("Number")
        case .textUnterminated: t("Text without zero byte")
        case .data: t("Data")
        }
    }
}
