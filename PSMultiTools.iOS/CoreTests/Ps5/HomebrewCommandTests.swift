import XCTest
@testable import Core

/// The scripts have the forms of those that come with websrv. The expected requests are the ones that its page sends for them.
final class HomebrewCommandTests: XCTestCase {
    private static let program = "daemon=0&path=/data/homebrew/App/app.elf"

    private func commandOf(_ script: String?) -> HomebrewCommand? {
        HomebrewCommand.of(HomebrewItem(path: "/data/homebrew/App", hasScript: script != nil), script.map(HomebrewScript.parse))
    }

    /// The request that starts the homebrew, "-" when only the page of websrv can start it.
    private func requestOf(_ script: String?) -> String { commandOf(script).map { WebSrv.startPath($0).removingPercentEncoding!.removePrefix("/hbldr?pipe=0&") } ?? "-" }

    private func script(_ constants: String, _ click: String) -> String {
        "async function main() {\n    const PAYLOAD = window.workingDir + '/app.elf';\n    \(constants)\n\n    return {\n        mainText: \"App\",\n        onclick: \(click)\n    };\n}\n"
    }

    private func returning(_ constants: String, _ values: String) -> String {
        script(constants, "async () => {\n            return {\n                \(values)\n            };\n        }")
    }

    private func check(_ cases: [(script: String, request: String)]) { for (script, request) in cases { XCTAssertEqual(requestOf(script), request, script) } }

    func testStartsAFolderWithoutAScript() { XCTAssertEqual(requestOf(nil), "daemon=0&path=/data/homebrew/App/eboot.elf") }

    func testReadsWhatAClickReturns() {
        let program = Self.program
        check([
            (returning("", "path: PAYLOAD"), program),
            (returning("", "path: PAYLOAD,\n                args: ''"), program),
            (returning("", "path: PAYLOAD, args: '--mode big'"), program + "&args=--mode\\ big"),
            (returning("const DIR = window.workingDir;", "path: DIR + '/other.elf', cwd: DIR, env: {}, args: []"), "daemon=0&path=/data/homebrew/App/other.elf&cwd=/data/homebrew/App"),
            // Without semicolons and with comments.
            (returning("const ARGS = ['-menu', \"-joy\"] // don't change\n    const ENVVARS = {CONFIG: window.workingDir + '/config'}", "path: PAYLOAD,\n args: ARGS, /* } */\n env: ENVVARS,"),
             program + "&args=-menu -joy&env=CONFIG=/data/homebrew/App/config"),
            (returning("const CWD = window.workingDir + '/data';\n    const ENV = {HOME: CWD,\n        'LEVEL': 1, TITLE: \"a b\"};", "path: PAYLOAD, cwd: CWD, env: ENV"),
             program + "&env=HOME=/data/homebrew/App/data LEVEL=1 TITLE=a\\ b&cwd=/data/homebrew/App/data"),
            (returning("const DIR = window.workingDir;", "path: `${DIR}/app.elf`, args: ['-c', `${DIR}/${'a' + ` b`}.cfg`, 'it\\'s \\\\']"), program + "&args=-c /data/homebrew/App/a\\ b.cfg it's\\ \\\\"),
            // The program of a background job has to be in the list itself.
            (returning("", "path: PAYLOAD, args: [PAYLOAD, 'x'], daemon: true"), "daemon=1&path=/data/homebrew/App/app.elf&args=/data/homebrew/App/app.elf x"),
            (returning("", "path: PAYLOAD, daemon: false"), program),
            (script("", "() => ({ path: PAYLOAD })"), program),
            (script("", "function () { return { path: PAYLOAD } }"), program),
            (script("", "async function() { return { path: PAYLOAD }; }"), program),
        ])
        XCTAssertEqual(commandOf(returning("", "path: PAYLOAD, args: [PAYLOAD], daemon: true"))?.arguments, ["/data/homebrew/App/app.elf"])
        XCTAssertEqual(WebSrv.startPath(HomebrewCommand(program: "/a b/ä.elf", arguments: ["x y", "&"])), "/hbldr?pipe=0&daemon=0&path=%2Fa%20b%2F%C3%A4.elf&args=x%5C%20y%20%26")
    }

