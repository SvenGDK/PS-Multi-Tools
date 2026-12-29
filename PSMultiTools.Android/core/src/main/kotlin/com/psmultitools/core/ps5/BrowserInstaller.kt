package com.psmultitools.core.ps5

import com.psmultitools.core.io.ExactJson
import com.psmultitools.core.io.FormatException
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.SqlDatabase
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.fileAt
import com.psmultitools.core.io.readAll
import com.psmultitools.core.net.ConsoleFtp
import com.psmultitools.core.net.FtpAddress
import com.psmultitools.core.net.Web
import com.psmultitools.core.text.Texts
import com.psmultitools.core.text.anyOf
import com.psmultitools.core.text.mark
import com.psmultitools.core.text.t
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** Files of the browser app that PS Multi Tools 16 had in its Tools folder. */
enum class BrowserFiles(val id: String, private val labelText: String, internal val names: List<String>) {
    /** The system app for /system_ex. */
    System(
        "NPXS40169", mark("Files of the system app (NPXS40169)"),
        listOf("license.txt", "manifest.json", "appdb/NPXS40169/icon0.png", "appdb/NPXS40169/ignore_devkit.dat", "appdb/NPXS40169/ignore_testkit.dat", "appdb/NPXS40169/param.json"),
    ),

    /** The picture and data of the entry in app.db. */
    App("NPXS20102", mark("Files of the entry in app.db (NPXS20102)"), listOf("icon0.png", "param.json"));

    val label: String get() = t(labelText)

    /** The folder with the files: the chosen one itself or its subfolder with the ID. */
    fun locate(chosen: StorageFolder?): StorageFolder? = chosen?.let { folder -> if (missingIn(folder) == null) folder else (folder.find(id) as? StorageFolder) ?: folder }

    /** First file that is missing in a folder, or null when all are there. */
    fun missingIn(folder: StorageFolder?): String? = names.firstOrNull { folder?.fileAt(it) == null }

    internal fun read(folder: StorageFolder, name: String): ByteArray = (folder.fileAt(name) ?: throw missing(name)).open().use { it.readAll(MAX_SIZE) }

    internal fun missing(name: String) = UserException(t("The file {0} is missing. It is part of PS Multi Tools 16. Choose its folder {1}.", name, id))

    private companion object {
        const val MAX_SIZE = 32 shl 20
    }
}

/** How the browser gets on the home screen. */
enum class BrowserMethod(private val labelText: String, private val helpText: String) {
    Automatic(mark("Automatic"), mark("Uses /system_ex if the FTP server can make it writable (command MTRW of ftpsrv and FTPS5), otherwise app.db.")),
    System(mark("As a system app in /system_ex"), mark("The FTP server has to support the command MTRW, which makes the system folders writable until the next restart.")),
    Database(mark("As an entry in app.db"), mark("Adds the browser for all users. Works with the layout of app.db before firmware 4.00 and with the newer one."));

    val label: String get() = t(labelText)
    val help: String get() = t(helpText)
}

/** What the check of the browser page has found. */
class BrowserCheck(val message: String, val isReady: Boolean)

/**
 * Puts the web browser of the PS5 on its home screen. Either as a system app in /system_ex, when the FTP server can make this folder writable,
 * or as an entry in app.db. The files of the app come from an earlier version of PS Multi Tools.
 */
class BrowserInstaller(private val address: FtpAddress, private val backups: ConsoleBackups, systemFiles: StorageFolder?, appFiles: StorageFolder?) {
    private val systemFolder = BrowserFiles.System.locate(systemFiles)
    private val appFolder = BrowserFiles.App.locate(appFiles)

    private val missingSystem: String? get() = BrowserFiles.System.missingIn(systemFolder)
    private val missingApp: String? get() = BrowserFiles.App.missingIn(appFolder)

    /** Tells before the installation which file is missing, null when it can start. */
    fun problem(method: BrowserMethod): String? {
        val system = missingSystem
        val app = missingApp
        return when {
            method == BrowserMethod.System && system != null -> BrowserFiles.System.missing(system)
            method == BrowserMethod.Database && app != null -> BrowserFiles.App.missing(app)
            system != null && app != null -> BrowserFiles.System.missing(system)
            else -> null
        }?.message
    }

