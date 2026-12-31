import XCTest
@testable import Core

final class HomebrewScriptTests: XCTestCase {
    private let values = Ps5Samples.values

    private func shown(_ script: HomebrewScript) -> String {
        let all = [script.name, script.description, script.payload, script.romFolder, script.mediaFolder, script.arguments, script.environment, script.pictureExtension]
        return all.map { $0 ?? "null" }.joined(separator: "\n")
    }

    private func set(_ script: HomebrewScript, _ property: String, _ value: String) throws {
        switch property {
        case "Name": script.name = value
        case "Description": script.description = value
        case "Payload": script.payload = value
        case "RomFolder": script.romFolder = value
        case "MediaFolder": script.mediaFolder = value
        case "Arguments": try script.setArguments(value)
        default: try script.setEnvironment(value)
        }
    }

    func testReadsAndChangesScriptsLikeTheDesktopProgram() throws {
        let changes = values.lines("script.changes").map { ($0.substringBefore("="), $0.substringAfter("=").replacingOccurrences(of: "\u{1}", with: "\n")) }
        for i in values.samples("script") {
            let script = HomebrewScript.parse(values["script.\(i).in"])
            XCTAssertEqual(shown(script), values["script.\(i).values"])
            XCTAssertEqual(script.toString(), values["script.\(i).in"])
            for (property, value) in changes { try set(script, property, value) }
            XCTAssertEqual(script.toString(), values["script.\(i).out"])
            XCTAssertEqual(shown(script), values["script.\(i).after"])
            XCTAssertEqual(shown(HomebrewScript.parse(script.toBytes())), values["script.\(i).after"])
        }
        func result(_ code: String, _ change: (HomebrewScript) throws -> Void) -> String {
            TestValues.result {
                let script = HomebrewScript.parse(code)
                try change(script)
                return script.toString()
            }
        }
        XCTAssertEqual(values.lines("script.wrong.in").map { code in result("const ARGS = [];") { try $0.setArguments(code) } }.joined(separator: "\n"), values["script.wrong.out"])
        XCTAssertEqual(["", "A: 1", "{A: 1"].map { code in result("const ENVVARS = {B: 2};") { try $0.setEnvironment(code) } }.joined(separator: "\n"), values["script.environment"])
    }

    /// Text with backticks can contain code such as "${window.workingDir}". Only the text behind it is the value, and the code stays when it changes.
    func testLeavesCodeInPathsAlone() {
        let cases: [(code: String, value: String, changed: String)] = [
            ("`${window.workingDir}/media`", "/media", "`${window.workingDir}/new`"),
            ("`${window.workingDir}/media/${name}`", "/media/", "`${window.workingDir}/new${name}`"),
            ("`${window.workingDir}` + '/media'", "/media", "`${window.workingDir}` + '/new'"),
            ("'/media' + `${name}`", "/media", "'/new' + `${name}`"),
            ("window.workingDir + `/media`", "/media", "window.workingDir + `/new`"),
            ("`${window.workingDir}`", "", "`${window.workingDir}/new`"),
            ("`${a ? `${b}/x` : { c: '}' }.c}/media`", "/media", "`${a ? `${b}/x` : { c: '}' }.c}/new`"),
            ("`${a /* } it's */ + \"`\"}/media`", "/media", "`${a /* } it's */ + \"`\"}/new`"),
            ("`${a}/\\${b}\\`c`", "/${b}`c", "`${a}/new`"),
            ("a /* it's */ + '/media'", "/media", "a /* it's */ + '/new'"),
            ("a + ''", "", "a + '/new'"),
        ]
        for (code, value, changed) in cases {
            let text = "const MEDIADIR = \(code);\nreturn { mainText: 'x' };\n"
            let expected = text.replacingOccurrences(of: code, with: changed)
            let script = HomebrewScript.parse(text)
            XCTAssertEqual([script.mediaFolder, script.name], [value, "x"], code)
            script.mediaFolder = value
            XCTAssertEqual(script.toString(), text)
            script.mediaFolder = "/new"
            XCTAssertEqual(script.toString(), expected)
            XCTAssertEqual(script.mediaFolder, "/new", code)
            // What is typed is only text. It must not become code.
            script.mediaFolder = "/${x}`\\'"
            for again in [script, HomebrewScript.parse(script.toBytes())] { XCTAssertEqual([again.mediaFolder, again.name], ["/${x}`\\'", "x"], code) }
            script.mediaFolder = "/new"
            XCTAssertEqual(script.toString(), expected)
        }
    }

