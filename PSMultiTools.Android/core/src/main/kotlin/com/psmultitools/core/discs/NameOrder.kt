package com.psmultitools.core.discs

/**
 * Compares two names by their capital letters, sign by sign. Discs and packages need this order. It does not depend on the language.
 * The usual comparison without case uses small letters, which puts "_" at another place.
 */
internal fun compareCapitals(a: String, b: String): Int {
    for (i in 0 until minOf(a.length, b.length)) {
        val order = Character.toUpperCase(a[i]).compareTo(Character.toUpperCase(b[i]))
        if (order != 0) return order
    }
    return a.length - b.length
}