    func testTakesTheEntryOfTheHomebrewAndNotOneOfItsMenus() {
        let menu = "options: [{ text: 'Setup', onclick: () => { return { path: window.workingDir + '/setup.elf' }; } }]"
        let list = "const ITEMS = [{ mainText: 'One', onclick: async () => { return { path: '/one.elf' }; } }, { mainText: 'Two', onclick: async () => { return { path: '/two.elf' }; } }];"
        let name = "mainText: \"App\","
        check([
            (returning(list, "path: PAYLOAD").replacingOccurrences(of: name, with: menu + ", secondaryText: 'Gr\\u00f6\\u00dfe\\n',"), Self.program),
            (script(list, "async () => { showCarousel(ITEMS); }"), "-"),
            (script("", "async () => { return null; }").replacingOccurrences(of: name, with: menu + ","), "-"),
            ("function main() { return { mainText: 'x', \(menu) }; }", "-"),
            ("const ONE = { mainText: 'One', onclick: () => ({ path: '/one.elf' }) };\n" + script("", "async () => { showCarousel([ONE]); }"), "-"),
            ("function first() { return { onclick: () => ({ path: '/one.elf' }) }; }\n" + returning("", "path: PAYLOAD"), Self.program),
        ])
    }

    func testLeavesEverythingElseToWebsrv() {
        let asks = "async () => {\n            const DIR = await pickDirectory('', 'Select...');\n            return DIR ? { path: PAYLOAD, cwd: DIR, daemon: true } : {};\n        }"
        let file = "async () => {\n            let file = await pickFile('', 'Select video...', true);\n            return { path: PAYLOAD, args: ['-fs', file] };\n        }"
        let clicks = [asks, file, "start", "async () => { return start(); }", "async (x) => { return { path: PAYLOAD }; }", "async () => { return [{ path: PAYLOAD }]; }"].map { script("", $0) }
        let values = [
            "path: 'app.elf'", "path: PAYLOAD_PATH", "path: 5", "args: ['a']", "path: PAYLOAD, mode: 1", "path: PAYLOAD, args: [PAYLOAD, param['titleId']]", "path: PAYLOAD, args: ['a\\nb']",
            "path: PAYLOAD, args: [1]", "path: PAYLOAD, args: ['-n' + 5]", "path: PAYLOAD, args: {}", "path: PAYLOAD, env: { A: ['b'] }", "path: PAYLOAD, env: 'A=b'", "path: PAYLOAD, cwd: 1",
            "path: PAYLOAD, daemon: 'yes'", "path: isBig ? PAYLOAD : '/b.elf'", "path: PAYLOAD.trim()", "path: PAYLOAD + EXTRA", "PAYLOAD", "...ALL",
        ].map { returning("", $0) }
        let constants = [
            "let ARGS = ['-a'];\nARGS.push('-b');", "let ARGS = ['-a'];\nARGS[0] = '-b';", "let ARGS = ['-a'];\nARGS = [];", "let ARGS = '-a';\nARGS += 'b';", "let ARGS = ['-a'];\nlet ARGS = ['-b'];",
            "const ARGS = OTHER;\nconst OTHER = ARGS;", "const ARGS = getArguments();", "const ARGS = isBig ? ['-a'] : [];", "const ARGS = ['-a']\n    .concat('-b');", "const ARGS = [`${name}`];",
        ].map { returning($0, "path: PAYLOAD, args: ARGS") }
        check((clicks + values + constants).map { ($0, "-") })
        let start = returning("", "path: PAYLOAD")
        XCTAssertEqual(requestOf(start.replacingOccurrences(of: "onclick: async () =>", with: "async onclick()")), "-")
        XCTAssertEqual(requestOf(start.replacingOccurrences(of: "    return {\n        mainText", with: "    if (x) return { onclick: 1 };\n    return {\n        mainText")), "-")
        XCTAssertNil(HomebrewCommand.of(HomebrewItem(path: "/data/homebrew/App", hasScript: true), nil))
    }

    func testSurvivesCutOffAndEndlessScripts() {
        let start = uptime
        let text = returning("const DIR = window.workingDir; // don't\n const ARGS = [`${DIR}/${'a'}`, \"b\"]; /* x */", "path: PAYLOAD, args: ARGS")
        XCTAssertEqual(requestOf(text), Self.program + "&args=/data/homebrew/App/a b")
        for length in 0..<text.count - "\n    };\n}\n".count { XCTAssertEqual(requestOf(String(text.prefix(length))), "-") }
        let doubles = (1...60).map { "const A\($0) = A\($0 - 1) + A\($0 - 1);" }.joined(separator: "\n")
        let many = (1...5000).map { "const A\($0) = [A\($0 - 1)];" }.joined(separator: "\n")
        let brackets = String(repeating: "(", count: 100_000), texts = String(repeating: "`${", count: 80_000), list = "const A60 = [" + String(repeating: "'x', ", count: 40_000) + "];"
        for constants in [brackets, texts, "const A0 = 'xxxxxxxx';\n" + doubles, "const A0 = 'x';\n" + many, list] {
            XCTAssertEqual(requestOf(returning(constants, "path: PAYLOAD, args: [A60, A5000]")), "-")
        }
        XCTAssertEqual(requestOf(String(repeating: " ", count: 1 << 20) + text), "-")
        XCTAssertLessThan(uptime - start, 20_000)
    }
}