    /// A name that the script puts together cannot be edited as text. The names of other entries, which are deeper in the code, do not take its place.
    func testLeavesCalculatedNamesAlone() {
        for code in ["`Doom ${version}`", "title", "'Doom ' + version", "version > 1 ? 'Doom' : 'Doom 2'"] {
            let text = "function a() { return list.map(e => { return { mainText: 'inner' }; }); }\nreturn { mainText: \(code), secondaryText: `Text` };"
            let script = HomebrewScript.parse(text)
            XCTAssertEqual([script.name, script.description], [nil, "Text"], code)
            script.name = "New"
            XCTAssertEqual(script.toString(), text)
            script.description = "`${new}`"
            XCTAssertEqual(script.toString(), text.replacingOccurrences(of: "`Text`", with: "`\\`\\${new}\\``"))
            XCTAssertEqual(script.description, "`${new}`", code)
        }
    }

    func testSurvivesCutOffScripts() {
        for text in [values["script.0.in"], Self.templates] {
            let data = Array(text.utf8)
            for length in 0...data.count {
                let script = HomebrewScript.parse(Array(data[..<length]))
                XCTAssertEqual(script.toBytes(), Array(data[..<length]))
                XCTAssertFalse(shown(script).isEmpty)
            }
        }
    }

    /// Paths with a calculated beginning, with other texts and braces inside of the calculated parts.
    private static let templates = """
        // It's a comment with `one backtick
        async function main() {
            const CWD = window.workingDir;
            const PAYLOAD = `${window.workingDir}/program.elf`;
            const ROMDIR = `${CWD + `${''}/`}roms/`;
            const MEDIADIR = `${ { a: '}' }.a ? CWD : /* } */ "`" }/media/${CWD.length}`;
            const ARGS = [`-x${CWD}`, 'a;b'];
            return {
                mainText: `Player ${CWD}`,
                secondaryText: `Plays "all"
        files`,
                onclick: async () => { return [{ mainText: 'Start', secondaryText: 'inner' }]; }
            };
        }

        """

    func testFindsTheTextOfCalculatedPaths() {
        let script = HomebrewScript.parse(Self.templates)
        XCTAssertEqual(script.payload, "/program.elf")
        XCTAssertEqual(script.romFolder, "roms/")
        XCTAssertEqual(script.mediaFolder, "/media/")
        XCTAssertEqual(script.arguments, "`-x${CWD}`, 'a;b'")
        // The script calculates its name, and the entry of the inner menu is another one.
        XCTAssertNil(script.name)
        XCTAssertEqual(script.description, "Plays \"all\"\nfiles")
        XCTAssertEqual(HomebrewScript.parse("const ROMDIR = `/a`;").romFolder, "/a")
        XCTAssertEqual(HomebrewScript.parse("const ROMDIR = `${window.workingDir}`;").romFolder, "")
        XCTAssertEqual(HomebrewScript.parse("const ROMDIR = window.workingDir /* don't */ + '/a'").romFolder, "/a")
        XCTAssertEqual(HomebrewScript.parse("const ROMDIR = window.workingDir + '/a' + '';").romFolder, "/a")
        XCTAssertNil(HomebrewScript.parse("const ROMDIR = window.workingDir;").romFolder)
        // A text without its end cannot be edited.
        for text in ["const ROMDIR = '/a", "const ROMDIR = '/a\n;", "const ROMDIR = `/a${b", "const ROMDIR = `/a${b}c", "const ROMDIR = '/a\\'"] { XCTAssertNil(HomebrewScript.parse(text).romFolder, text) }
    }

