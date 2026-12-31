package com.psmultitools.core.ps5

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.net.URLDecoder

/** The scripts have the forms of those that come with websrv. The expected requests are the ones that its page sends for them. */
class HomebrewCommandTest {
    private fun commandOf(script: String?): HomebrewCommand? = HomebrewCommand.of(HomebrewItem("/data/homebrew/App", script != null), script)

    /** The request that starts the homebrew, "-" when only the page of websrv can start it. */
    private fun requestOf(script: String?): String = commandOf(script)?.let { URLDecoder.decode(WebSrv.startPath(it), "UTF-8").removePrefix("/hbldr?pipe=0&") } ?: "-"

    private fun script(constants: String, click: String): String =
        "async function main() {\n    const PAYLOAD = window.workingDir + '/app.elf';\n    $constants\n\n    return {\n        mainText: \"App\",\n        onclick: $click\n    };\n}\n"

    private fun returning(constants: String, values: String): String = script(constants, "async () => {\n            return {\n                $values\n            };\n        }")

    private fun check(cases: List<Pair<String, String>>) {
        for ((script, request) in cases) assertEquals(script, request, requestOf(script))
    }

    @Test
    fun `starts a folder without a script`() = assertEquals("daemon=0&path=/data/homebrew/App/eboot.elf", requestOf(null))

    @Test
    fun `reads what a click returns`() {
        val program = "daemon=0&path=/data/homebrew/App/app.elf"
        check(
            listOf(
                returning("", "path: PAYLOAD") to program,
                returning("", "path: PAYLOAD,\n                args: ''") to program,
                returning("", "path: PAYLOAD, args: '--mode big'") to "$program&args=--mode\\ big",
                returning("const DIR = window.workingDir;", "path: DIR + '/other.elf', cwd: DIR, env: {}, args: []") to "daemon=0&path=/data/homebrew/App/other.elf&cwd=/data/homebrew/App",
                // Without semicolons and with comments.
                returning("const ARGS = ['-menu', \"-joy\"] // don't change\n    const ENVVARS = {CONFIG: window.workingDir + '/config'}", "path: PAYLOAD,\n args: ARGS, /* } */\n env: ENVVARS,") to
                    "$program&args=-menu -joy&env=CONFIG=/data/homebrew/App/config",
                returning("const CWD = window.workingDir + '/data';\n    const ENV = {HOME: CWD,\n        'LEVEL': 1, TITLE: \"a b\"};", "path: PAYLOAD, cwd: CWD, env: ENV") to
                    "$program&env=HOME=/data/homebrew/App/data LEVEL=1 TITLE=a\\ b&cwd=/data/homebrew/App/data",
                returning("const DIR = window.workingDir;", "path: `$D{DIR}/app.elf`, args: ['-c', `$D{DIR}/$D{'a' + ` b`}.cfg`, 'it\\'s \\\\']") to
                    "$program&args=-c /data/homebrew/App/a\\ b.cfg it's\\ \\\\",
                // The program of a background job has to be in the list itself.
                returning("", "path: PAYLOAD, args: [PAYLOAD, 'x'], daemon: true") to "daemon=1&path=/data/homebrew/App/app.elf&args=/data/homebrew/App/app.elf x",
                returning("", "path: PAYLOAD, daemon: false") to program,
                script("", "() => ({ path: PAYLOAD })") to program,
                script("", "function () { return { path: PAYLOAD } }") to program,
                script("", "async function() { return { path: PAYLOAD }; }") to program,
            ),
        )
        assertEquals("/data/homebrew/App/app.elf", commandOf(returning("", "path: PAYLOAD, args: [PAYLOAD], daemon: true"))!!.arguments.single())
        assertEquals("/hbldr?pipe=0&daemon=0&path=%2Fa%20b%2F%C3%A4.elf&args=x%5C%20y%20%26", WebSrv.startPath(HomebrewCommand("/a b/ä.elf", listOf("x y", "&"))))
    }

    @Test
    fun `takes the entry of the homebrew and not one of its menus`() {
        val menu = "options: [{ text: 'Setup', onclick: () => { return { path: window.workingDir + '/setup.elf' }; } }]"
        val list = "const ITEMS = [{ mainText: 'One', onclick: async () => { return { path: '/one.elf' }; } }, { mainText: 'Two', onclick: async () => { return { path: '/two.elf' }; } }];"
        val text = "secondaryText: 'Gr\\u00f6\\u00dfe\\n',"
        check(
            listOf(
                returning(list, "path: PAYLOAD").replace("mainText: \"App\",", "$menu, $text") to "daemon=0&path=/data/homebrew/App/app.elf",
                script(list, "async () => { showCarousel(ITEMS); }") to "-",
                script("", "async () => { return null; }").replace("mainText: \"App\",", "$menu,") to "-",
                "function main() { return { mainText: 'x', $menu }; }" to "-",
                "const ONE = { mainText: 'One', onclick: () => ({ path: '/one.elf' }) };\n" + script("", "async () => { showCarousel([ONE]); }") to "-",
                "function first() { return { onclick: () => ({ path: '/one.elf' }) }; }\n" + returning("", "path: PAYLOAD") to "daemon=0&path=/data/homebrew/App/app.elf",
            ),
        )
    }

