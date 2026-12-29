import org.gradle.api.DefaultTask
import org.gradle.api.file.ConfigurableFileCollection
import org.gradle.api.file.DirectoryProperty
import org.gradle.api.tasks.CacheableTask
import org.gradle.api.tasks.InputFiles
import org.gradle.api.tasks.OutputDirectory
import org.gradle.api.tasks.PathSensitive
import org.gradle.api.tasks.PathSensitivity
import org.gradle.api.tasks.TaskAction

/**
 * Packs the translations of the texts that the app uses. The files are the ones of the desktop program.
 * The class Texts reads the result: entries end with the sign 0, the English text and its translations are separated by the sign 1.
 */
@CacheableTask
abstract class PackTexts : DefaultTask() {
    @get:InputFiles
    @get:PathSensitive(PathSensitivity.RELATIVE)
    abstract val translations: ConfigurableFileCollection

    @get:InputFiles
    @get:PathSensitive(PathSensitivity.RELATIVE)
    abstract val sources: ConfigurableFileCollection

    /** Lists whose texts are translated, too: downloads.json and guides.json. */
    @get:InputFiles
    @get:PathSensitive(PathSensitivity.RELATIVE)
    abstract val lists: ConfigurableFileCollection

    @get:OutputDirectory
    abstract val output: DirectoryProperty

    @TaskAction
    fun pack() {
        val used = HashSet<String>()
        sources.files.filter { it.extension == "kt" }.forEach { used += literals(it.readText()) }
        val listText = Regex("\"(?:category|title|note|section|text)\"\\s*:\\s*\"((?:[^\"\\\\]|\\\\.)*)\"")
        lists.files.forEach { file -> listText.findAll(file.readText()).forEach { used += unescape(it.groupValues[1]) } }
        val folder = output.get().asFile.resolve("texts")
        folder.deleteRecursively()
        folder.mkdirs()
        translations.files.forEach { file ->
            // A text with an explanation is used when both appear in the code.
            val texts = entries(file.readText()).filter { (id, _) -> id.split('\u0004').all { it in used } }
            folder.resolve(file.nameWithoutExtension).writeText(texts.joinToString("\u0000") { (id, forms) -> (listOf(id) + forms).joinToString("\u0001") })
        }
    }

    /** All texts in quotes of a source file. Texts joined with + count as one. */
    private fun literals(code: String): Set<String> {
        val found = HashSet<String>()
        var joined: StringBuilder? = null
        var i = 0
        while (i < code.length) {
            when {
                code.startsWith("//", i) -> i = code.indexOf('\n', i).let { if (it < 0) code.length else it }
                code.startsWith("/*", i) -> i = code.indexOf("*/", i).let { if (it < 0) code.length else it + 2 }
                code.startsWith("\"\"\"", i) -> {
                    i = code.indexOf("\"\"\"", i + 3).let { if (it < 0) code.length else it + 3 }
                    joined = null
                }
                code[i] == '\'' -> {
                    i += if (code.getOrNull(i + 1) == '\\') 2 else 1
                    i = code.indexOf('\'', i + 1).let { if (it < 0) code.length else it + 1 }
                    joined = null
                }
                code[i] == '"' -> {
                    val start = ++i
                    while (i < code.length && code[i] != '"') i += if (code[i] == '\\') 2 else 1
                    val text = unescape(code.substring(start, minOf(i, code.length)))
                    joined = (joined ?: StringBuilder()).append(text)
                    found += text
                    found += joined.toString()
                    i++
                }
                code[i] == '+' || code[i].isWhitespace() -> i++
                else -> {
                    joined = null
                    i++
                }
            }
        }
        return found
    }

    /** The translated entries of a PO file: the English text and its forms. An explanation stands in front of the text, separated by the sign 4. */
    private fun entries(text: String): List<Pair<String, List<String>>> = text.split(Regex("\r?\n\r?\n")).mapNotNull { block ->
        var word = ""
        val values = LinkedHashMap<String, StringBuilder>()
        for (line in block.lines()) {
            if (line.startsWith("#,") && "fuzzy" in line) return@mapNotNull null
            if (line.isEmpty() || line[0] == '#') continue
            val quote = line.indexOf('"')
            if (quote < 0) continue
            if (quote > 0) word = line.substring(0, quote).trim()
            values.getOrPut(word) { StringBuilder() }.append(unescape(line.substring(quote + 1, line.lastIndexOf('"'))))
        }
        val id = values["msgid"]?.toString()
        val forms = values.filterKeys { it.startsWith("msgstr") }.values.map { it.toString() }
        if (id.isNullOrEmpty() || forms.isEmpty() || forms.any { it.isEmpty() }) null else (values["msgctxt"]?.let { "$it\u0004$id" } ?: id) to forms
    }

    private fun unescape(text: String): String {
        if ('\\' !in text) return text
        val result = StringBuilder(text.length)
        var i = 0
        while (i < text.length) {
            val c = text[i++]
            if (c != '\\' || i == text.length) {
                result.append(c)
                continue
            }
            when (val sign = text[i++]) {
                'n' -> result.append('\n')
                't' -> result.append('\t')
                'r' -> result.append('\r')
                'u' -> {
                    result.append(text.substring(i, i + 4).toInt(16).toChar())
                    i += 4
                }
                else -> result.append(sign)
            }
        }
        return result.toString()
    }
}
