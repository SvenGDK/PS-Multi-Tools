package com.psmultitools.core.ps5

import com.psmultitools.core.io.ExactJson
import com.psmultitools.core.io.JsonText
import com.psmultitools.core.io.SqlDatabase
import com.psmultitools.core.io.UserException
import com.psmultitools.core.io.asText
import com.psmultitools.core.text.t
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** A web page that the notification with the web browser offers, or a shortcut to a page of the system. */
data class NotificationBookmark(val name: String, val url: String)

/** A notification in the database. */
data class NotificationEntry(val id: Long, val user: Long, val text: String, val address: String)

/**
 * The list of notifications of a PS5 (notification2.db). A notification can carry buttons that open pages of the system or the web browser,
 * so an entry in this list works like a shortcut.
 */
object NotificationDatabase {
    const val TOOL_ID = "ps5.notifications"
    const val REMOTE_PATH = "/system_data/priv/mms/notification2.db"

    /** Older list of the console. It knows the users when the new one is still empty. */
    const val OLD_REMOTE_PATH = "/system_data/priv/mms/notification.db"

    /** Number of columns that get a value, without the column "title_icon" that newer firmware has. */
    private const val KNOWN_COLUMNS = 16
    private const val TITLE_ICON = "title_icon"

    /** Shortcuts of the page with one tap. The names stay English, because the console shows them that way in every language. */
    val readyLinks: List<NotificationBookmark> = listOf(
        NotificationBookmark("\u2605Debug Settings", "pssettings:play?function=debug_settings"),
        NotificationBookmark("\u2605Saved Data Management", "pssettings:play?function=savedata"),
        NotificationBookmark("\u2605Saved Data Management PS4", "pssettings:play?function=savedata_ps4"),
    )

    /** Known addresses of the system. The ones that end with "=" need a value of the user, for example a title ID. */
    val actions: List<String> = """
        pssettings:play?mode=settings&function=debug_settings
        pssettings:play?mode=settings&function=language
        pssettings:play?mode=settings&function=storage&storage=internal&userid=
        pstc:browse
        pssettings:play?mode=settings&function=savedata
        pssettings:play?mode=settings&function=controller
        pssettings:play?mode=settings&function=mic_level
        pssettings:play?mode=settings&function=adjust_controller_light
        pssettings:play?mode=settings&function=safearea
        pssettings:play?mode=settings&function=video
        pssettings:play?mode=settings&function=eye_distance
        pssettings:play?mode=settings&function=notification
        pssettings:play?mode=settings&function=network
        pssettings:play?mode=settings&function=adjust_controller_light&caller=LoginMgr&deviceId=
        psappinst:workspace-setting?titleid=
        psgamedatamgmt:play?titleId=
        pspatchcheck:update-history?titleid=
        psappinst:switch-content-config?titleid=
        psactivity:showUams?npTitleId=
        psactivity:showConfig?npTitleId=
        pssettings:play?function=savedata
        pssettings:play?function=savedata_ps4
        psbase:shell?c=coredump_and_quit&id=
        psbase:shell?c=coredump_and_continue&id=
        psbase:shell?c=play_go_snapshot_by_title_id&id=
        psbase:shell?c=play_go_revert_to_snapshot&id=
        psbase:shell?c=play_go_resume&id=
        psbase:shell?c=play_go_suspend&id=
        psappinst:pat-uninstall?titleid=
        pscontentinfo:copyright?titleId=
        pscontentinfo:info?titleId=
        pssettings:play?function=delete_contents_by_titleid&titleID=
        pssmdlg:open?dialogName=AppDeleteDialog&customParam=
        pspatchcheck:check-for-update?titleid=
        psbase:shell?c=playgo_debug_set_bandwidth&id=&bandwidth=
        psbase:shell?c=play_go_revert_to_full_state&id=&language=
        psbase:shell?c=playgo_debug_reset_to_initial_payload&id=&scenarioId=
        psbase:shell?c=playgo_debug_reset_to_initial_payload&id=
        pscapturemenu:main?preloaded=true
        pscapturemenu:back
        pscapturemenu:main
        pscapturemenu:error
        pscapturemenu:capture-mode
        pssshot:play?json=
        pscheckout:main?preloaded=true
        pscheckout:
        psnotification:main
        pssettings:play?function=initial_setup
        pssettings:accounts?entry=initialsetup
        psinitialsetup:complete
        psinitialsetup:next_phase_value_only
        psinitialsetup:next
        pssettings:play?function=delete_contents
        psbigappcompanion:continuelaunch
        psbigappcompanion:waitlaunch
        psbigappcompanion:multidisc?mode=reboot&language_mask=
        psbigappcompanion:killapp
        psbigappcompanion:rebootapp
        psbigappcompanion:continuelaunch?id=
        pscloudplayer:play?titleId=
        psdlmgmt:show?tab=errors&titleId=
        psaccounts:signin?userId=
        pssettings:play?function=set_date_and_time_now
        psdlmgmt:show?tab=errors
        pssettings:play?function=video_output_info
        pscontrolcenter:main?preloaded=true
        pscontrolcenter:main?function-control
        pscontrolcenter:main?target=action-card&acIndex=
        pshomeui:navigateToHome&intro=login
        pshomeui:main?intro=hidden&postAutoLogin=true
        pshomeui:main?bootCondition=appRestart
        pshomeui:navigateToHome?lastFocusTitleId=&avoidFg=true
        psmediahub:main?id=lotus_partner&key=
        pscontrolcenter:main?resume=true&action=true
        pscontrolcenter:main?resume=true
        pshomeui:main?intro=hidden
        pssettings:play?function=language&reason=system_lang_changed&openId=
        pssettings:accounts?entry=asktocommunicate&titleId=
        pssettings:play?mode=settings&function=privacy_settings_truename
        cdlg:usbstorage
        cdlg:savedata
        cdlg:playgodialog
        cdlg:playerreview
        cdlg:netctlap
        cdlg:message
        cdlg:gamecustomdata
        cdlg:g2p
        cdlg:mf?entry=accountunlink
        psbase:multidisc?mode=reboot
        cdlg:player-selection?param=result
        cdlg:player-invitation
        psbase:open_psn_service_status?^smcid=
        psbigappcompanion:rebootapp?^titleId=
        psal:play?id=&^arg=
        psal2int:play?id=&intentRequestId=
        psaccounts:usermanagement?userId=
        psaccounts:login?^deviceId=
        psaccounts:switchuser?userId=
        psaccounts:logout?userId=
    """.lines().map { it.trim() }.filter { it.isNotEmpty() }