    /** Question before the installation. */
    val question: String get() = Texts.sentences(t("System files of the PS5 at {0} will be changed.", address.host), UpdateBlocker.settingsQuestion)

    /** Installs the browser. An empty start page stands for the usual one. The backup is null when only /system_ex was changed. */
    fun install(method: BrowserMethod, startPage: String, operation: Operation): Pair<String, ConsoleBackup?> {
        val page = startPage.trim()
        if (page.isNotEmpty() && !Web.isAddress(page)) throw UserException(t("Enter an address that starts with http:// or https://."))
        problem(method)?.let { throw UserException(it) }
        ConsoleFtp.connect(address, operation).use { ftp ->
            if (method == BrowserMethod.System || method == BrowserMethod.Automatic && missingSystem == null) {
                if (makeSystemWritable(ftp, operation)) {
                    installToSystem(ftp, systemFolder!!, page, operation)
                    return t("The web browser is installed. If it does not appear on the home screen, restart the PS5.") to null
                }
                if (method == BrowserMethod.System) throw UserException(t("The FTP server cannot make /system_ex writable. Use the ftpsrv payload, or add the browser to app.db."))
                missingApp?.let { throw BrowserFiles.App.missing(it) }
            }
            val backup = installToDatabase(ftp, appFolder!!, page, operation)
            return Texts.sentences(t("The web browser was added to the home screen of all users."), UpdateBlocker.restartText) to backup
        }
    }

    /** Looks what is possible without changing anything. */
    fun check(operation: Operation): BrowserCheck = ConsoleFtp.connect(address, operation).use { ftp ->
        operation.log(t("Connected to {0}:{1}.", address.host, address.port))
        val hasDatabase = ftp.exists(UpdateBlocker.APP_PATH, operation)
        val hasSystem = ftp.exists(SYSTEM_APPS, operation)
        val isInstalled = ftp.exists("$SYSTEM_APPS/${BrowserFiles.System.id}/manifest.json", operation)
        operation.log(if (hasDatabase) t("app.db is there.") else t("The FTP server has no access to app.db."))
        operation.log(if (hasSystem) t("/system_ex is there.") else t("The FTP server has no access to /system_ex."))
        val system = missingSystem
        val app = missingApp
        operation.log(if (system == null) t("The files of the system app are complete: {0}", systemFolder?.location) else t("Missing: {0}", system))
        operation.log(if (app == null) t("The files of the entry are complete: {0}", appFolder?.location) else t("Missing: {0}", app))
        val isReady = hasSystem && system == null || hasDatabase && app == null
        when {
            isInstalled -> BrowserCheck(t("The system app is already installed. Installing it again replaces its files."), true)
            isReady -> BrowserCheck(t("The web browser can be installed."), true)
            else -> BrowserCheck(t("The web browser cannot be installed yet. The log shows what is missing."), false)
        }
    }

    /** Asks the FTP server to make /system_ex writable. ftpsrv and FTPS5 know the command. */
    internal fun makeSystemWritable(ftp: ConsoleFtp, operation: Operation): Boolean {
        val (isAccepted, answer) = ftp.tryCommand("MTRW", operation)
        operation.log(if (isAccepted) t("/system_ex is writable.") else t("/system_ex cannot be made writable: {0}", answer))
        return isAccepted
    }

    /** Copies the system app. [makeSystemWritable] has to be called first. */
    private fun installToSystem(ftp: ConsoleFtp, folder: StorageFolder, startPage: String, operation: Operation) {
        val names = BrowserFiles.System.names
        names.forEachIndexed { i, name ->
            operation.report(i.toLong(), names.size.toLong(), t("Uploading {0}", name.substringAfterLast('/')))
            var data = BrowserFiles.System.read(folder, name)
            if (startPage.isNotEmpty() && name.endsWith("param.json")) data = withStartPage(data, startPage)
            val target = "$SYSTEM_APPS/${BrowserFiles.System.id}/$name"
            ftp.write(target, data, operation)
            operation.log(target)
        }
        operation.report(1, 1)
    }

