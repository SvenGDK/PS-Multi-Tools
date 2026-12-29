package com.psmultitools.core.json

import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.fileAt
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.t

/** What a value is, and with that which editor fits. */
enum class JsonKeyType {
    Text,

    /** Whole number. */
    Number,

    /** One of several fixed texts or numbers. */
    Choice,

    /** true or false. */
    Switch,

    /** Firmware as text with 16 hexadecimal digits, for example "0x0451000000000000". */
    Firmware,

    /** List of texts. */
    List,

    /** List of groups with one text, the kind of activity. */
    Intents,

    /** Titles by language with the default language. */
    Languages,

    /** Ages by country. */
    Ages,
}

/** An allowed value. [json] is the value as JSON text, for example "\"free\"" or "65536". */
data class JsonChoice(val json: String, private val name: String) {
    val label: String get() = t(name)

    /** The value without quotes, for the page. */
    val text: String get() = json.trim('"')
}

/**
 * A known key of param.json or manifest.json.
 *
 * [path] is for example "titleId" or "pubtools.toolVersion". [entryLength] is the length up to which the entries of a list are filled with blanks, 0 for no change.
 */
class JsonKey internal constructor(
    val path: String,
    private val name: String,
    val type: JsonKeyType,
    private val helpText: String? = null,
    val choices: List<JsonChoice> = emptyList(),
    private val firstValue: (() -> String)? = null,
    private val check: ((String) -> String?)? = null,
    val entryLength: Int = 0,
) {
    val parts: List<String> = path.split('.')

    val label: String get() = t(name)

    val help: String? get() = helpText?.let { t(it) }

    /** The value a new entry starts with. */
    fun createStart(): JsonNode = JsonNode.parse(firstValue?.invoke() ?: when (type) {
        JsonKeyType.Number -> "0"
        JsonKeyType.Switch -> "false"
        JsonKeyType.Firmware -> "\"0x0100000000000000\""
        JsonKeyType.List, JsonKeyType.Intents -> "[]"
        JsonKeyType.Languages -> "{\"defaultLanguage\":\"en-US\",\"en-US\":{\"titleName\":\"Title\"}}"
        JsonKeyType.Ages -> "{\"default\":0}"
        JsonKeyType.Text, JsonKeyType.Choice -> "\"\""
    })

    /** What is wrong with a text, or null. For lists it checks one entry. */
    fun problemOf(text: String): String? = check?.invoke(text)

    /** What is wrong with a value, or null. */
    fun problemOf(value: JsonNode?): String? {
        val kind = (value as? JsonValue)?.kind
        return when (type) {
            JsonKeyType.Number -> if ((value as? JsonValue)?.asNumber == null) t("The value has to be a whole number.") else problemOf(value.asText.trim())
            JsonKeyType.Switch -> if (kind != JsonValue.Kind.Switch) t("The value has to be true or false.") else null
            JsonKeyType.List -> if (value !is JsonList) t("The value has to be a list.") else value.items.map { it.asText.trim() }.filter { it.isNotEmpty() }
                .firstNotNullOfOrNull { entry -> problemOf(entry)?.let { Texts.titled(entry, it) } }
            JsonKeyType.Intents -> if (value !is JsonList) t("The value has to be a list.") else null
            JsonKeyType.Languages, JsonKeyType.Ages -> if (value !is JsonGroup) t("The value has to be a group of values.") else null
            JsonKeyType.Text, JsonKeyType.Firmware -> if (kind != JsonValue.Kind.Text) t("The value has to be text.") else problemOf(value.asText.trim())
            JsonKeyType.Choice -> if (choiceOf(value) == null) t("Known values: {0}.", Texts.listOf(choices.map { it.text })) else null
        }
    }

    /** The known choice of a value, or null. */
    internal fun choiceOf(value: JsonNode?): JsonChoice? = (value as? JsonValue)?.let { own -> choices.firstOrNull { (JsonNode.parse(it.json) as JsonValue).isSameAs(own) } }
}

/** Keys that belong together. */
class JsonKeyGroup internal constructor(private val text: String, val keys: List<JsonKey>) {
    val name: String get() = t(text)
}

/** A file to start with. */
class JsonTemplate internal constructor(private val title: String, private val explanation: String, private val create: () -> String) {
    val name: String get() = t(title)

    val description: String get() = t(explanation)

    /** The content of a new file. */
    fun createText(): String = create()
}

/** Something in a file that needs attention. [path] is the key it belongs to. */
data class JsonIssue(val path: String, val text: String)

/** What the app knows about param.json or manifest.json. */
class JsonFileType internal constructor(
    val fileName: String,
    private val folder: String,
    val groups: List<JsonKeyGroup>,
    val templates: List<JsonTemplate>,
    private val checkTogether: (JsonGroup) -> List<JsonIssue>,
) {
    val keys: List<JsonKey> = groups.flatMap { it.keys }

    private val byPath = keys.associateBy { it.path }

    fun key(path: String): JsonKey? = byPath[path]

    /** The place of the file inside of a backup folder, for example "sce_sys/param.json". */
    val pathInBackup: String get() = folder + fileName

    /** The file of a backup folder, null when it has none. */
    fun findIn(backup: StorageFolder): StorageFile? = backup.fileAt(pathInBackup)

    /** Everything that looks wrong, in the order of the page. */
    fun check(root: JsonGroup): List<JsonIssue> = keys.mapNotNull { key ->
        root.find(key.parts)?.let { key.problemOf(it) }?.let { JsonIssue(key.path, Texts.titled(key.label, it)) }
    } + checkTogether(root)

    /** Paths of all values that have no own editor, for example keys of newer firmware versions. */
    fun findUnknown(root: JsonGroup): List<List<String>> {
        val found = ArrayList<List<String>>()
        fun search(group: JsonGroup, parents: List<String>) {
            for ((name, value) in group.entries) {
                val path = parents + name
                if (keys.any { it.parts == path }) continue
                // An empty group such as "share": {} is no value.
                if (value is JsonGroup && keys.any { it.parts.size > path.size && it.parts.subList(0, path.size) == path }) search(value, path) else found += path
            }
        }
        search(root, emptyList())
        return found
    }

    companion object {
        val param: JsonFileType by lazy { JsonParamKeys.create() }

        val manifest: JsonFileType by lazy { JsonManifestKeys.create() }
    }
}
