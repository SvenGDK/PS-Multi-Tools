package com.psmultitools.core.packages

import com.psmultitools.core.ConsoleId
import com.psmultitools.core.formats.SfoFile
import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.RandomSource
import com.psmultitools.core.io.StorageEntry
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.obj
import com.psmultitools.core.io.readAll
import com.psmultitools.core.io.text
import com.psmultitools.core.io.walk
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import kotlinx.serialization.json.JsonObject
import java.util.Locale

/**
 * A folder with a game of any console, or a single PARAM.SFO or param.json with the files next to it.
 * @param parent The folder of a single file, or null when it is not known.
 */
internal class FolderInfo(entry: StorageEntry, parent: StorageFolder? = null) : PackageInfo(entry.name, entry.location) {
    private val stored = LinkedHashMap<String, StorageFile>()

    init {
        val file = entry as? StorageFile
        val root = if (entry is StorageFolder) findDetails(entry) else parent
        root?.let { collect(it) }
        // Without its folder the file itself is all there is.
        if (file != null && root == null) stored[file.name] = file
        setFiles(stored.map { (path, item) -> PackageFile(path, item.size) })

        val param = if (file == null) existing("param.json") else file.takeIf { FileNames.extension(it.name) == ".json" }
        if (param != null) {
            val text = String(param.open().use { it.readAll(MOST_JSON) }, Charsets.UTF_8).trim('\uFEFF', '\u0000')
            json = text
            console = ConsoleId.PS5
            val values = Ps5ParamInfo.parse(text)
            titleId = values.titleId
            contentId = values.contentId
            kind = t(values.categoryText)
            region = t(Ps5ParamInfo.regionOf(values.contentId))
            title = oneLine(values.title)
            format = if (file != null) "param.json" else t("Folder")
            describe(null)
            Ps5Details.add(values, ::add)
        } else {
            val sfo = (file ?: existing("PARAM.SFO"))?.let { SfoFile.load(it) }
            console = sfo?.console
            format = if (file != null) "PARAM.SFO" else t("Folder")
            describe(sfo)
            describeValues()
        }
        add(t("Folder"), if (entry is StorageFolder) entry.location else parent?.location)
    }

    override val canSaveFiles: Boolean get() = false

    override fun openFile(file: PackageFile): RandomSource = (stored[file.name] ?: throw missing(file)).open()

    override fun close() {}

    /** The part of a game that holds PARAM.SFO, pictures and music. */
    private fun findDetails(folder: StorageFolder): StorageFolder = sequenceOf("PS3_GAME", "PSP_GAME", "sce_sys").firstNotNullOfOrNull { folder.find(it) as? StorageFolder } ?: folder

    private fun existing(name: String): StorageFile? = stored.values.firstOrNull { it.name.equals(name, ignoreCase = true) }

    /** Files next to the parameters and in the folders with trophies, changes and pictures. The game itself is not searched. */
    private fun collect(root: StorageFolder) {
        val entries = root.list().sortedBy { it.name.lowercase() }
        for (file in entries.filterIsInstance<StorageFile>()) stored[file.name] = file
        for (folder in entries.filterIsInstance<StorageFolder>().filter { it.name.lowercase() in wantedFolders }) {
            for ((path, file) in folder.walk(prefix = "${folder.name}/")) if (file is StorageFile) stored[path] = file
        }
    }

    private companion object {
        const val MOST_JSON = 4 shl 20
        val wantedFolders = setOf("tropdir", "trophy", "trophy2", "changeinfo", "keymap_rp", "livearea")
    }
}

/** Rows with values of a PS5 param.json. */
internal object Ps5Details {
    private val licenses = mapOf(
        "standard" to mark("license", "Standard"),
        "free" to mark("license", "Free"),
        "upgradable" to mark("Upgradable"),
        "demo" to mark("Demo"),
        "freemium" to mark("Freemium"),
    )

    private val languages = mapOf(
        "ar-AE" to mark("Arabic"), "cs-CZ" to mark("Czech"), "da-DK" to mark("Danish"), "de-DE" to mark("German"), "el-GR" to mark("Greek"),
        "en-GB" to mark("English (UK)"), "en-US" to mark("English (US)"), "es-419" to mark("Spanish (Latin America)"), "es-ES" to mark("Spanish (Spain)"),
        "fi-FI" to mark("Finnish"), "fr-CA" to mark("French (Canada)"), "fr-FR" to mark("French (France)"), "hu-HU" to mark("Hungarian"),
        "id-ID" to mark("Indonesian"), "it-IT" to mark("Italian"), "ja-JP" to mark("Japanese"), "ko-KR" to mark("Korean"), "nl-NL" to mark("Dutch"),
        "no-NO" to mark("Norwegian"), "pl-PL" to mark("Polish"), "pt-BR" to mark("Portuguese (Brazil)"), "pt-PT" to mark("Portuguese (Portugal)"),
        "ro-RO" to mark("Romanian"), "ru-RU" to mark("Russian"), "sv-SE" to mark("Swedish"), "th-TH" to mark("Thai"), "tr-TR" to mark("Turkish"),
        "vi-VN" to mark("Vietnamese"), "zh-Hans" to mark("Chinese (simplified)"), "zh-Hant" to mark("Chinese (traditional)"),
    )

    fun add(param: Ps5ParamInfo, add: (String, String?) -> Unit) {
        add(t("Version"), param.contentVersion)
        add(t("Master version"), param.masterVersion)
        add(t("Required firmware"), short(param.requiredFirmware).ifEmpty { t("Any") })
        add(t("SDK version"), short(Ps5ParamInfo.firmwareText(param.sdkVersion)))
        add(t("License"), licenses[param.drmType]?.let { t(it) } ?: param.drmType)
        add(t("Concept ID"), param.conceptId)
        param.root.obj("pubtools")?.let { tools ->
            add(t("Build date"), tools.text("creationDate"))
            add(t("Tool version"), tools.text("toolVersion"))
        }
        val names = param.root.obj("localizedParameters")?.filterValues { it is JsonObject }?.keys.orEmpty().map { languageName(it) }
        add(t("Languages"), Texts.listOf(names.sortedWith(Texts.collator())))
    }

    /** "06.50" becomes "6.50", as for the other consoles. */
    private fun short(version: String): String = if (version.length > 1 && version[0] == '0' && version[1] != '.') version.substring(1) else version

    private fun languageName(code: String): String =
        languages[code]?.let { t(it) } ?: Locale.forLanguageTag(code).getDisplayName(Texts.current.locale).ifEmpty { code }
}
