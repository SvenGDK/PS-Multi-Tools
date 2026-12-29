package com.psmultitools.app.settings

import android.app.LocaleManager
import android.content.Context
import android.content.res.Configuration
import android.icu.text.DateFormat
import android.os.Build
import android.os.LocaleList
import com.psmultitools.core.text.Dates
import com.psmultitools.core.text.Language
import com.psmultitools.core.text.Texts
import java.util.Date
import java.util.Locale

/** Shows dates and times like the system does: with its clock, its region and the calendar of this region. */
object SystemClock {
    fun use(context: Context) {
        Dates.format = { time, hasDate ->
            val locales = localesOf(context)
            // Below Android 13 and with an own language for the app, the context would answer for the language of the app.
            val system = context.createConfigurationContext(Configuration(context.resources.configuration).apply { setLocales(locales) })
            val clock = if (android.text.format.DateFormat.is24HourFormat(system)) "Hm" else "hma"
            DateFormat.getInstanceForSkeleton(if (hasDate) "yMd$clock" else clock, localeOf(locales)).format(Date.from(time))
        }
    }

    private fun localesOf(context: Context): LocaleList =
        if (Build.VERSION.SDK_INT >= 33) context.getSystemService(LocaleManager::class.java).systemLocales else context.resources.configuration.locales

    /** The region of the system when it uses the same language as the app: English in the United Kingdom has other dates than in the United States. */
    private fun localeOf(locales: LocaleList): Locale {
        val language = Texts.current
        val locale = (0 until locales.size()).map { locales[it] }.firstOrNull { Language.forLocale(it) == language } ?: language.locale
        // All other numbers of the app have these digits, too.
        return Locale.Builder().setLocale(locale).setUnicodeLocaleKeyword("nu", "latn").build()
    }
}