    func testChangesOnlyTheTextOfCalculatedPaths() {
        let script = HomebrewScript.parse(Self.templates)
        script.payload = script.payload
        script.romFolder = script.romFolder
        script.mediaFolder = script.mediaFolder
        script.name = "is calculated"
        XCTAssertEqual(script.toString(), Self.templates)

        script.payload = "/new.elf"
        script.romFolder = "a`b\\${c}"
        script.mediaFolder = "/films/"
        script.description = "New `text`"
        let expected = Self.templates.replacingOccurrences(of: "`${window.workingDir}/program.elf`", with: "`${window.workingDir}/new.elf`")
            .replacingOccurrences(of: "}roms/`", with: "}a\\`b\\\\\\${c}`")
            .replacingOccurrences(of: "}/media/${", with: "}/films/${")
            .replacingOccurrences(of: "`Plays \"all\"\nfiles`", with: "`New \\`text\\``")
        XCTAssertEqual(script.toString(), expected)
        let again = HomebrewScript.parse(script.toBytes())
        XCTAssertEqual([again.payload, again.romFolder, again.mediaFolder, again.description], ["/new.elf", "a`b\\${c}", "/films/", "New `text`"])

        // The folder of the homebrew is not written twice.
        script.payload = "${window.workingDir}/third.elf"
        XCTAssertTrue(script.toString().contains("const PAYLOAD = `${window.workingDir}/third.elf`;"))
        let empty = HomebrewScript.parse("const ROMDIR = `${window.workingDir}`;")
        empty.romFolder = "/roms"
        XCTAssertEqual(empty.toString(), "const ROMDIR = `${window.workingDir}/roms`;")
    }

    func testKeepsEveryByteOfTheFile() throws {
        // A byte order mark, line ends of Windows, a letter that is no UTF-8 and blanks from a web page.
        let start: [UInt8] = [0xEF, 0xBB, 0xBF] + Array("// gr".utf8) + [0xF6, 0xDF] + Array("e\r\nconst\u{A0}PAYLOAD\u{A0}=\u{A0}`${window.workingDir}/ä.elf`;\r\n".utf8)
        let script = HomebrewScript.parse(start)
        XCTAssertEqual(script.payload, "/ä.elf")
        XCTAssertEqual(script.toBytes(), start)
        script.payload = "/ö.elf"
        let place = start.indexOf(Array("ä".utf8))
        XCTAssertEqual(script.toBytes(), start[..<place] + Array("ö".utf8) + start[(place + 2)...])
    }

    func testReadsCodesOfCharacters() {
        XCTAssertEqual(HomebrewScript.parse("return { mainText: '\\u{1F3AE} \\ud83c\\udfae \\ud83c \\u00e4\\x41 \\u{} \\uXY' };").name, "\u{1F3AE} \u{1F3AE} \u{FFFD} äA u{} uXY")
    }

    func testKeepsCommentsInArguments() throws {
        let script = HomebrewScript.parse("const ARGS = [\n    '-a', // don't ask\n    '-b' // [last\n];\nreturn { mainText: 'x' };\n")
        XCTAssertEqual(script.arguments, "'-a', // don't ask\n    '-b' // [last")
        // Without its line break the last bracket would be a part of the comment.
        try script.setArguments("'-c', // don't ask\n    '-b' // [last")
        XCTAssertEqual(script.toString(), "const ARGS = ['-c', // don't ask\n    '-b' // [last\n];\nreturn { mainText: 'x' };\n")
        XCTAssertEqual(script.arguments, "'-c', // don't ask\n    '-b' // [last")
        for wrong in ["'a\nb'", "/* 'a'", "// ;"] { XCTAssertTrue(userMessage { try script.setArguments(wrong) }.hasPrefix("Arguments: ")) }
        let other = HomebrewScript.parse("const ENVVARS = {};")
        XCTAssertEqual(userMessage { try other.setEnvironment("{A: 1 // }") }, "Environment variables: A bracket is not closed.")
        try other.setEnvironment("{A: `1\n2`, /* } */ B: 2}")
        XCTAssertEqual(other.toString(), "const ENVVARS = {A: `1\n2`, /* } */ B: 2};")
        // What follows on the line must not become a part of the comment.
        let list = HomebrewScript.parse("let ENV = {A: 1}, B = 2;")
        try list.setEnvironment("{A: 3} // {}")
        XCTAssertEqual(list.toString(), "let ENV = {A: 3} // {}\n, B = 2;")
    }

