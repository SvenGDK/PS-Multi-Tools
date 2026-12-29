package com.psmultitools.core

import com.psmultitools.core.io.UserException
import org.junit.Assert.assertEquals

/** Inputs and results of the desktop program from a resource with one value per line: a name, a tab and a text with escaped line breaks. */
class TestValues(resource: String) {
    private val values = TestValues::class.java.getResourceAsStream("/$resource")!!.use { it.readBytes() }.toString(Charsets.UTF_8).split('\n').filter { it.isNotEmpty() }.associate { line ->
        line.substringBefore('\t') to unescape(line.substringAfter('\t'))
    }

    operator fun get(name: String): String = values[name] ?: error("The value $name does not exist.")

    fun lines(name: String): List<String> = get(name).split('\n')

    /** The texts name.0.in, name.1.in and so on. */
    fun samples(name: String): List<Int> = generateSequence(0) { it + 1 }.takeWhile { "$name.$it.in" in values }.toList()

    /** Compares all samples of a group with what the function makes of them. An error counts as "error: " and its message. */
    fun compare(name: String, work: (String) -> String) {
        val samples = samples(name)
        check(samples.isNotEmpty()) { "There are no samples for $name." }
        for (i in samples) assertEquals("$name.$i", get("$name.$i.out"), result { work(get("$name.$i.in")) })
    }

    companion object {
        /** The result, or the message of the error for the user. */
        fun result(work: () -> String): String = try {
            work()
        } catch (error: UserException) {
            "error: " + error.message
        }

        private val code = Regex("""\\(u[0-9A-F]{4}|.)""")

        private fun unescape(text: String): String = code.replace(text) {
            when (val value = it.groupValues[1]) {
                "n" -> "\n"
                "r" -> "\r"
                "t" -> "\t"
                "\\" -> "\\"
                else -> value.substring(1).toInt(16).toChar().toString()
            }
        }
    }
}
