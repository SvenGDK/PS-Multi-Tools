package com.psmultitools.core.net

import java.util.Calendar
import java.util.GregorianCalendar
import java.util.Locale
import java.util.TimeZone

/** A file or folder on a console. [modified] is in milliseconds since 1970, 0 when it is not known. [mode] is an octal number such as 755, or null. */
data class FtpEntry(
    val path: String,
    val name: String,
    val isFolder: Boolean,
    val isLink: Boolean = false,
    val size: Long = 0,
    val modified: Long = 0,
    val mode: Int? = null,
    val owner: String = "",
)

/** Reads the two kinds of folder lists that FTP servers send. */
internal object FtpList {
    private val months = listOf("jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec")
    private val unixLine = Regex("^([-dlbcps])([-rwxsStTlL+.]{9,11})\\s+(?:(\\d+)\\s+)?(\\S+)\\s+(\\S+)\\s+(?:(\\d+),\\s*)?(\\d+)\\s+([A-Za-z]{3})\\s+(\\d{1,2})\\s+(\\d{4}|\\d{1,2}:\\d{2}(?::\\d{2})?(?:\\s+\\d{4})?)\\s(.*)$")

    /** "type=file;size=12;modify=20260101120000;UNIX.mode=0755; name" */
    fun parseMlsd(folder: String, line: String): FtpEntry? {
        val space = line.indexOf(' ')
        if (space < 0) return null
        val name = line.substring(space + 1)
        val facts = line.substring(0, space).split(';').filter { '=' in it }.associate { it.substringBefore('=').lowercase(Locale.ROOT) to it.substringAfter('=') }
        val type = facts["type"]?.lowercase(Locale.ROOT).orEmpty()
        if (type == "cdir" || type == "pdir" || isSelf(name)) return null
        val isLink = "link" in type
        return FtpEntry(
            RemotePath.combine(folder, name), name, type == "dir", isLink, facts["size"]?.toLongOrNull()?.coerceAtLeast(0) ?: 0,
            parseTime(facts["modify"].orEmpty()), facts["unix.mode"]?.let { modeOf(it) }, facts["unix.owner"] ?: facts["unix.uid"] ?: "",
        )
    }

    /** "drwxr-xr-x 1 root wheel 0 Jan 01 12:00 name" */
    fun parseUnix(folder: String, line: String, now: Long = System.currentTimeMillis()): FtpEntry? {
        val match = unixLine.find(line) ?: return null
        val (type, rights, _, owner, _, _, size) = match.destructured
        val (month, day, time, text) = match.groupValues.drop(8)
        val isLink = type == "l"
        val name = if (isLink) text.substringBefore(" -> ") else text
        if (isSelf(name)) return null
        return FtpEntry(RemotePath.combine(folder, name), name, type == "d", isLink, size.toLongOrNull() ?: 0, timeOf(month, day.toInt(), time, now), rightsOf(rights), owner)
    }

    private fun isSelf(name: String) = name.isEmpty() || name == "." || name == ".."

    private fun modeOf(text: String): Int? = text.trimStart('0').takeIf { it.isNotEmpty() && it.all { c -> c in '0'..'7' } }?.takeLast(3)?.toInt()

    private fun rightsOf(text: String): Int? {
        var mode = 0
        for (group in 0..2) {
            var value = 0
            if (text[group * 3] == 'r') value += 4
            if (text[group * 3 + 1] == 'w') value += 2
            if (text[group * 3 + 2] in "xst") value += 1
            mode = mode * 10 + value
        }
        return mode.takeIf { it > 0 }
    }

    /** "20260131120000" in UTC. */
    private fun parseTime(text: String): Long {
        if (text.length < 14 || !text.take(14).all { it in '0'..'9' }) return 0
        val calendar = GregorianCalendar(TimeZone.getTimeZone("UTC"), Locale.ROOT)
        calendar.clear()
        calendar.set(text.substring(0, 4).toInt(), text.substring(4, 6).toInt() - 1, text.substring(6, 8).toInt(), text.substring(8, 10).toInt(), text.substring(10, 12).toInt(), text.substring(12, 14).toInt())
        return if (calendar.get(Calendar.YEAR) < 1980) 0 else calendar.timeInMillis
    }

    /** The list has either the year or the time. Without a year the date is in the last twelve months. */
    private fun timeOf(month: String, day: Int, time: String, now: Long): Long {
        val number = months.indexOf(month.lowercase(Locale.ROOT))
        if (number < 0) return 0
        val calendar = GregorianCalendar(Locale.ROOT)
        calendar.timeInMillis = now
        val year = calendar.get(Calendar.YEAR)
        val parts = time.split(Regex("[:\\s]+")).map { it.toInt() }
        calendar.clear()
        if (':' !in time) {
            calendar.set(parts[0], number, day)
        } else {
            calendar.set(if (parts.last() > 1900) parts.last() else year, number, day, parts[0], parts[1])
            if (parts.last() <= 1900 && calendar.timeInMillis > now + 86_400_000) calendar.add(Calendar.YEAR, -1)
        }
        return if (calendar.get(Calendar.YEAR) < 1980) 0 else calendar.timeInMillis
    }
}
