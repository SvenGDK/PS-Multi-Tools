package com.psmultitools.core.json

import com.psmultitools.core.packages.Ps5ParamInfo
import com.psmultitools.core.text.t

/** Forms of the values in param.json. The checks return an error text, or null when the value is fine. */
object JsonRules {
    private val titleIdForm = Regex("[A-Z]{4}[0-9]{5}")
    private val contentIdForm = Regex("[A-Z]{2}[0-9]{4}-[A-Z]{4}[0-9]{5}_[0-9]{2}-[A-Z0-9]{16}")
    private val serviceIdForm = Regex("[A-Z]{2}[0-9]{4}-[A-Z]{4}[0-9]{5}_[0-9]{2}")
    private val versionForm = Regex("[0-9]{2}\\.[0-9]{3}\\.[0-9]{3}")
    private val masterVersionForm = Regex("[0-9]{2}\\.[0-9]{2}")
    private val firmwareForm = Regex("0x[0-9A-Fa-f]{16}")

    fun titleId(text: String): String? = if (titleIdForm.matches(text)) null else t("Use four letters and five digits, for example PPSA12345.")

    fun contentId(text: String): String? = if (contentIdForm.matches(text)) null else t("Use 36 characters in the form UP9000-PPSA12345_00-0123456789ABCDEF.")

    /** The part in front of the last dash, as add-ons use it. */
    fun serviceId(text: String): String? = if (serviceIdForm.matches(text)) null else t("Use 19 characters in the form UP9000-PPSA12345_00.")

    fun version(text: String): String? = if (versionForm.matches(text)) null else t("Use the format 01.000.000.")

    fun masterVersion(text: String): String? = if (masterVersionForm.matches(text)) null else t("Use the format 01.00.")

    fun digits(text: String): String? = if (text.isNotEmpty() && text.all { it in '0'..'9' }) null else t("Only digits are allowed.")

    fun firmware(text: String): String? = if (firmwareForm.matches(text)) null else t("Use 0x and 16 digits, for example 0x0451000000000000.")

    fun age(text: String): String? = if (parseNumber(text)?.let { it in 0..99 } == true) null else t("Use an age from 0 to 99.")

    /** Whole numbers, also as 0x and hexadecimal digits. Null when the text is none. */
    fun parseNumber(text: String): Long? {
        val number = text.trim()
        if (!number.startsWith("0x", ignoreCase = true)) return number.toLongOrNull()
        val digits = number.substring(2)
        return if (digits.all { it in '0'..'9' || it in 'a'..'f' || it in 'A'..'F' }) digits.toLongOrNull(16) else null
    }

    /** "4.51", "04.51" and "0451000000000000" become "0x0451000000000000", "2.00.00.09" becomes "0x0200000900000000". Null when the text is no firmware version. */
    fun toFirmware(text: String): String? {
        val version = text.trim()
        if (firmwareForm.matches(version)) return version
        if (firmwareForm.matches("0x$version")) return "0x$version"
        val parts = version.split('.')
        val isVersion = parts.size <= 4 && parts.all { part -> part.length in 1..2 && part.all { it in '0'..'9' } } && parts.drop(1).all { it.length == 2 }
        return if (isVersion) "0x" + parts.joinToString("") { it.padStart(2, '0') }.padEnd(16, '0') else null
    }

    /** "0x0451000000000000" becomes "04.51", "0x0200000900000000" becomes "02.00.00.09". Zero and unreadable values become "". */
    fun firmwareText(version: String): String = Ps5ParamInfo.firmwareText(version)
}