    @Test
    fun `leaves everything else to websrv`() {
        val asks = "async () => {\n            const DIR = await pickDirectory('', 'Select...');\n            return DIR ? { path: PAYLOAD, cwd: DIR, daemon: true } : {};\n        }"
        val file = "async () => {\n            let file = await pickFile('', 'Select video...', true);\n            return { path: PAYLOAD, args: ['-fs', file] };\n        }"
        val clicks = listOf(asks, file, "start", "async () => { return start(); }", "async (x) => { return { path: PAYLOAD }; }", "async () => { return [{ path: PAYLOAD }]; }").map { script("", it) }
        val values = listOf(
            "path: 'app.elf'", "path: PAYLOAD_PATH", "path: 5", "args: ['a']", "path: PAYLOAD, mode: 1", "path: PAYLOAD, args: [PAYLOAD, param['titleId']]", "path: PAYLOAD, args: ['a\\nb']",
            "path: PAYLOAD, args: [1]", "path: PAYLOAD, args: ['-n' + 5]", "path: PAYLOAD, args: {}", "path: PAYLOAD, env: { A: ['b'] }", "path: PAYLOAD, env: 'A=b'", "path: PAYLOAD, cwd: 1",
            "path: PAYLOAD, daemon: 'yes'", "path: isBig ? PAYLOAD : '/b.elf'", "path: PAYLOAD.trim()", "path: PAYLOAD + EXTRA", "PAYLOAD", "...ALL",
        ).map { returning("", it) }
        val constants = listOf(
            "let ARGS = ['-a'];\nARGS.push('-b');", "let ARGS = ['-a'];\nARGS[0] = '-b';", "let ARGS = ['-a'];\nARGS = [];", "let ARGS = '-a';\nARGS += 'b';", "let ARGS = ['-a'];\nlet ARGS = ['-b'];",
            "const ARGS = OTHER;\nconst OTHER = ARGS;", "const ARGS = getArguments();", "const ARGS = isBig ? ['-a'] : [];", "const ARGS = ['-a']\n    .concat('-b');", "const ARGS = [`$D{name}`];",
        ).map { returning(it, "path: PAYLOAD, args: ARGS") }
        check((clicks + values + constants).map { it to "-" })
        assertEquals("-", requestOf(returning("", "path: PAYLOAD").replace("onclick: async () =>", "async onclick()")))
        assertEquals("-", requestOf(returning("", "path: PAYLOAD").replace("    return {\n        mainText", "    if (x) return { onclick: 1 };\n    return {\n        mainText")))
        assertNull(HomebrewCommand.of(HomebrewItem("/data/homebrew/App", true), null))
    }

    @Test
    fun `survives cut off and endless scripts`() {
        val start = System.nanoTime()
        val text = returning("const DIR = window.workingDir; // don't\n const ARGS = [`$D{DIR}/$D{'a'}`, \"b\"]; /* x */", "path: PAYLOAD, args: ARGS")
        assertEquals("daemon=0&path=/data/homebrew/App/app.elf&args=/data/homebrew/App/a b", requestOf(text))
        for (length in 0 until text.length - "\n    };\n}\n".length) assertEquals("-", requestOf(text.take(length)))
        val doubles = (1..60).joinToString("\n") { "const A$it = A${it - 1} + A${it - 1};" }
        val many = (1..5000).joinToString("\n") { "const A$it = [A${it - 1}];" }
        for (constants in listOf("(".repeat(100_000), "`$D{".repeat(80_000), "const A0 = 'xxxxxxxx';\n$doubles", "const A0 = 'x';\n$many", "const A60 = [" + "'x', ".repeat(40_000) + "];")) {
            assertEquals("-", requestOf(returning(constants, "path: PAYLOAD, args: [A60, A5000]")))
        }
        assertEquals("-", requestOf(" ".repeat(1 shl 20) + text))
        assertTrue("${(System.nanoTime() - start) / 1_000_000} ms", System.nanoTime() - start < 20_000_000_000)
    }

    private companion object {
        const val D = "$"
    }
}
