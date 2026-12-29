package com.psmultitools.core.formats

import com.psmultitools.core.text.t

/**
 * One parameter of the form with everything that a page shows of it. Each kind of value has an own class. Changes go into the file at once.
 * A row does not change. After every change the form has new rows, and those that look the same are still the same objects.
 *
 * [isSet] is false while the file does not have the parameter. Entering a value adds it.
 * [error] tells why the value was not taken over. The file keeps the old one then, and saving is not possible.
 * [hint] tells what looks wrong, but the file can be saved. It is null while there is an error.
 */
sealed class SfoRow(internal val form: SfoForm, internal val info: SfoKeyInfo, val isSet: Boolean, val error: String?, val hint: String?) {
    val key: String get() = info.key

    val label: String get() = info.label

    /** Removes the parameter from the file. */
    fun remove() = form.remove(key)

    /** Everything that is shown of the value. */
    protected abstract val content: List<Any?>

    override fun equals(other: Any?): Boolean = other is SfoRow && other.javaClass == javaClass && other.form === form && isSameKey(other.info) &&
        other.isSet == isSet && other.error == error && other.hint == hint && other.content == content

    /** Two consoles can have the same key with another size or example. */
    private fun isSameKey(other: SfoKeyInfo): Boolean = other === info || other.key == info.key && other.label == info.label && other.type == info.type &&
        other.maxLength == info.maxLength && other.display == info.display && other.example == info.example

    override fun hashCode(): Int = key.hashCode()
}

/** A text. [size] is "12 / 127": used and available bytes without the zero byte. [example] shows the expected form, "" when there is none. */
class SfoTextRow internal constructor(form: SfoForm, info: SfoKeyInfo, isSet: Boolean, error: String?, hint: String?, val text: String, val size: String, val isMultiline: Boolean) :
    SfoRow(form, info, isSet, error, hint) {
    val example: String get() = info.example

    override val content: List<Any?> get() = listOf(text, size, isMultiline)

    fun set(text: String) = form.setText(info, text)
}

/** A number, decimal or with 0x in front. */
class SfoNumberRow internal constructor(form: SfoForm, info: SfoKeyInfo, isSet: Boolean, error: String?, hint: String?, val text: String) : SfoRow(form, info, isSet, error, hint) {
    override val content: List<Any?> get() = listOf(text)

    fun set(text: String) = form.setNumber(info, text)
}

/** A version that is stored as hexadecimal number. It can be entered as 5.05, too. [meaning] is the version in the usual form, "" while the text is no version. */
class SfoVersionRow internal constructor(form: SfoForm, info: SfoKeyInfo, isSet: Boolean, error: String?, hint: String?, val text: String) : SfoRow(form, info, isSet, error, hint) {
    val example: String get() = info.example

    val meaning: String get() = SfoKeys.parseVersion(text)?.let { SfoKeys.versionText(it) }.orEmpty()

    override val content: List<Any?> get() = listOf(text)

    fun set(text: String) = form.setVersion(info, text)
}

/** A value that can be chosen. */
class SfoOption internal constructor(val value: String, private val known: SfoChoice?, private val hasCode: Boolean) {
    /** True for a value of the file that nobody knows. */
    val isUnknown: Boolean get() = known == null

    val label: String
        get() = when {
            known == null -> if (value.isEmpty()) t("Empty") else t("{0} (unknown)", value)
            hasCode -> "${known.label} ($value)"
            else -> known.label
        }

    override fun equals(other: Any?): Boolean = other is SfoOption && other.value == value && other.known === known

    override fun hashCode(): Int = value.hashCode()

    override fun toString(): String = label
}

/** One of several known values. An unknown value of the file is the first of [choices]. [selected] is null while the file does not have the parameter. */
class SfoChoiceRow internal constructor(form: SfoForm, info: SfoKeyInfo, isSet: Boolean, error: String?, hint: String?, val choices: List<SfoOption>, val selected: SfoOption?) :
    SfoRow(form, info, isSet, error, hint) {
    override val content: List<Any?> get() = listOf(choices, selected)

    fun choose(choice: SfoOption) {
        if (choice != selected) form.choose(info, choice.value)
    }
}

/** A switch for one bit. [tip] is the value for people who know the format. */
class SfoSwitch internal constructor(internal val flag: SfoFlag, val isOn: Boolean) {
    val label: String get() = flag.label

    val tip: String get() = "0x" + flag.mask.toString(16).uppercase()

    override fun equals(other: Any?): Boolean = other is SfoSwitch && other.flag === flag && other.isOn == isOn

    override fun hashCode(): Int = flag.mask.hashCode()
}

/** A number whose bits are switches. Bits without a name stay as they are. [text] is the whole number, for values without a switch. */
class SfoFlagsRow internal constructor(form: SfoForm, info: SfoKeyInfo, isSet: Boolean, error: String?, hint: String?, val switches: List<SfoSwitch>, val text: String) :
    SfoRow(form, info, isSet, error, hint) {
    override val content: List<Any?> get() = listOf(switches, text)

    /** Turns a switch on or off. Some need others, which are turned on together with them. */
    fun set(switch: SfoSwitch, isOn: Boolean) = form.setFlag(info, switch.flag, isOn)

    fun set(text: String) = form.setFlags(info, text)
}

/** A card of the form. */
class SfoRowGroup internal constructor(val name: String, val rows: List<SfoRow>)

/** A language that the file has no title for. */
class SfoLanguage internal constructor(val key: String, private val choice: SfoChoice, private val isShort: Boolean) {
    val label: String get() = if (isShort) t("{0}, short title", choice.label) else choice.label
}

/** One line of the table with all parameters. [size] is "12 / 128": used bytes and size of the field. */
data class SfoTableRow(val key: String, val value: String, val label: String, val kind: String, val size: String)

/** The types of values in the order of a list. */
enum class SfoKind {
    Text,
    Number,

    /** Save data uses it. */
    TextUnterminated,
    Data,
    ;

    val label: String
        get() = when (this) {
            Text -> t("Text")
            Number -> t("Number")
            TextUnterminated -> t("Text without zero byte")
            Data -> t("Data")
        }
}
