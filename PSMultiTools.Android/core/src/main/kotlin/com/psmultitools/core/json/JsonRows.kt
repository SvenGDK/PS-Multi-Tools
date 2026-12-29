package com.psmultitools.core.json

import com.psmultitools.core.text.t

/**
 * What all rows of the form have in common.
 *
 * [path] leads to the value, for example "pubtools", "toolVersion". [isSet] is false when the file does not have the value. [error] tells what is wrong with it.
 * [isInvalid] is true while the typed text cannot be taken over, for example letters in a number. The file keeps the last good value until then.
 */
data class JsonRowInfo(val path: List<String>, val label: String, val help: String?, val isSet: Boolean, val error: String?, val isInvalid: Boolean)

/**
 * One value of the file with everything that a page shows of it. Each kind of value has an own class.
 * A row does not change. After every change the form has new rows, and those that look the same are still the same objects.
 */
sealed class JsonRow(internal val form: JsonForm, val info: JsonRowInfo) {
    val path: List<String> get() = info.path

    /** The names of the path with dots, as the console documents them. */
    val keyName: String = info.path.joinToString(".")

    /** A name can have dots itself, so rows are told apart by this. */
    internal val id: String = idOf(info.path)

    val label: String get() = info.label

    /** False for unknown values, whose name is the key itself. */
    val hasOwnLabel: Boolean get() = label != keyName

    val help: String? get() = info.help

    val isSet: Boolean get() = info.isSet

    val error: String? get() = info.error

    val isInvalid: Boolean get() = info.isInvalid

    /** Number of values, shown next to the name of the group. */
    open val count: Int get() = if (isSet) 1 else 0

    /** Adds the value with something to start with. */
    fun add() = form.change(null) { it.put(path, form.startOf(this)) }

    /** Removes the value from the file. */
    fun remove() = form.change(null) { it.take(path) }

    /** Everything that is shown besides [info]. */
    protected abstract val content: List<Any?>

    override fun equals(other: Any?): Boolean = other is JsonRow && other.javaClass == javaClass && other.form === form && other.info == info && other.content == content

    override fun hashCode(): Int = info.hashCode()

    internal companion object {
        fun idOf(path: List<String>): String = path.joinToString("\n")
    }
}

/** A text, number or firmware version. [meaning] is the value in another form, "" when there is none: firmware as 04.51, attributes hexadecimal, memory in MB. */
class JsonTextRow internal constructor(form: JsonForm, info: JsonRowInfo, val type: JsonKeyType, val text: String, val meaning: String) : JsonRow(form, info) {
    override val content: List<Any?> get() = listOf(text, meaning)

    /** Takes over what the user types. Numbers can be hexadecimal with 0x, firmware can be written as 4.51. */
    fun set(text: String) = form.setText(this, text)
}

/** One of several known values. A value that is not known is the last of [choices]. */
class JsonChoiceRow internal constructor(form: JsonForm, info: JsonRowInfo, val choices: List<JsonChoice>, val selected: JsonChoice?) : JsonRow(form, info) {
    override val content: List<Any?> get() = listOf(choices, selected)

    fun choose(choice: JsonChoice) {
        if (choice != selected) form.change(this) { it.put(path, JsonNode.parse(choice.json)) }
    }
}

/** true or false. */
class JsonSwitchRow internal constructor(form: JsonForm, info: JsonRowInfo, val isOn: Boolean) : JsonRow(form, info) {
    override val content: List<Any?> get() = listOf(isOn)

    fun set(isOn: Boolean) = form.change(this) { it.put(path, JsonValue.of(isOn)) }
}

/** One text of a list. */
data class JsonListEntry(val index: Int, val text: String, val error: String?)

/** A list of texts. */
class JsonListRow internal constructor(form: JsonForm, info: JsonRowInfo, private val key: JsonKey, val entries: List<JsonListEntry>) : JsonRow(form, info) {
    override val content: List<Any?> get() = entries

    fun set(entry: JsonListEntry, text: String) = form.setEntry(this, entry.index.toString(), text) { form.listAt(it, path).setOrIgnore(entry.index, JsonValue.of(text.trim().padEnd(key.entryLength))) }

    fun addEntry() = form.change(null) { form.listAt(it, path).add(JsonValue.of(" ".repeat(key.entryLength))) }

    /** Lists with a fixed number of places keep the place, only its text is removed. */
    fun removeEntry(entry: JsonListEntry) {
        if (key.entryLength > 0) set(entry, "") else form.change(null) { form.listAt(it, path).removeOrIgnore(entry.index) }
    }
}

/** One allowed activity. */
data class JsonIntentEntry(val index: Int, val choices: List<JsonChoice>, val selected: JsonChoice)

/** The list gameIntent.permittedIntents. */
class JsonIntentsRow internal constructor(form: JsonForm, info: JsonRowInfo, private val key: JsonKey, val entries: List<JsonIntentEntry>) : JsonRow(form, info) {
    override val content: List<Any?> get() = entries

    fun choose(entry: JsonIntentEntry, choice: JsonChoice) {
        if (choice == entry.selected) return
        form.change(this) {
            val items = form.listAt(it, path)
            val group = items.getOrNull(entry.index) as? JsonGroup
            if (group != null) group[NAME] = JsonNode.parse(choice.json) else items.setOrIgnore(entry.index, intentOf(choice))
        }
    }