    /// Most of the scripts that come with websrv call the variables ENV.
    func testKnowsBothNamesOfTheVariables() throws {
        let rest = "return { mainText: 'x', onclick: async () => { return { env: ENV }; } };"
        let script = HomebrewScript.parse("const DIR = window.workingDir;\nconst ENV = {HOME: DIR,\n    LEVEL: \"1\"};\n" + rest)
        XCTAssertEqual(script.environment, "{HOME: DIR,\n    LEVEL: \"1\"}")
        try script.setEnvironment("{HOME: '/data'}")
        XCTAssertEqual(script.toString(), "const DIR = window.workingDir;\nconst ENV = {HOME: '/data'};\n" + rest)
        XCTAssertEqual(HomebrewScript.parse("const ENV = {B: 2};\nconst ENVVARS = {A: 1};").environment, "{A: 1}")
        XCTAssertNil(HomebrewScript.parse("const ENVIRONMENT = {B: 2};").environment)
    }

    func testIgnoresTheOrderOfNestedMenus() {
        // The main entry comes last and calculates its name.
        let script = HomebrewScript.parse("function items() { return [{ mainText: 'Inner' }]; }\nreturn { mainText: title + '!', secondaryText: 'Main' };")
        XCTAssertNil(script.name)
        XCTAssertEqual(script.description, "Main")
        XCTAssertEqual(HomebrewScript.parse("const a = b ? mainText : 'x';\nreturn { info: { mainText: 'Name' } };").name, "Name")
        XCTAssertEqual(HomebrewScript.parse("function show({ mainText: title }) {}\nfunction main() { return { mainText: 'Name' }; }").name, "Name")
    }

    /// The script of the project dump_runner.
    func testReadsAScriptThatCalculatesItsNames() {
        let text = """
            async function main() {
                const CWD = window.workingDir;
                const PAYLOAD = CWD + '/dump_runner.elf';
                const PARAM_URL = baseURL + '/fs/' + CWD + '/sce_sys/param.json';
                var name = '';
                return {
                    mainText: name,
                    secondaryText: param['titleId'],
                    onclick: async () => {
                        return { path: PAYLOAD, cwd: CWD, args: [PAYLOAD, param['titleId']], daemon: true };
                    }
                };
            }
            """
        let script = HomebrewScript.parse(text)
        XCTAssertEqual(shown(script), "null\nnull\n/dump_runner.elf\nnull\nnull\nnull\nnull\n.jpg")
        script.payload = "/other.elf"
        XCTAssertEqual(script.toString(), text.replacingOccurrences(of: "/dump_runner.elf", with: "/other.elf"))
    }

    func testReadsDeepAndLargeScriptsQuickly() {
        let start = uptime
        let deep = String(repeating: "`${", count: 200_000)
        XCTAssertNil(HomebrewScript.parse("const PAYLOAD = " + deep).name)
        XCTAssertEqual(HomebrewScript.parse(String(repeating: "{[(", count: 200_000) + "const PAYLOAD = '/a';").payload, "/a")
        XCTAssertEqual(HomebrewScript.parse(String(repeating: "const x = 'text'; // comment\n", count: 50_000) + "const PAYLOAD = '/a';").payload, "/a")
        XCTAssertLessThan(uptime - start, 5000)
    }
}