    /** The users that have notifications. */
    fun users(database: SqlDatabase): List<Long> =
        database.query("SELECT DISTINCT user_id FROM notification WHERE user_id IS NOT NULL ORDER BY user_id") { it.text(0)?.trim()?.toLongOrNull() }.filterNotNull()

    /** All notifications, newest first. */
    fun list(database: SqlDatabase): List<NotificationEntry> {
        // The text of the notification, and what the console has looked up for it, for example the names of games.
        val columns = layout(database)
        return database.query("SELECT id, user_id, CAST(${quote(columns[12])} AS TEXT), CAST(${quote(columns[14])} AS TEXT) FROM notification ORDER BY id DESC") { row ->
            val (text, address) = describe(row.text(2).orEmpty(), row.text(3).orEmpty())
            NotificationEntry(row.long(0) ?: 0, row.long(1) ?: 0, text, address)
        }
    }

    /** Adds a shortcut for each user. */
    fun addLink(database: SqlDatabase, users: Collection<Long>, name: String, address: String) = insert(
        database, users, notification(name, listOf(NotificationBookmark(t("Open"), address)), isBrowser = false), "1740177210",
        """{"titleInfos":[],"userInfos":[],"completed":true,"updatedDateTime":"2022-10-08T17:16:03.512Z"}""", "",
    )

    /** Adds a notification that opens the web browser with one button for each page. */
    fun addBrowser(database: SqlDatabase, users: Collection<Long>, pages: List<NotificationBookmark>) {
        if (pages.isEmpty()) throw UserException(t("Add at least one page for the web browser."))
        insert(
            database, users, notification(t("Web browser"), pages, isBrowser = true), "2871025089",
            """{"titleInfos":[{"icon":"","name":"","titleKey":"{\"objectType\":\"TitleByTitle\",\"titleIds\":[\"\"]}"}],"userInfos":[],"completed":true,"updatedDateTime":""}""", null,
        )
    }

    fun remove(database: SqlDatabase, id: Long) {
        if (database.execute("DELETE FROM notification WHERE id = ?", id) != 1) throw UserException(t("The notification does not exist anymore."))
    }

    /** The content of a notification as the console stores it. */
    internal fun notification(text: String, links: List<NotificationBookmark>, isBrowser: Boolean): String {
        val preview = group("viewData" to group("icon" to icon("download", if (isBrowser) "" else "Predefined"), "message" to body("")))
        val actions = links.map {
            group("actionName" to JsonPrimitive(it.name), "actionType" to JsonPrimitive("DeepLink"), "defaultFocus" to JsonPrimitive(true), "parameters" to group("actionUrl" to JsonPrimitive(it.url)))
        }
        return ExactJson.write(
            group(
                "bundleName" to JsonPrimitive(if (isBrowser) "download" else ""),
                "channelType" to JsonPrimitive("Downloads"),
                "isAnonymous" to JsonPrimitive(true),
                "isImmediate" to JsonPrimitive(isBrowser),
                "platformViews" to group("previewDisabled" to preview),
                "priority" to JsonPrimitive(1),
                "toastOverwriteType" to JsonPrimitive("No"),
                "useCaseId" to JsonPrimitive("NUC249"),
                "viewData" to group("actions" to JsonArray(actions), "icon" to icon("localasset_system_software_default", "Predefined"), "message" to body(""), "subMessage" to body(text)),
                "viewTemplateType" to JsonPrimitive("InteractiveToastTemplateB"),
            ),
        )
    }

