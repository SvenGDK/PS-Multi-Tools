package com.psmultitools.core

import com.psmultitools.core.text.t

/** The consoles that the app knows, in the order of the lists. */
enum class ConsoleId(private val text: String? = null) {
    PS1,
    PS2,
    PSX,
    PS3,
    PS4,
    PS5,
    PSP,
    Vita("PS Vita"),
    ;

    val label: String get() = text ?: name
}

/** A name and its value in a list of details. The label is translated already. */
data class DetailRow(val label: String, val value: String)

/** Collects the rows of a list and leaves out the ones without value. */
class Details {
    private val list = mutableListOf<DetailRow>()

    val rows: List<DetailRow> get() = list

    fun add(label: String, value: String?) {
        if (!value.isNullOrBlank()) list += DetailRow(label, value.trim())
    }

    fun toText(): String = list.joinToString("\n") { "${it.label}: ${it.value}" }

    companion object {
        /** One value of a list of rows. */
        fun find(rows: List<DetailRow>, label: String): String? = rows.firstOrNull { it.label == t(label) }?.value
    }
}
