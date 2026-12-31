import Foundation

/// What a value is, and with that which editor fits.
enum JsonKeyType: String, Sendable {
    case text

    /// Whole number.
    case number

    /// One of several fixed texts or numbers.
    case choice

    /// true or false.
    case `switch`

    /// Firmware as text with 16 hexadecimal digits, for example "0x0451000000000000".
    case firmware

    /// List of texts.
    case list

    /// List of groups with one text, the kind of activity.
    case intents

    /// Titles by language with the default language.
    case languages

    /// Ages by country.
    case ages
}

/// An allowed value.
struct JsonChoice: Hashable {
    /// The value as JSON text, for example "\"free\"" or "65536".
    let json: String
    private let name: String

    init(json: String, name: String) {
        self.json = json
        self.name = name
    }

    var label: String { t(name) }

    /// The value without quotes, for the page.
    var text: String { json.trimStart("\"").trimEnd("\"") }
}

/// A known key of param.json or manifest.json.
final class JsonKey: @unchecked Sendable {
    /// For example "titleId" or "pubtools.toolVersion".
    let path: String
    let parts: [String]
    let type: JsonKeyType
    let choices: [JsonChoice]
    /// The length up to which the entries of a list are filled with blanks, 0 for no change.
    let entryLength: Int
    private let name: String
    private let helpText: String?
    private let firstValue: (() -> String)?
    private let check: ((String) -> String?)?

    init(_ path: String, _ name: String, _ type: JsonKeyType, _ helpText: String? = nil, choices: [JsonChoice] = [], firstValue: (() -> String)? = nil,
         check: ((String) -> String?)? = nil, entryLength: Int = 0) {
        self.path = path
        self.name = name
        self.type = type
        self.helpText = helpText
        self.choices = choices
        self.firstValue = firstValue
        self.check = check
        self.entryLength = entryLength
        parts = path.components(separatedBy: ".")
    }

    var label: String { t(name) }

    var help: String? { helpText.map { t($0) } }

    /// The value a new entry starts with.
    func createStart() -> JsonNode {
        let json: String
        if let firstValue {
            json = firstValue()
        } else {
            switch type {
            case .number: json = "0"
            case .switch: json = "false"
            case .firmware: json = "\"0x0100000000000000\""
            case .list, .intents: json = "[]"
            case .languages: json = "{\"defaultLanguage\":\"en-US\",\"en-US\":{\"titleName\":\"Title\"}}"
            case .ages: json = "{\"default\":0}"
            case .text, .choice: json = "\"\""
            }
        }
        return (try? JsonNode.parse(json)) ?? JsonValue.of("")
    }

    /// What is wrong with a text, or nil. For lists it checks one entry.
    func problemOf(_ text: String) -> String? { check?(text) }

    /// What is wrong with a value, or nil.
    func problemOf(_ value: JsonNode?) -> String? {
        let own = value as? JsonValue
        switch type {
        case .number: return own?.asNumber == nil ? t("The value has to be a whole number.") : problemOf(own!.asText.trim())
        case .switch: return own?.kind == .switch ? nil : t("The value has to be true or false.")
        case .list:
            guard let list = value as? JsonList else { return t("The value has to be a list.") }
            for entry in list.items.map({ $0.asText.trim() }) where !entry.isEmpty { if let problem = problemOf(entry) { return Texts.titled(entry, problem) } }
            return nil
        case .intents: return value is JsonList ? nil : t("The value has to be a list.")
        case .languages, .ages: return value is JsonGroup ? nil : t("The value has to be a group of values.")
        case .text, .firmware: return own?.kind == .text ? problemOf(own!.asText.trim()) : t("The value has to be text.")
        case .choice: return choiceOf(value) == nil ? t("Known values: {0}.", Texts.listOf(choices.map(\.text))) : nil
        }
    }

    /// The known choice of a value, or nil.
    func choiceOf(_ value: JsonNode?) -> JsonChoice? {
        guard let own = value as? JsonValue else { return nil }
        return choices.first { ((try? JsonNode.parse($0.json)) as? JsonValue)?.isSameAs(own) == true }
    }
}

/// Keys that belong together.
struct JsonKeyGroup {
    let keys: [JsonKey]
    private let text: String

    init(_ text: String, _ keys: [JsonKey]) {
        self.text = text
        self.keys = keys
    }

    var name: String { t(text) }
}

/// A file to start with.
struct JsonTemplate {
    private let title: String
    private let explanation: String
    private let create: () -> String

    init(_ title: String, _ explanation: String, _ create: @escaping () -> String) {
        self.title = title
        self.explanation = explanation
        self.create = create
    }

    var name: String { t(title) }

    var description: String { t(explanation) }

    /// The content of a new file.
    func createText() -> String { create() }
}

/// Something in a file that needs attention.
struct JsonIssue: Hashable {
    /// The key it belongs to.
    let path: String
    let text: String
}

/// What the app knows about param.json or manifest.json.
final class JsonFileType: @unchecked Sendable {
    static let param = JsonParamKeys.create()

    static let manifest = JsonManifestKeys.create()

    let fileName: String
    let groups: [JsonKeyGroup]
    let templates: [JsonTemplate]
    let keys: [JsonKey]
    private let folder: String
    private let checkTogether: (JsonGroup) -> [JsonIssue]
    private let byPath: [String: JsonKey]

    init(_ fileName: String, folder: String, groups: [JsonKeyGroup], templates: [JsonTemplate], checkTogether: @escaping (JsonGroup) -> [JsonIssue]) {
        self.fileName = fileName
        self.folder = folder
        self.groups = groups
        self.templates = templates
        self.checkTogether = checkTogether
        keys = groups.flatMap(\.keys)
        byPath = Dictionary(uniqueKeysWithValues: keys.map { ($0.path, $0) })
    }

    func key(_ path: String) -> JsonKey? { byPath[path] }

    /// The place of the file inside of a backup folder, for example "sce_sys/param.json".
    var pathInBackup: String { folder + fileName }

    /// The file of a backup folder, nil when it has none.
    func findIn(_ backup: StorageFolder) throws -> StorageFile? { try backup.fileAt(pathInBackup) }

    /// Everything that looks wrong, in the order of the page.
    func check(_ root: JsonGroup) -> [JsonIssue] {
        let issues = keys.compactMap { key -> JsonIssue? in
            guard let value = root.find(key.parts), let problem = key.problemOf(value) else { return nil }
            return JsonIssue(path: key.path, text: Texts.titled(key.label, problem))
        }
        return issues + checkTogether(root)
    }

    /// Paths of all values that have no own editor, for example keys of newer firmware versions.
    func findUnknown(_ root: JsonGroup) -> [[String]] {
        var found: [[String]] = []
        func search(_ group: JsonGroup, _ parents: [String]) {
            for (name, value) in group.entries {
                let path = parents + [name]
                if keys.contains(where: { $0.parts == path }) { continue }
                // An empty group such as "share": {} is no value.
                let hasKeys = keys.contains { $0.parts.count > path.count && $0.parts.starts(with: path) }
                if hasKeys, let inner = value as? JsonGroup { search(inner, path) } else { found.append(path) }
            }
        }
        search(root, [])
        return found
    }
}
