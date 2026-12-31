import Foundation

/// What starts a homebrew on the console: the same that websrv starts when the user chooses the homebrew on its page.
struct HomebrewCommand {
    let program: String
    var arguments: [String] = []
    var environment: [(name: String, value: String)] = []
    /// Working folder, nil for the main folder of the console.
    var folder: String?
    /// True for a program without a picture. Then its own path is the first argument. Programs with a picture get it from websrv.
    var isBackground = false

    /// Nil when the script does more than to return the program, for example when it asks for a file or shows a list of ROMs. Then only the page of websrv can start
    /// the homebrew, because it runs the script.
    static func of(_ item: HomebrewItem, _ script: HomebrewScript?) -> HomebrewCommand? {
        if !item.hasScript { return HomebrewCommand(program: RemotePath.combine(item.path, Homebrew.programName)) }
        return script.flatMap { ClickReader(item.path).read($0.toString()) }
    }
}

/// A piece of the code. Comments and blanks are left out.
private struct Token {
    enum Kind { case word, text, sign }

    let kind: Kind
    let text: String
    /// True at the start of a line.
    let isFirst: Bool
}

/// A value that the script has in its code.
private indirect enum ScriptValue {
    case text(String)
    case number(Int)
    case truth(Bool)
    case list([ScriptValue])
    case object([(name: String, value: ScriptValue)])
}

/// Finds out what homebrew.js returns after a click without running it. This works for scripts whose click only returns the program with its values, as long as these
/// consist of texts, constants and the folder of the homebrew.
private final class ClickReader {
    private static let maxText = 4096
    private static let maxDepth = 50
    private static let names: Set<String> = ["path", "args", "env", "cwd", "daemon"]
    private static let declarations: Set<String> = ["const", "let", "var"]
    private static let openings: Set<String> = ["(", "[", "{"]
    private static let closings: Set<String> = [")", "]", "}"]
    private static let ends: Set<String> = [";", ",", "}"]

    /// The folder of the homebrew.
    private let folder: String
    private var tokens: [Token] = []
    private var constants: [String: ScriptValue?] = [:]
    private var at = 0
    private var depth = 0

    init(_ folder: String) { self.folder = folder }

    func read(_ code: String) -> HomebrewCommand? {
        guard let tokens = CodeSplitter.split(code) else { return nil }
        self.tokens = tokens
        guard let result = click(), result.allSatisfy({ Self.names.contains($0.name) }) else { return nil }
        func value(_ name: String) -> ScriptValue? { result.first { $0.name == name }?.value }

        guard case .text(let program)? = value("path"), program.hasPrefix("/") else { return nil }
        var command = HomebrewCommand(program: program)
        switch value("args") {
        case nil: break
        // A text is one argument, also with blanks.
        case .text(let text): command.arguments = [text]
        case .list(let list):
            for item in list {
                guard case .text(let text) = item else { return nil }
                command.arguments.append(text)
            }
        default: return nil
        }
        command.arguments.removeAll(where: \.isEmpty)
        switch value("env") {
        case nil: break
        case .object(let entries):
            for (name, value) in entries {
                switch value {
                case .text(let text): command.environment.append((name, text))
                case .number(let number): command.environment.append((name, String(number)))
                default: return nil
                }
            }
        default: return nil
        }
        switch value("cwd") {
        case nil: break
        case .text(let text): command.folder = text
        default: return nil
        }
        switch value("daemon") {
        case nil: break
        case .truth(let isOn): command.isBackground = isOn
        default: return nil
        }
        return command
    }

    /// The object that a click on the homebrew returns. The entry of the homebrew is what main() returns. Its menus and lists have clicks of their own.
    private func click() -> [(name: String, value: ScriptValue)]? {
        guard let main = search(0, "function", "main", "(", ")", "{"), let entry = search(main, "return", "{"), let click = search(entry, "onclick", ":") else { return nil }
        at = click
        take("async")
        guard take("(", ")", "=", ">") || take("function", "(", ")") else { return nil }
        let isShort = take("(", "{")
        guard isShort || take("{", "return", "{"), let result = entries() else { return nil }
        if !isShort { take(";") }
        return take(isShort ? ")" : "}") ? result : nil
    }

