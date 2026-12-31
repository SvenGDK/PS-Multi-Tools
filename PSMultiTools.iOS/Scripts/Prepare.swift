import Foundation

// Takes texts, icons, colors, pictures, licenses and data from the files of the desktop program, so both programs share one source.
// The project runs it before each build: Prepare <repository> <folder for source code> <folder for resources> [folder with lists of titles]

struct Failure: Error, CustomStringConvertible {
    let description: String
}

let files = FileManager.default
let arguments = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath: $0) }
guard arguments.count >= 3 else {
    print("Prepare <repository> <folder for source code> <folder for resources> [folder with lists of titles]")
    exit(2)
}
let repository = arguments[0], codeFolder = arguments[1], resources = arguments[2]

func read(_ path: String) throws -> String { try String(contentsOf: repository.appendingPathComponent(path), encoding: .utf8) }

/// Writes a file only when its content changes, so the next build does not start from the beginning.
func write(_ text: String, to file: URL) throws {
    let data = Data(text.utf8)
    if (try? Data(contentsOf: file)) == data { return }
    try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: file)
}

func copy(_ source: URL, to target: URL) throws {
    let data = try Data(contentsOf: source)
    if (try? Data(contentsOf: target)) == data { return }
    try files.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: target)
}

func matches(_ pattern: String, in text: String) -> [[String]] {
    let expression = try! NSRegularExpression(pattern: pattern, options: .dotMatchesLineSeparators)
    let whole = text as NSString
    return expression.matches(in: text, range: NSRange(location: 0, length: whole.length)).map { match in
        (0..<match.numberOfRanges).map { match.range(at: $0).location == NSNotFound ? "" : whole.substring(with: match.range(at: $0)) }
    }
}

func lowerFirst(_ text: String) -> String { text.prefix(1).lowercased() + text.dropFirst() }

// MARK: Icons

/// Writes the icons of the desktop program (PSMultiTools/Theme/Icons.axaml) as Swift code.
func writeIcons() throws {
    let icons = matches("<StreamGeometry x:Key=\"Icon\\.(\\w+)\">([^<]+)</StreamGeometry>", in: try read("PSMultiTools/Theme/Icons.axaml"))
    if icons.count < 100 { throw Failure(description: "The icons were not found.") }
    var code = "// Lucide (https://lucide.dev), ISC License. The build creates this file from PSMultiTools/Theme/Icons.axaml.\n\nextension AppIcon {\n"
    for icon in icons { code += "    static let `\(lowerFirst(icon[1]))` = AppIcon(\"\(icon[1])\", \"\(icon[2].trimmingCharacters(in: .whitespacesAndNewlines))\")\n" }
    try write(code + "}\n", to: codeFolder.appendingPathComponent("Icons.swift"))
}

// MARK: Themes

/// Writes the themes of the desktop program (PSMultiTools/Theme/Palettes.axaml) as Swift code, so a color is changed in one place for all programs.
func writePalettes() throws {
    let themes = try read("PSMultiTools/Theme/Palettes.axaml").components(separatedBy: "<ResourceDictionary x:Key=\"").dropFirst()
    if themes.count != 4 { throw Failure(description: "Four themes were expected, not \(themes.count).") }
    func nameOf(_ key: String) -> String { lowerFirst(key.replacingOccurrences(of: ".", with: "")) }
    func color(_ hex: String) -> String { "0x" + (hex.count == 6 ? "FF" + hex : hex) }
    var code = "// The build creates this file from PSMultiTools/Theme/Palettes.axaml.\n\nextension Palette {\n"
    for theme in themes {
        let name = theme.components(separatedBy: "\"")[0].components(separatedBy: ".").last!.trimmingCharacters(in: CharacterSet(charactersIn: "}"))
        var values: [(String, String)] = []
        for match in matches("<SolidColorBrush x:Key=\"([\\w.]+)\" Color=\"#(\\w+)\"/>", in: theme) {
            let key = nameOf(match[1])
            values.append((key, color(match[2])))
            // The page has one color in most themes and a gradient in one.
            if key == "bgApp" { values.append(("bgAppEnd", color(match[2]))) }
        }
        for match in matches("<LinearGradientBrush x:Key=\"([\\w.]+)\".*?Color=\"#(\\w+)\" Offset=\"0\".*?Color=\"#(\\w+)\" Offset=\"1\"", in: theme) {
            values.append((nameOf(match[1]), color(match[2])))
            values.append((nameOf(match[1]) + "End", color(match[3])))
        }
        code += "    static let \(lowerFirst(name)) = Palette(isDark: \(name != "Light"), colors: [\n"
        for (key, value) in values { code += "        .\(key): \(value),\n" }
        code += "    ])\n\n"
    }
    try write(String(code.dropLast()) + "}\n", to: codeFolder.appendingPathComponent("Palettes.swift"))
}

// MARK: Texts