    /** Adds the entry to app.db for all users and copies the picture. Returns the backup of app.db. */
    private fun installToDatabase(ftp: ConsoleFtp, folder: StorageFolder, startPage: String, operation: Operation): ConsoleBackup {
        val files = BrowserFiles.App.names.map { "/data/apps/${BrowserFiles.App.id}/$it" to BrowserFiles.App.read(folder, it) }
        val backup = backups.create(address.host, TOOL_ID, t("web browser added"))
        ConsoleDatabase.download(ftp, UpdateBlocker.APP_PATH, backup, operation).use { database ->
            database.change { addRows(it, startPage.ifEmpty { START_PAGE }, operation::log) }
            // The picture goes first: an entry without picture would show an empty tile.
            for ((path, data) in files) {
                ftp.write(path, data, operation)
                operation.log(path)
            }
            database.upload(ftp, operation)
        }
        return backup
    }

    companion object {
        const val TOOL_ID = "ps5.browser-app"

        /** Start page of the entry in app.db. */
        const val START_PAGE = "https://cthugha.exploit.menu/"

        private const val SYSTEM_APPS = "/system_ex/rnps/apps"
        private const val TITLE = "Internet browser"
        private const val CONCEPT = "cid:local:NPXS20102"
        private const val CONTENT_ID = "IV9999-NPXS20102_00-XXXXXXXXXXXXXXXX"
        private const val HUB = "pshome:gamehub?titleId=NPXS20102"
        private const val APP_FOLDER = "/system_ex/app/NPXS20102"
        private const val SETTINGS = "pssettings:play?mode=settings&function=update"
        private const val ICON = "/user/data/apps/NPXS20102/icon0.png?ts=315532800"
        private const val OLD_DATE = "1994-12-03 00:00:00.110"
        private const val PROMOTE_DATE = "2022-06-15 09:58:16.693"
        private const val ICON_DATE = "2022-10-12 13:16:03.571"

        /** What the user has to know before app.db is changed. */
        val warning: String
            get() = Texts.sentences(
                t("Back up your saved games on the PS5 before app.db is changed, because a damaged database can make the console delete installed packages and saved games."),
                t("Then open the Settings and stay there until the PS5 is restarted."),
            )

        /** Question before the original app.db goes back. */
        fun restoreQuestion(backup: ConsoleBackup, host: String): String = Texts.sentences(
            t(
                "The app.db from the backup \"{0}\" will be written to the PS5 at {1}. Apps that were installed since then will disappear from the home screen until the database is rebuilt.",
                backup.title, host,
            ),
            UpdateBlocker.settingsQuestion,
        )

        /** Writes the original app.db to the console and returns a message for the user. */
        fun restore(address: FtpAddress, backup: ConsoleBackup, operation: Operation): String {
            ConsoleFtp.connect(address, operation).use { backup.restore(it, operation) }
            return Texts.sentences(t("The original app.db is back on the PS5."), UpdateBlocker.restartText)
        }

        /** Adds the rows of the browser. Only the meaning of the rows of two firmware generations is known, so the number of columns has to match. */
        internal fun addRows(database: SqlDatabase, startPage: String, log: (String) -> Unit) {
            val tables = database.query("SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name") { it.text(0).orEmpty() }
            val icons = tables.filter { it.startsWith("tbl_iconinfo") }
            if ("tbl_contentinfo" !in tables || "tbl_conceptmetadata" !in tables || icons.isEmpty()) throw UserException(t("app.db has an unknown layout. Nothing was changed."))

            insert(database, "tbl_contentinfo", contentRow(startPage))
            insert(database, "tbl_conceptmetadata", conceptRow())
            icons.forEach { insert(database, it, iconRow(false), iconRow(true)) }
            tables.filter { it.startsWith("tbl_concepticoninfo") }.forEach { insert(database, it, conceptIconRow(false), conceptIconRow(true)) }
            // Only the browser itself is noted. The order of the home screen and the entries of other titles stay as they are.
            tables.filter { it.startsWith("tbl_info") }.forEach { insert(database, it, listOf("nsx_content_flag_${BrowserFiles.App.id}", """{"deleted":false,"pushed":true}""")) }
            log(t(icons.size, "app.db: the browser was added for {0} user.", "app.db: the browser was added for {0} users.", icons.size))
        }

        private fun insert(database: SqlDatabase, table: String, vararg layouts: List<Any?>) {
            val quoted = NotificationDatabase.quote(table)
            val columns = database.query("PRAGMA table_info($quoted)") {}.size
            val row = layouts.firstOrNull { it.size == columns } ?: throw UserException(
                t(
                    "The firmware of this console uses a different layout of app.db: {0} has {1} columns instead of {2}. Nothing was changed.", table, columns,
                    Texts.anyOf(layouts.map { it.size.toString() }),
                ),
            )
            if (database.execute("INSERT OR REPLACE INTO $quoted VALUES (${row.joinToString(", ") { "?" }})", *row.toTypedArray()) != 1) {
                throw UserException(t("The browser could not be added to {0}. Nothing was changed.", table))
            }
        }

        internal fun withStartPage(param: ByteArray, startPage: String): ByteArray {
            val root = try {
                ExactJson.parse(String(param, Charsets.UTF_8).removePrefix("\uFEFF"), "param.json") as? JsonObject
            } catch (_: FormatException) {
                null
            } ?: throw FormatException(t("The param.json of the browser has an unknown format."))
            return ExactJson.write(JsonObject(LinkedHashMap(root).apply { put("deeplinkUri", JsonPrimitive(startPage)) }), "  ").toByteArray()
        }

        private fun empty(count: Int): Array<Any?> = arrayOfNulls(count)

        /** 58 values. */
        private fun contentRow(startPage: String): List<Any?> = listOf(
            BrowserFiles.App.id, CONTENT_ID, TITLE, APP_FOLDER, OLD_DATE, 0, 2, null, 100, 0, 22, 146, 0, null, 0, 0, PROMOTE_DATE, OLD_DATE, "game", *empty(8), 0, 0, "2022-10-03 09:08:36.703", 0, 1, 67108864,
            null, 0, 0, 0, CONCEPT, startPage, HUB, 0, 0, null, ICON, null, null, 0, null, 0, 196611, null, null, 4, 0, 0, null, 0, appInformation(),
        )

        /** 32 values. */
        private fun conceptRow(): List<Any?> = listOf(
            CONCEPT, BrowserFiles.App.id, TITLE, "$APP_FOLDER/sce_sys", "2022-06-15 10:00:35.132", 847, 5, 0, 0, 146, 0, 1, 1, 2, 66049, SETTINGS, HUB, ICON, *empty(14),
        )

        /** 72 values before firmware 4.00, 77 since then. */
        private fun iconRow(isNew: Boolean): List<Any?> = listOf(
            BrowserFiles.App.id, TITLE, *if (isNew) arrayOf<Any?>(CONCEPT, 0) else empty(0), ICON_DATE, 847, *empty(4), OLD_DATE, OLD_DATE, *if (isNew) arrayOf<Any?>(2) else empty(0), 146, 1, 0, 0, SETTINGS, HUB,
            0, 0, 0, 0, 0, 4295163907L, CONTENT_ID, *empty(if (isNew) 51 else 49),
        )

        /** 53 values before firmware 4.00, 54 since then. */
        private fun conceptIconRow(isNew: Boolean): List<Any?> = listOf(
            CONCEPT, 1, 0, TITLE, ICON_DATE, 847, null, null, 0, null, OLD_DATE, BrowserFiles.App.id, TITLE, 0, null, ICON_DATE, 2194, 1, 1, 0, 0, 1, 0, null, PROMOTE_DATE, OLD_DATE, 0, SETTINGS, HUB, APP_FOLDER, ICON,
            null, null, 1, 0, *empty(4), 0, *if (isNew) arrayOf<Any?>(0) else empty(0), "0", *empty(12),
        )

        /** The column AppInfoJson: one object per value, sorted by key. Numbers have type 0 and size 8, texts type 2 and their length. */
        private fun appInformation(): String {
            val values = listOf<Pair<String, Any>>(
                "#_access_index" to 22L, "#_contents_status" to 0L, "#_install_time" to OLD_DATE, "#_last_access_time" to "2022-06-15 10:00:35.132", "#_mtime" to "2022-10-03 09:08:36.703", "#_promote_time" to PROMOTE_DATE,
                "#_size" to 0L, "#exit_type" to 0L, "APP_TYPE" to 0L, "ATTRIBUTE" to 0L, "ATTRIBUTE2" to 0L, "ATTRIBUTE3" to 0L, "ATTRIBUTE_EXE" to 0L, "ATTRIBUTE_INTERNAL" to 0L, "CATEGORY_TYPE" to 67108864L,
                "CONTENT_BADGE_TYPE" to 0L, "CONTENT_ID" to CONTENT_ID, "DISPLAYLOCATION" to 146L, "DISP_LOCATION_1" to 0L, "DISP_LOCATION_2" to 0L, "DOWNLOAD_DATA_SIZE" to 0L, "HUBAPP_URI" to HUB, "MASS_SIZE" to 0L,
                "METADATA_ID" to "prior:shellapp", "NOTICE_SCREEN_VERSION" to 0L, "PARENTAL_LEVEL" to 0L, "PUBTOOL_VERSION" to 0L, "SERVICE_LAUNCH_BUTTON_KEY_CODE" to 0L, "TITLE" to TITLE, "TITLE_01" to TITLE,
                "TITLE_ID" to BrowserFiles.App.id, "USER_DEFINED_PARAM_1" to 0L, "USER_DEFINED_PARAM_2" to 0L, "USER_DEFINED_PARAM_3" to 0L, "USER_DEFINED_PARAM_4" to 0L, "_app_format_type" to 1L, "_contents_ext_type" to 0L,
                "_contents_location" to 2L, "_current_slot" to 0L, "_disable_live_detail" to 0L, "_external_hdd_app_status" to 0L, "_hdd_location" to 0L, "_install_status" to 0L, "_install_sub_status" to 1L,
                "_install_version" to 289074801081843713L, "_local_concept_id" to CONCEPT, "_m2_device_id" to 0L, "_metadata_path" to "$APP_FOLDER/sce_sys", "_not_install_sub_status" to 0L, "_org_path" to APP_FOLDER,
                "_path_changeinfo_info" to 0L, "_path_icon0_info" to -8070450532247928832L, "_path_icon0_info_time_stamp" to 315532800L, "_path_info" to 0L, "_path_info_2" to 0L, "_path_pic0_info" to 0L,
                "_path_pic0_info_time_stamp" to 0L, "_path_pic1_info" to 0L, "_path_pic1_info_time_stamp" to 0L, "_path_promotion0_info" to 0L, "_primary_title_sort" to 196611L, "_ps_platform" to 0L, "_size_other_hdd" to 0L,
                "_sort_priority" to 6L, "_uninstallable" to 0L, "_view_category" to 0L, "sync_index" to 195L,
            )
            val fields = values.map { (key, value) ->
                val data: JsonElement = if (value is Long) JsonPrimitive(value) else JsonPrimitive(value.toString())
                JsonObject(linkedMapOf("data" to data, "key" to JsonPrimitive(key), "size" to JsonPrimitive((value as? String)?.length ?: 8), "type" to JsonPrimitive(if (value is String) 2 else 0)))
            }
            val zero = JsonPrimitive(0)
            return ExactJson.write(JsonObject(linkedMapOf("field_list" to JsonArray(fields), "mimeType" to zero, "mimeTypeFormatVersion" to zero, "parserId" to zero, "promoterFormatVersion" to zero)))
        }
    }
}