    /// The place behind these words and signs. They have to stand on the same level of brackets as `start`. Nil when they are missing there or come twice.
    private func search(_ start: Int, _ texts: String...) -> Int? {
        var level = 0
        var places: [Int] = []
        for i in start..<tokens.count {
            if level == 0 && isAt(i, texts) { places.append(i + texts.count) }
            if tokens[i].kind == .sign && Self.openings.contains(tokens[i].text) { level += 1 }
            if tokens[i].kind == .sign && Self.closings.contains(tokens[i].text) {
                level -= 1
                if level < 0 { break }
            }
        }
        return places.count == 1 ? places[0] : nil
    }

    // MARK: Values

    /// The value of an expression. Nil when only the running script knows it.
    private func value() -> ScriptValue? {
        if depth >= Self.maxDepth { return nil }
        depth += 1
        defer { depth -= 1 }
        var result = term()
        while result != nil && take("+") {
            guard case .text(let first)? = result, case .text(let second)? = term(), first.utf8.count + second.utf8.count <= Self.maxText else { return nil }
            result = .text(first + second)
        }
        return result
    }

    private func term() -> ScriptValue? {
        guard at < tokens.count else { return nil }
        let token = tokens[at]
        at += 1
        if token.kind == .text { return .text(token.text) }
        switch token.text {
        case "window.workingDir": return .text(folder)
        case "true": return .truth(true)
        case "false": return .truth(false)
        case "(":
            let result = value()
            return take(")") ? result : nil
        case "[": return list()
        case "{": return entries().map(ScriptValue.object)
        default:
            if token.kind == .sign { return nil }
            return token.text.toInt().map(ScriptValue.number) ?? constant(token.text)
        }
    }

    /// The rest of a list behind its first bracket.
    private func list() -> ScriptValue? {
        var result: [ScriptValue] = []
        while !take("]") {
            guard let item = value() else { return nil }
            result.append(item)
            if !take(",") && !isAt(at, ["]"]) { return nil }
        }
        return .list(result)
    }

    /// The rest of an object behind its first brace.
    private func entries() -> [(name: String, value: ScriptValue)]? {
        var result: [(name: String, value: ScriptValue)] = []
        while !take("}") {
            guard at < tokens.count, tokens[at].kind != .sign else { return nil }
            let name = tokens[at].text
            at += 1
            guard take(":"), let value = value() else { return nil }
            if let place = result.firstIndex(where: { $0.name == name }) { result[place].value = value } else { result.append((name, value)) }
            if !take(",") && !isAt(at, ["}"]) { return nil }
        }
        return result
    }

    private func constant(_ name: String) -> ScriptValue? {
        if let known = constants[name] { return known }
        // This is the answer for a constant that needs itself.
        constants[name] = .some(nil)
        let result = find(name)
        constants[name] = .some(result)
        return result
    }

    /// The value of a constant that the script sets once and does not change later.
    private func find(_ name: String) -> ScriptValue? {
        let places = tokens.indices.filter { tokens[$0].kind == .word && tokens[$0].text == name }
        let set = places.filter { $0 > 0 && Self.declarations.contains(tokens[$0 - 1].text) && isAt($0 + 1, ["="]) }
        guard set.count == 1, !places.contains(where: { $0 != set[0] && isChange($0 + 1) }) else { return nil }
        if tokens.contains(where: { $0.kind == .word && $0.text.hasPrefix(name + ".") }) { return nil }
        let back = at
        defer { at = back }
        at = set[0] + 2
        let result = value()
        if at >= tokens.count { return result }
        let next = tokens[at]
        let isComplete = next.kind == .sign ? Self.ends.contains(next.text) : next.kind == .word && next.isFirst
        return isComplete ? result : nil
    }

    /// True for what follows the name in "name = 1", "name[0] = 1", "name += 1" and "(name) => 1".
    private func isChange(_ place: Int) -> Bool { isAt(place, ["="]) || isAt(place, ["["]) || (isAt(place + 1, ["="]) && tokens[place].kind == .sign) }

    /// True when these words and signs follow each other from `place` on.
    private func isAt(_ place: Int, _ texts: [String]) -> Bool {
        place + texts.count <= tokens.count && texts.indices.allSatisfy { tokens[place + $0].kind != .text && tokens[place + $0].text == texts[$0] }
    }

    /// Moves behind these words and signs when they are next.
    @discardableResult
    private func take(_ texts: String...) -> Bool {
        if !isAt(at, texts) { return false }
        at += texts.count
        return true
    }
}

