package com.psmultitools.core.ps5

import com.psmultitools.core.net.RemotePath

/**
 * What starts a homebrew on the console: the same that websrv starts when the user chooses the homebrew on its page.
 * @property folder Working folder, null for the main folder of the console.
 * @property isBackground True for a program without a picture. Then its own path is the first argument. Programs with a picture get it from websrv.
 */
class HomebrewCommand internal constructor(
    val program: String,
    val arguments: List<String> = emptyList(),
    val environment: Map<String, String> = emptyMap(),
    val folder: String? = null,
    val isBackground: Boolean = false,
) {
    internal companion object {
        /**
         * Null when the script does more than to return the program, for example when it asks for a file or shows a list of ROMs. Then only the page of websrv can start
         * the homebrew, because it runs the script.
         */
        fun of(item: HomebrewItem, script: String?): HomebrewCommand? =
            if (item.hasScript) script?.let { ClickReader(item.path).read(it) } else HomebrewCommand(RemotePath.combine(item.path, Homebrew.PROGRAM_NAME))
    }
}

/**
 * Finds out what homebrew.js returns after a click without running it. This works for scripts whose click only returns the program with its values, as long as these
 * consist of texts, constants and the folder of the homebrew.
 * @property folder The folder of the homebrew.
 */
private class ClickReader(private val folder: String) {
    private enum class Kind { Word, Text, Sign }

    /** [isFirst] is true at the start of a line. */
    private class Token(val kind: Kind, val text: String, val isFirst: Boolean)

    private val tokens = ArrayList<Token>()
    private val constants = HashMap<String, Any?>()
    private var at = 0
    private var depth = 0

    fun read(code: String): HomebrewCommand? {
        if (code.length > MAX_CODE || !split(code)) return null
        val result = click() ?: return null
        val program = result["path"] as? String ?: return null
        if (!program.startsWith("/") || !names.containsAll(result.keys)) return null
        val arguments = when (val value = result["args"]) {
            null -> emptyList()
            // A text is one argument, also with blanks.
            is String -> listOf(value)
            is List<*> -> value.map { it as? String ?: return null }
            else -> return null
        }
        val environment = (result["env"] ?: emptyMap<String, Any>()) as? Map<*, *> ?: return null
        if (environment.values.any { it !is String && it !is Int }) return null
        val place = result["cwd"]
        if (place != null && place !is String) return null
        val isBackground = (result["daemon"] ?: false) as? Boolean ?: return null
        return HomebrewCommand(program, arguments.filter { it.isNotEmpty() }, environment.entries.associate { "${it.key}" to "${it.value}" }, place, isBackground)
    }

    /** The object that a click on the homebrew returns. The entry of the homebrew is what main() returns. Its menus and lists have clicks of their own. */
    private fun click(): Map<String, Any>? {
        val main = search(0, "function", "main", "(", ")", "{") ?: return null
        val entry = search(main, "return", "{") ?: return null
        at = search(entry, "onclick", ":") ?: return null
        take("async")
        if (!take("(", ")", "=", ">") && !take("function", "(", ")")) return null
        val isShort = take("(", "{")
        if (!isShort && !take("{", "return", "{")) return null
        val result = entries() ?: return null
        if (!isShort) take(";")
        return result.takeIf { take(if (isShort) ")" else "}") }
    }

    /** The place behind these words and signs. They have to stand on the same level of brackets as [start]. Null when they are missing there or come twice. */
    private fun search(start: Int, vararg texts: String): Int? {
        var level = 0
        val places = ArrayList<Int>()
        for (i in start until tokens.size) {
            if (level == 0 && isAt(i, *texts)) places += i + texts.size
            if (tokens[i].kind == Kind.Sign && tokens[i].text in openings) level++
            if (tokens[i].kind == Kind.Sign && tokens[i].text in closings && --level < 0) break
        }
        return places.singleOrNull()
    }

    // Values

    /** The value of an expression: a text, a number, a truth value, a list or an object. Null when only the running script knows it. */
    private fun value(): Any? {
        if (depth >= MAX_DEPTH) return null
        depth++
        var result = term()
        while (result != null && take("+")) {
            val next = term()
            result = if (result is String && next is String && result.length + next.length <= MAX_TEXT) result + next else null
        }
        depth--
        return result
    }

    private fun term(): Any? {
        val token = tokens.getOrNull(at++) ?: return null
        if (token.kind == Kind.Text) return token.text
        return when (token.text) {
            "window.workingDir" -> folder
            "true" -> true
            "false" -> false
            "(" -> value()?.takeIf { take(")") }
            "[" -> list()
            "{" -> entries()
            else -> if (token.kind == Kind.Word) token.text.toIntOrNull() ?: constant(token.text) else null
        }
    }

    /** The rest of a list behind its first bracket. */
    private fun list(): List<Any>? {
        val result = ArrayList<Any>()
        while (!take("]")) {
            result += value() ?: return null
            if (!take(",") && !isAt(at, "]")) return null
        }
        return result
    }

    /** The rest of an object behind its first brace. */
    private fun entries(): Map<String, Any>? {
        val result = LinkedHashMap<String, Any>()
        while (!take("}")) {
            val name = tokens.getOrNull(at++)?.takeIf { it.kind != Kind.Sign } ?: return null
            if (!take(":")) return null
            result[name.text] = value() ?: return null
            if (!take(",") && !isAt(at, "}")) return null
        }
        return result
    }