    private fun group(vararg values: Pair<String, JsonElement>) = JsonObject(linkedMapOf(*values))

    private fun icon(name: String, type: String) = group("parameters" to group("icon" to JsonPrimitive(name)), "type" to JsonPrimitive(type))

    private fun body(text: String) = group("body" to JsonPrimitive(text))

    private fun insert(database: SqlDatabase, users: Collection<Long>, data: String, time: String, status: String, titleIcon: String?) {
        if (users.isEmpty()) throw UserException(t("Choose a user first."))
        val columns = layout(database)
        val names = columns.joinToString(", ") { quote(it) }
        val places = columns.joinToString(", ") { "?" }
        var id = database.query("SELECT COALESCE(MAX(id), 0) FROM notification") { it.long(0) }.firstOrNull() ?: 0
        for (user in users) {
            val values = listOf<Any?>(++id, user, 0, 1, null, null, time, "", "xxx", "", "", "", data, null, status, null) + if (columns.size > KNOWN_COLUMNS) listOf(titleIcon) else emptyList()
            if (database.execute("INSERT INTO notification ($names) VALUES ($places)", *values.toTypedArray()) != 1) throw UserException(t("The notification could not be added."))
        }
    }

    /**
     * Names of the columns that get a value: the first 16 in the order of the table, then "title_icon" when it exists. Only the meaning of these is known,
     * so other columns must allow to stay empty.
     */
    private fun layout(database: SqlDatabase): List<String> {
        val all = database.query("PRAGMA table_info(notification)") { it.text(1).orEmpty() to (it.long(3) != 0L && it.text(4) == null) }
        if (all.isEmpty()) throw UserException(t("The file contains no notifications. Choose the notification2.db of a PS5."))
        val columns = all.filter { it.first != TITLE_ICON }
        if (columns.size < KNOWN_COLUMNS || columns[0].first != "id" || columns[1].first != "user_id") {
            throw UserException(t("The firmware of this console stores notifications in an unknown way ({0} columns). Nothing was changed.", columns.size))
        }
        columns.drop(KNOWN_COLUMNS).firstOrNull { it.second }?.let { throw UserException(t("The firmware of this console needs a value in the unknown column {0}. Nothing was changed.", it.first)) }
        return columns.take(KNOWN_COLUMNS).map { it.first } + if (columns.size < all.size) listOf(TITLE_ICON) else emptyList()
    }

    private fun describe(json: String, lookedUp: String): Pair<String, String> {
        val root = JsonText.objectOf(json) ?: return t("(unknown format)") to ""
        val view = root["viewData"] as? JsonObject
        val titles = titlesOf(lookedUp)
        val text = listOf(textOf(view?.get("message"), titles), textOf(view?.get("subMessage"), titles)).filter { it.isNotBlank() }.joinToString(" ")
        val action = (view?.get("actions") as? JsonArray)?.firstOrNull() as? JsonObject
        return text.ifEmpty { t("(no text)") } to (action?.get("parameters") as? JsonObject)?.get("actionUrl").asText().orEmpty()
    }

    private fun titlesOf(lookedUp: String): JsonArray? = try {
        if (lookedUp.isEmpty()) null else (JsonText.parse(lookedUp) as? JsonObject)?.get("titleInfos") as? JsonArray
    } catch (_: SerializationException) {
        null
    }

    /** "%titleByTitle%: version 01.041.000" has a place for the name of a game. The console keeps the names it has found next to the notification. */
    private fun textOf(message: JsonElement?, titles: JsonArray?): String {
        val group = message as? JsonObject ?: return ""
        var text = group["body"].asText().orEmpty()
        val places = group["placeHolders"] as? JsonObject ?: return text
        for ((name, place) in places) {
            val values = place as? JsonObject
            val id = (values?.get("npTitleIds") as? JsonArray)?.firstOrNull().asText()
            val entry = titles?.firstOrNull { title -> id != null && (title as? JsonObject)?.get("titleKey").asText()?.contains(id) == true }
            val title = (entry as? JsonObject)?.get("name").asText() ?: id?.substringBefore('_')
            text = text.replace("%$name%", title ?: values?.get("defaultValue").asText().orEmpty())
        }
        return text
    }

    internal fun quote(name: String): String = "\"" + name.replace("\"", "\"\"") + "\""
}