    fun addEntry() = form.change(null) { form.listAt(it, path).add(intentOf(key.choices[0])) }

    fun removeEntry(entry: JsonIntentEntry) = form.change(null) { form.listAt(it, path).removeOrIgnore(entry.index) }

    private fun intentOf(choice: JsonChoice) = JsonGroup().also { it[NAME] = JsonNode.parse(choice.json) }

    internal companion object {
        const val NAME = "intentType"
    }
}

/** The title in one language. */
data class JsonTitleEntry(val language: JsonRegion, val text: String)

/**
 * localizedParameters: the default language and a title per language.
 *
 * [languages] are the ones of the file, for the choice of the default language. [free] are those that can be added.
 */
class JsonLanguagesRow internal constructor(
    form: JsonForm,
    info: JsonRowInfo,
    val entries: List<JsonTitleEntry>,
    val languages: List<JsonRegion>,
    val default: JsonRegion?,
    val free: List<JsonRegion>,
) : JsonRow(form, info) {
    override val count: Int get() = if (isSet) entries.size else 0

    override val content: List<Any?> get() = listOf(entries, default)

    /** The title of the default language. */
    val mainTitle: String get() = (entries.firstOrNull { it.language.code == default?.code } ?: entries.firstOrNull())?.text ?: t("Title")

    /** Text for the question before [setAll]. */
    val setAllText: String get() = t(entries.size, "The title will be set for {0} language of the file.", "The title will be set for all {0} languages of the file.", entries.size)

    fun setDefault(language: JsonRegion) {
        if (language != default) form.change(this) { it.put(path + JsonRegions.DEFAULT_LANGUAGE, JsonValue.of(language.code)) }
    }

    fun set(entry: JsonTitleEntry, text: String) = form.setEntry(this, entry.language.code, text) { put(it, entry.language, text) }

    /** Adds a language with the title of the default language. */
    fun addLanguage(language: JsonRegion) = mainTitle.let { title -> form.change(null) { put(it, language, title) } }

    fun addAll() = mainTitle.let { title -> form.change(null) { root -> free.forEach { put(root, it, title) } } }

    /** Sets one title in all languages of the file. */
    fun setAll(title: String) = form.change(null) { root -> entries.forEach { put(root, it.language, title) } }

    fun removeLanguage(entry: JsonTitleEntry) = form.change(null) { it.take(path + entry.language.code) }

    private fun put(root: JsonGroup, language: JsonRegion, title: String) = root.put(path + language.code + JsonRegions.TITLE_NAME, JsonValue.of(title))
}

/** The age limit of one country, or of all countries without an own one. */
data class JsonAgeEntry(val country: JsonRegion, val text: String, val error: String?)

/** ageLevel: an age per country and one for all others. [free] are the countries that can be added. */
class JsonAgesRow internal constructor(form: JsonForm, info: JsonRowInfo, val entries: List<JsonAgeEntry>, val free: List<JsonRegion>) : JsonRow(form, info) {
    override val count: Int get() = if (isSet) entries.size else 0

    override val content: List<Any?> get() = entries

    val defaultAge: Long get() = entries.firstOrNull { it.country.code == JsonRegions.DEFAULT_AGE }?.let { JsonRules.parseNumber(it.text) } ?: 0

    /** Text for the question before [setAll]. */
    val setAllText: String get() = t(entries.size, "The age will be set for {0} entry.", "The age will be set for all {0} entries.", entries.size)

    fun set(entry: JsonAgeEntry, text: String) = form.setAge(this, entry, text)

    /** Adds a country with the age of all other countries. */
    fun addCountry(country: JsonRegion) = defaultAge.let { age -> form.change(null) { it.put(path + country.code, JsonValue.of(age)) } }

    fun addAll() = defaultAge.let { age -> form.change(null) { root -> free.forEach { root.put(path + it.code, JsonValue.of(age)) } } }

    /** Sets one age for all entries. Returns an error text when it is no age, otherwise null. */
    fun setAll(text: String): String? {
        JsonRules.age(text)?.let { return it }
        val age = JsonRules.parseNumber(text) ?: return null
        form.change(null) { root -> entries.forEach { root.put(path + it.country.code, JsonValue.of(age)) } }
        return null
    }

    fun removeCountry(entry: JsonAgeEntry) = form.change(null) { it.take(path + entry.country.code) }
}

/** A value the app does not know, edited as JSON text. */
class JsonRawRow internal constructor(form: JsonForm, info: JsonRowInfo, val text: String) : JsonRow(form, info) {
    override val content: List<Any?> get() = listOf(text)

    fun set(text: String) = form.setRaw(this, text)
}

/** Rows that belong together. [isOthers] is true for the values that have no own editor. */
class JsonRowGroup internal constructor(val name: String, val rows: List<JsonRow>, val isOthers: Boolean) {
    /** Number of values that are set. */
    val count: Int = rows.sumOf { it.count }
}

/** The file can be shorter than the page when a button was pressed twice. */
private fun MutableList<JsonNode>.setOrIgnore(index: Int, value: JsonNode) {
    if (index in indices) this[index] = value
}

private fun MutableList<JsonNode>.removeOrIgnore(index: Int) {
    if (index in indices) removeAt(index)
}