    private fun constant(name: String): Any? {
        if (name !in constants) {
            // This is the answer for a constant that needs itself.
            constants[name] = null
            constants[name] = find(name)
        }
        return constants[name]
    }

    /** The value of a constant that the script sets once and does not change later. */
    private fun find(name: String): Any? {
        val places = tokens.indices.filter { tokens[it].kind == Kind.Word && tokens[it].text == name }
        val place = places.singleOrNull { it > 0 && tokens[it - 1].text in declarations && isAt(it + 1, "=") } ?: return null
        if (places.any { it != place && isChange(it + 1) } || tokens.any { it.kind == Kind.Word && it.text.startsWith("$name.") }) return null
        val back = at
        at = place + 2
        val result = value()
        val next = tokens.getOrNull(at)
        at = back
        val isComplete = next == null || next.kind == Kind.Sign && next.text in ends || next.kind == Kind.Word && next.isFirst
        return result.takeIf { isComplete }
    }

    /** True for what follows the name in "name = 1", "name[0] = 1", "name += 1" and "(name) => 1". */
    private fun isChange(place: Int): Boolean = isAt(place, "=") || isAt(place, "[") || isAt(place + 1, "=") && tokens[place].kind == Kind.Sign

    /** True when these words and signs follow each other from [place] on. */
    private fun isAt(place: Int, vararg texts: String): Boolean =
        place + texts.size <= tokens.size && texts.indices.all { tokens[place + it].kind != Kind.Text && tokens[place + it].text == texts[it] }

    /** Moves behind these words and signs when they are next. */
    private fun take(vararg texts: String): Boolean {
        if (!isAt(at, *texts)) return false
        at += texts.size
        return true
    }

    // Splitting the code

    /** Splits the code without its comments. False when a text has no end. */
    private fun split(code: String): Boolean {
        // The number of open braces in each "${...}" that the place is in.
        val braces = ArrayDeque<Int>()
        var isFirst = true
        var i = 0

        fun add(kind: Kind, text: String) {
            tokens += Token(kind, text, isFirst)
            isFirst = false
        }

        /** Reads a text up to its end or up to the next "${". `a${b}c` becomes ("a" + (b) + "c"), so the values need no rules for it. */
        fun addText(quote: Char): Boolean {
            val text = StringBuilder()
            var isPlain = true
            while (i < code.length) {
                val c = code[i++]
                val isCode = c == '$' && quote == '`' && i < code.length && code[i] == '{'
                if (c == quote || isCode) {
                    if (isPlain) add(Kind.Text, text.toString()) else add(Kind.Sign, "\\")
                    if (isCode) {
                        i++
                        add(Kind.Sign, "+")
                        add(Kind.Sign, "(")
                        braces += 0
                    } else if (quote == '`') add(Kind.Sign, ")")
                    return true
                }
                if (c == '\n' && quote != '`') return false
                if (c != '\\') {
                    text.append(c)
                } else if (i < code.length) {
                    // Codes such as \n have no place in a path or an argument, so a text with one is no value here.
                    if (code[i].isLetterOrDigit() || code[i].isWhitespace()) isPlain = false
                    text.append(code[i++])
                }
            }
            return false
        }

        while (i < code.length) {
            val c = code[i]
            if (c == '\n') isFirst = true
            if (code.startsWith("//", i)) {
                i = code.indexOf('\n', i).let { if (it < 0) code.length else it }
            } else if (code.startsWith("/*", i)) {
                i = code.indexOf("*/", i + 2).let { if (it < 0) code.length else it + 2 }
            } else if (c.isWhitespace() || c == '\uFEFF') {
                i++
            } else if (c == '\'' || c == '"' || c == '`') {
                i++
                if (c == '`') add(Kind.Sign, "(")
                if (!addText(c)) return false
            } else if (c == '}' && braces.lastOrNull() == 0) {
                i++
                braces.removeLast()
                add(Kind.Sign, ")")
                add(Kind.Sign, "+")
                if (!addText('`')) return false
            } else if (isWord(c)) {
                val start = i
                while (i < code.length && (isWord(code[i]) || code[i] == '.' && i + 1 < code.length && isWord(code[i + 1]))) i++
                add(Kind.Word, code.substring(start, i))
            } else {
                if (braces.isNotEmpty() && c == '{') braces[braces.size - 1]++
                if (braces.isNotEmpty() && c == '}') braces[braces.size - 1]--
                add(Kind.Sign, c.toString())
                i++
            }
        }
        return true
    }

    private fun isWord(c: Char): Boolean = c.isLetterOrDigit() || c == '_' || c == '$'

    private companion object {
        /** The scripts of real homebrew have a few thousand characters. */
        const val MAX_CODE = 1 shl 18
        const val MAX_TEXT = 4096
        const val MAX_DEPTH = 50
        val names = setOf("path", "args", "env", "cwd", "daemon")
        val declarations = setOf("const", "let", "var")
        val openings = setOf("(", "[", "{")
        val closings = setOf(")", "]", "}")
        val ends = setOf(";", ",", "}")
    }
}