/// Splits code into words, texts and signs. `a${b}c` becomes ("a" + (b) + "c"), so the values need no rules for it.
private struct CodeSplitter {
    /// The scripts of real homebrew have a few thousand characters.
    private static let maxCode = 1 << 18
    private let code: [Unicode.Scalar]
    private var tokens: [Token] = []
    private var i = 0
    private var isFirst = true
    /// The number of open braces in each "${...}" that the place is in.
    private var braces: [Int] = []

    /// Nil when a text has no end.
    static func split(_ code: String) -> [Token]? {
        var splitter = CodeSplitter(code: Array(code.unicodeScalars.prefix(maxCode + 1)))
        return splitter.code.count <= maxCode && splitter.run() ? splitter.tokens : nil
    }

    private init(code: [Unicode.Scalar]) { self.code = code }

    private mutating func run() -> Bool {
        while i < code.count {
            let sign = code[i]
            if sign == "\n" { isFirst = true }
            if sign == "/" && isNext("/", 1) {
                i = code[i...].firstIndex(of: "\n") ?? code.count
            } else if sign == "/" && isNext("*", 1) {
                skipComment()
            } else if sign.properties.isWhitespace || sign == "\u{FEFF}" {
                i += 1
            } else if sign == "'" || sign == "\"" || sign == "`" {
                i += 1
                if sign == "`" { add(.sign, "(") }
                if !addText(sign) { return false }
            } else if sign == "}" && braces.last == 0 {
                i += 1
                braces.removeLast()
                add(.sign, ")")
                add(.sign, "+")
                if !addText("`") { return false }
            } else if Self.isWord(sign) {
                let start = i
                while i < code.count && (Self.isWord(code[i]) || (code[i] == "." && i + 1 < code.count && Self.isWord(code[i + 1]))) { i += 1 }
                add(.word, Self.text(code[start..<i]))
            } else {
                if !braces.isEmpty && sign == "{" { braces[braces.count - 1] += 1 }
                if !braces.isEmpty && sign == "}" { braces[braces.count - 1] -= 1 }
                add(.sign, String(sign))
                i += 1
            }
        }
        return true
    }

    private mutating func add(_ kind: Token.Kind, _ text: String) {
        tokens.append(Token(kind: kind, text: text, isFirst: isFirst))
        isFirst = false
    }

    private func isNext(_ sign: Unicode.Scalar, _ distance: Int) -> Bool { i + distance < code.count && code[i + distance] == sign }

    private mutating func skipComment() {
        i += 2
        while i < code.count && !(code[i] == "*" && isNext("/", 1)) { i += 1 }
        i = min(i + 2, code.count)
    }

    /// Reads a text up to its end or up to the next "${". False when it has no end.
    private mutating func addText(_ quote: Unicode.Scalar) -> Bool {
        var text: [Unicode.Scalar] = []
        var isPlain = true
        while i < code.count {
            let sign = code[i]
            i += 1
            let isCode = sign == "$" && quote == "`" && i < code.count && code[i] == "{"
            if sign == quote || isCode {
                add(isPlain ? .text : .sign, isPlain ? Self.text(text[...]) : "\\")
                if isCode {
                    i += 1
                    add(.sign, "+")
                    add(.sign, "(")
                    braces.append(0)
                } else if quote == "`" {
                    add(.sign, ")")
                }
                return true
            }
            if sign == "\n" && quote != "`" { return false }
            if sign != "\\" {
                text.append(sign)
            } else if i < code.count {
                // Codes such as \n have no place in a path or an argument, so a text with one is no value here.
                if Self.isLetterOrDigit(code[i]) || code[i].properties.isWhitespace { isPlain = false }
                text.append(code[i])
                i += 1
            }
        }
        return false
    }

    private static func text(_ signs: ArraySlice<Unicode.Scalar>) -> String {
        var result = String.UnicodeScalarView()
        result.append(contentsOf: signs)
        return String(result)
    }

    private static func isLetterOrDigit(_ sign: Unicode.Scalar) -> Bool { sign.properties.isAlphabetic || sign.properties.numericType != nil }

    private static func isWord(_ sign: Unicode.Scalar) -> Bool { sign == "_" || sign == "$" || isLetterOrDigit(sign) }
}
