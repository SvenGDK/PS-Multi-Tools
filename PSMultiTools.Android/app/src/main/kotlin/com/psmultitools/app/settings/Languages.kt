package com.psmultitools.app.settings

import android.app.LocaleManager
import android.content.Context
import android.content.res.Configuration
import android.os.Build
import android.os.LocaleList
import com.psmultitools.core.text.Language
import com.psmultitools.core.text.Texts
import java.io.FileNotFoundException

/** Loads the translations. The build packs them from the folder Translations of the repository. */
object Languages {
    /**
     * Switches the texts to the language of the settings, or to the best one for the system.
     * From Android 13 on, the page of the app in the system settings can change the language, too.
     */
    fun apply(context: Context, settings: SettingsStore) {
        if (Build.VERSION.SDK_INT >= 33) {
            val chosen = context.getSystemService(LocaleManager::class.java).applicationLocales
            val code = if (chosen.isEmpty) null else Language.forLocale(chosen[0])?.code
            if (code != settings.current.language) settings.update { it.copy(language = code) }
        }
        val language = Language.find(settings.current.language) ?: ofSystem(context)
        if (language != Texts.current) load(context, language)
    }

    /** Saves the choice of the user. Null means the language of the system. */
    fun choose(context: Context, settings: SettingsStore, language: Language?) {
        settings.update { it.copy(language = language?.code) }
        if (Build.VERSION.SDK_INT >= 33) {
            context.getSystemService(LocaleManager::class.java).applicationLocales = if (language == null) LocaleList.getEmptyLocaleList() else LocaleList.forLanguageTags(tagOf(language))
        }
        load(context, language ?: ofSystem(context))
    }

    private fun ofSystem(context: Context): Language {
        val locales = if (Build.VERSION.SDK_INT >= 33) context.getSystemService(LocaleManager::class.java).systemLocales else Configuration(context.resources.configuration).locales
        return (0 until locales.size()).firstNotNullOfOrNull { Language.forLocale(locales[it]) } ?: Language.English
    }

    /** The names in res/xml/languages.xml. */
    private fun tagOf(language: Language): String = when (language.code) {
        "pt-PT" -> "pt-PT"
        "pt-BR" -> "pt-BR"
        else -> language.code
    }

    private fun load(context: Context, language: Language) {
        val texts = HashMap<String, List<String>>()
        // Texts that are the same in both variants of a language are only in one file.
        language.parent?.let { texts += read(context, it) }
        texts += read(context, language.code)
        Texts.use(language, texts)
    }

    private fun read(context: Context, code: String): Map<String, List<String>> {
        if (code == Language.English.code) return emptyMap()
        val text = try {
            context.assets.open("texts/$code").use { it.readBytes().toString(Charsets.UTF_8) }
        } catch (_: FileNotFoundException) {
            return emptyMap()
        }
        return text.split('\u0000').filter { it.isNotEmpty() }.associate { entry -> entry.split('\u0001').let { it[0] to it.drop(1) } }
    }
}