/// Every text in quotes of a source file, also the ones inside of values such as "\(t("none"))". Texts joined with + count as one, too.
func literals(_ code: String) -> Set<String> {
    let signs = Array(code.unicodeScalars)
    var found = Set<String>()
    var i = 0
    func isAt(_ text: String) -> Bool {
        var at = i
        for sign in text.unicodeScalars {
            if at >= signs.count || signs[at] != sign { return false }
            at += 1
        }
        return true
    }
    /// Reads a text from its first quote to the sign behind its last one. `marks` is the number of # in front of a raw text.
    func readText(_ marks: Int) -> String {
        let isLong = isAt("\"\"\"")
        let end = (isLong ? "\"\"\"" : "\"") + String(repeating: "#", count: marks)
        let escape = "\\" + String(repeating: "#", count: marks)
        i += isLong ? 3 : 1
        var text = String.UnicodeScalarView()
        while i < signs.count && !isAt(end) {
            if isAt(escape + "(") {
                i += escape.unicodeScalars.count + 1
                readCode(isValue: true)
            } else if isAt(escape) && marks == 0 && i + 1 < signs.count {
                text.append(signs[i])
                text.append(signs[i + 1])
                i += 2
            } else {
                text.append(signs[i])
                i += 1
            }
        }
        i += end.unicodeScalars.count
        return marks == 0 ? unescape(String(text)) : String(text)
    }
    /// Reads code to its end, or to the bracket that ends a value inside of a text.
    func readCode(isValue: Bool) {
        var depth = 0
        var joined: String?
        while i < signs.count {
            if isAt("//") {
                while i < signs.count && signs[i] != "\n" { i += 1 }
            } else if isAt("/*") {
                while i < signs.count && !isAt("*/") { i += 1 }
                i += 2
            } else if signs[i] == "\"" || isAt("#\"") || isAt("##\"") {
                var marks = 0
                while signs[i] == "#" {
                    marks += 1
                    i += 1
                }
                let text = readText(marks)
                joined = (joined ?? "") + text
                found.insert(text)
                found.insert(joined!)
            } else {
                let sign = signs[i]
                i += 1
                if sign != "+" && !sign.properties.isWhitespace { joined = nil }
                if sign == "(" { depth += 1 } else if sign == ")" {
                    if isValue && depth == 0 { return }
                    depth -= 1
                }
            }
        }
    }
    readCode(isValue: false)
    return found
}

func unescape(_ text: String) -> String {
    if !text.contains("\\") { return text }
    let signs = Array(text.unicodeScalars)
    var result = String.UnicodeScalarView()
    var units: [UInt16] = []
    var i = 0
    func flush() {
        result.append(contentsOf: String(decoding: units, as: UTF16.self).unicodeScalars)
        units = []
    }
    while i < signs.count {
        guard signs[i] == "\\", i + 1 < signs.count else {
            flush()
            result.append(signs[i])
            i += 1
            continue
        }
        let sign = signs[i + 1]
        i += 2
        if sign == "u" {
            // Swift writes \u{2026}, JSON and PO files write \u2026.
            let isSwift = i < signs.count && signs[i] == "{"
            let start = isSwift ? i + 1 : i
            var end = start
            while end < signs.count && (isSwift ? signs[end] != "}" : end < start + 4) { end += 1 }
            let value = UInt32(String(String.UnicodeScalarView(signs[start..<end])), radix: 16) ?? 0xFFFD
            if isSwift { units.append(contentsOf: Array(String(Unicode.Scalar(value) ?? "\u{FFFD}").utf16)) } else { units.append(UInt16(value)) }
            i = isSwift ? end + 1 : end
            continue
        }
        flush()
        switch sign {
        case "n": result.append("\n")
        case "t": result.append("\t")
        case "r": result.append("\r")
        default: result.append(sign)
        }
    }
    flush()
    return String(result)
}

/// The translated entries of a PO file: the English text and its forms. An explanation stands in front of the text, separated by the sign 4.
func entries(_ text: String) -> [(id: String, forms: [String])] {
    text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n\n").compactMap { block in
        var word = ""
        var order: [String] = []
        var values: [String: String] = [:]
        for line in block.components(separatedBy: "\n") {
            if line.hasPrefix("#,") && line.contains("fuzzy") { return nil }
            if line.isEmpty || line.hasPrefix("#") { continue }
            guard let quote = line.firstIndex(of: "\""), let end = line.lastIndex(of: "\""), quote < end else { continue }
            if quote > line.startIndex {
                word = line[..<quote].trimmingCharacters(in: .whitespaces)
                order.append(word)
            }
            values[word, default: ""] += unescape(String(line[line.index(after: quote)..<end]))
        }
        let forms = order.filter { $0.hasPrefix("msgstr") }.map { values[$0]! }
        guard let id = values["msgid"], !id.isEmpty, !forms.isEmpty, !forms.contains("") else { return nil }
        return (values["msgctxt"].map { $0 + "\u{4}" + id } ?? id, forms)
    }
}

