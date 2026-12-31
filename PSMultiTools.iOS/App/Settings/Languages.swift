import UIKit

/// Loads the translations. The build packs them from the folder Translations of the repository.
@MainActor
enum Languages {
    /// iOS keeps the language of a single app under this name. The page of the app in the settings of iOS changes it, too.
    private static let key = "AppleLanguages"
    /// The last choice inside of the app. When iOS has another one, the user has changed it in the settings of iOS.
    private static let own = "ChosenLanguage"

    /// Switches the texts to the language of the settings, or to the best one for the system.
    static func apply(_ settings: SettingsStore) {
        let chosen = (UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")?[key] as? [String])?.first
        let code = chosen.flatMap(Language.forTag)?.code
        if chosen != UserDefaults.standard.string(forKey: own) {
            settings.update { $0.language = code }
            UserDefaults.standard.set(chosen, forKey: own)
        }
        let language = Language.find(settings.current.language) ?? ofSystem
        if language != Texts.current { load(language) }
    }

    /// Saves the choice of the user. Nil means the language of the system.
    static func choose(_ settings: SettingsStore, _ language: Language?) {
        settings.update { $0.language = language?.code }
        if let language { UserDefaults.standard.set([language.code], forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
        UserDefaults.standard.set(language?.code, forKey: own)
        load(language ?? ofSystem)
    }

    private static var ofSystem: Language {
        let system = UserDefaults(suiteName: "Apple Global Domain")?.stringArray(forKey: key) ?? Locale.preferredLanguages
        return system.lazy.compactMap(Language.forTag).first ?? .english
    }

    private static func load(_ language: Language) {
        var texts: [String: [String]] = [:]
        // Texts that are the same in both variants of a language are only in one file.
        if let parent = language.parent { texts = read(parent) }
        texts.merge(read(language.code)) { $1 }
        Texts.use(language, texts)
        // Bars, menus and dialogs of the system follow the direction of the language, too.
        UIView.appearance().semanticContentAttribute = language.isRightToLeft ? .forceRightToLeft : .forceLeftToRight
    }

    private static func read(_ code: String) -> [String: [String]] {
        guard code != Language.english.code, let text = AppFiles.text("texts/" + code) else { return [:] }
        var texts: [String: [String]] = [:]
        for entry in text.split(separator: "\u{0}") {
            let parts = entry.split(separator: "\u{1}", omittingEmptySubsequences: false).map(String.init)
            texts[parts[0]] = Array(parts.dropFirst())
        }
        return texts
    }
}

/// Files that are part of the app.
enum AppFiles {
    static func url(_ path: String) -> URL { Bundle.main.bundleURL.appendingPathComponent(path) }

    static func data(_ path: String) throws -> [UInt8] {
        do { return [UInt8](try Data(contentsOf: url(path))) } catch { throw FileNotFoundException(path, cause: error) }
    }

    /// Nil when this version does not have the file.
    static func text(_ path: String) -> String? { (try? data(path)).map { String(decoding: $0, as: UTF8.self) } }

    static func names(_ folder: String) -> [String] { (try? FileManager.default.contentsOfDirectory(atPath: url(folder).path)) ?? [] }
}