/// Packs the translations of the texts that the app uses. Entries end with the sign 0, the English text and its translations are separated by the sign 1.
func packTexts() throws {
    var used = Set<String>()
    for folder in ["Core", "App"] {
        let root = repository.appendingPathComponent("PSMultiTools.iOS/" + folder)
        for case let file as URL in files.enumerator(at: root, includingPropertiesForKeys: nil)! where file.pathExtension == "swift" { used.formUnion(literals(try String(contentsOf: file, encoding: .utf8))) }
    }
    for list in ["downloads.json", "guides.json"] {
        for match in matches("\"(?:category|title|note|section|text)\"\\s*:\\s*\"((?:[^\"\\\\]|\\\\.)*)\"", in: try read("PSMultiTools.Core/Data/" + list)) { used.insert(unescape(match[1])) }
    }
    let translations = try files.contentsOfDirectory(at: repository.appendingPathComponent("Translations"), includingPropertiesForKeys: nil).filter { $0.pathExtension == "po" }
    if translations.count < 17 { throw Failure(description: "Only \(translations.count) languages were found.") }
    // A variant such as Latin American Spanish only has the texts that differ. The app looks for the others in its parent, iOS does not.
    let parents = Dictionary(uniqueKeysWithValues: matches("Language\\(\"([^\"]+)\"[^\\n]*parent: \"([^\"]+)\"\\)", in: try read("PSMultiTools.iOS/Core/Text/Language.swift")).map { ($0[1], $0[2]) })
    for file in translations {
        let code = file.deletingPathExtension().lastPathComponent
        // A text with an explanation is used when both appear in the code.
        let texts = entries(try String(contentsOf: file, encoding: .utf8)).filter { $0.id.components(separatedBy: "\u{4}").allSatisfy(used.contains) }
        try write(texts.map { ([$0.id] + $0.forms).joined(separator: "\u{1}") }.joined(separator: "\u{0}"), to: resources.appendingPathComponent("texts/" + code))
        let others = try parents[code].map { entries(try read("Translations/\($0).po")) } ?? []
        try writeSystemTexts(code, Dictionary((texts + others).map { ($0.id, $0.forms[0]) }) { first, _ in first })
    }
    try writeSystemTexts("en", [:])
}

/// The texts that iOS shows itself, for example when it asks for a permission. Their English words stand in App/Shell/SystemTexts.swift.
func writeSystemTexts(_ code: String, _ translations: [String: String]) throws {
    let source = try read("PSMultiTools.iOS/App/Shell/SystemTexts.swift")
    var lines = ""
    for match in matches("static let (\\w+) = mark\\(\"((?:[^\"\\\\]|\\\\.)*)\"\\)", in: source) {
        let english = unescape(match[2])
        let text = (translations[english] ?? english).replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        lines += "\"\(match[1])\" = \"\(text)\";\n"
    }
    try write(lines, to: resources.appendingPathComponent(code + ".lproj/InfoPlist.strings"))
}

// MARK: Files

func copyFiles() throws {
    func folder(_ path: String, to target: String, only ending: String? = nil) throws {
        let root = repository.appendingPathComponent(path)
        for case let file as URL in files.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey])! {
            guard try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile!, ending == nil || file.pathExtension == ending else { continue }
            let relative = file.standardizedFileURL.path.dropFirst(root.standardizedFileURL.path.count + 1)
            try copy(file, to: resources.appendingPathComponent(target + "/" + relative))
        }
    }
    let kotlin = "PSMultiTools.Android/core/src/main/resources/com/psmultitools/core"
    try folder("PSMultiTools.Core/Data/Install", to: "install")
    try folder("PSMultiTools.Core/Data/Ps2", to: "discs")
    try folder(kotlin + "/builder", to: "builder")
    try folder(kotlin + "/ps5/patches", to: "patches")
    try folder("PSMultiTools/Assets/Consoles", to: "consoles", only: "png")
    for name in ["downloads.json", "guides.json"] { try copy(repository.appendingPathComponent("PSMultiTools.Core/Data/" + name), to: resources.appendingPathComponent("data/" + name)) }
    // The address of the download server is in no source code, see Docs/Building.md. Without the file, the app only has the official addresses.
    let mirror = repository.appendingPathComponent("PSMultiTools.Core/Data/mirror.txt")
    if files.fileExists(atPath: mirror.path) { try copy(mirror, to: resources.appendingPathComponent("data/mirror.txt")) }
    try copy(repository.appendingPathComponent("LICENSE"), to: resources.appendingPathComponent("licenses/AGPL-3.0.txt"))
    for name in ["0BSD", "Apache-2.0", "BSD-2-Clause", "GPL-3.0", "ISC", "LGPL-3.0", "MIT"] {
        try copy(repository.appendingPathComponent("Licenses/\(name).txt"), to: resources.appendingPathComponent("licenses/\(name).txt"))
    }
    // Lists that belong to other developers. Only complete releases have them, see Docs/Building.md.
    guard arguments.count > 3 else { return }
    for name in ["ps1ids.txt", "ps2ids.txt", "dkeydb.html"] {
        let list = arguments[3].appendingPathComponent(name)
        if files.fileExists(atPath: list.path) { try copy(list, to: resources.appendingPathComponent("lists/" + name)) }
    }
}

do {
    try writeIcons()
    try writePalettes()
    try packTexts()
    try copyFiles()
} catch {
    print("error: \(error)")
    exit(1)
}
