import Foundation

/// A web page that the notification with the web browser offers, or a shortcut to a page of the system.
struct NotificationBookmark: Hashable {
    let name: String
    let url: String
}

/// A notification in the database.
struct NotificationEntry: Hashable {
    let id: Int
    let user: Int
    let text: String
    let address: String
}

/// The list of notifications of a PS5 (notification2.db). A notification can carry buttons that open pages of the system or the web browser, so an entry in this
/// list works like a shortcut.
enum NotificationDatabase {
    static let toolId = "ps5.notifications"
    static let remotePath = "/system_data/priv/mms/notification2.db"

    /// Older list of the console. It knows the users when the new one is still empty.
    static let oldRemotePath = "/system_data/priv/mms/notification.db"

    /// Number of columns that get a value, without the column "title_icon" that newer firmware has.
    private static let knownColumns = 16
    private static let titleIcon = "title_icon"

    /// Shortcuts of the page with one tap. The names stay English, because the console shows them that way in every language.
    static let readyLinks: [NotificationBookmark] = [
        NotificationBookmark(name: "\u{2605}Debug Settings", url: "pssettings:play?function=debug_settings"),
        NotificationBookmark(name: "\u{2605}Saved Data Management", url: "pssettings:play?function=savedata"),
        NotificationBookmark(name: "\u{2605}Saved Data Management PS4", url: "pssettings:play?function=savedata_ps4"),
    ]

    /// Known addresses of the system. The ones that end with "=" need a value of the user, for example a title ID.
    static let actions: [String] = """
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
        """.lines()

    /// The users that have notifications.
    static func users(_ database: SqlDatabase) throws -> [Int] {
        try database.query("SELECT DISTINCT user_id FROM notification WHERE user_id IS NOT NULL ORDER BY user_id") { $0.text(0).flatMap { Int($0.trim()) } }.compactMap { $0 }
    }

    /// All notifications, newest first.
    static func list(_ database: SqlDatabase) throws -> [NotificationEntry] {
        // The text of the notification, and what the console has looked up for it, for example the names of games.
        let columns = try layout(database)
        let statement = "SELECT id, user_id, CAST(\(quote(columns[12])) AS TEXT), CAST(\(quote(columns[14])) AS TEXT) FROM notification ORDER BY id DESC"
        return try database.query(statement) { row in
            let (text, address) = describe(row.text(2) ?? "", row.text(3) ?? "")
            return NotificationEntry(id: row.int(0) ?? 0, user: row.int(1) ?? 0, text: text, address: address)
        }
    }

    /// Adds a shortcut for each user.
    static func addLink(_ database: SqlDatabase, _ users: [Int], _ name: String, _ address: String) throws {
        let data = notification(name, [NotificationBookmark(name: t("Open"), url: address)], false)
        let status = #"{"titleInfos":[],"userInfos":[],"completed":true,"updatedDateTime":"2022-10-08T17:16:03.512Z"}"#
        try insert(database, users, data, "1740177210", status, "")
    }

    /// Adds a notification that opens the web browser with one button for each page.
    static func addBrowser(_ database: SqlDatabase, _ users: [Int], _ pages: [NotificationBookmark]) throws {
        if pages.isEmpty { throw UserException(t("Add at least one page for the web browser.")) }
        let status = #"{"titleInfos":[{"icon":"","name":"","titleKey":"{\"objectType\":\"TitleByTitle\",\"titleIds\":[\"\"]}"}],"userInfos":[],"completed":true,"updatedDateTime":""}"#
        try insert(database, users, notification(t("Web browser"), pages, true), "2871025089", status, nil)
    }

    static func remove(_ database: SqlDatabase, _ id: Int) throws {
        if try database.execute("DELETE FROM notification WHERE id = ?", id) != 1 { throw UserException(t("The notification does not exist anymore.")) }
    }

    /// The content of a notification as the console stores it.
    static func notification(_ text: String, _ links: [NotificationBookmark], _ isBrowser: Bool) -> String {
        let actions: [Json] = links.map { link in
            .object(["actionName": .text(link.name), "actionType": .text("DeepLink"), "defaultFocus": .bool(true), "parameters": .object(["actionUrl": .text(link.url)])])
        }
        let preview: JsonObject = ["viewData": .object(["icon": icon("download", isBrowser ? "" : "Predefined"), "message": body("")])]
        let view: JsonObject = ["actions": .list(actions), "icon": icon("localasset_system_software_default", "Predefined"), "message": body(""), "subMessage": body(text)]
        let root: JsonObject = [
            "bundleName": .text(isBrowser ? "download" : ""),
            "channelType": .text("Downloads"),
            "isAnonymous": .bool(true),
            "isImmediate": .bool(isBrowser),
            "platformViews": .object(["previewDisabled": .object(preview)]),
            "priority": .number(1),
            "toastOverwriteType": .text("No"),
            "useCaseId": .text("NUC249"),
            "viewData": .object(view),
            "viewTemplateType": .text("InteractiveToastTemplateB"),
        ]
        return ExactJson.write(.object(root))
    }

    private static func icon(_ name: String, _ type: String) -> Json { .object(["parameters": .object(["icon": .text(name)]), "type": .text(type)]) }

    private static func body(_ text: String) -> Json { .object(["body": .text(text)]) }

    private static func insert(_ database: SqlDatabase, _ users: [Int], _ data: String, _ time: String, _ status: String, _ icon: String?) throws {
        if users.isEmpty { throw UserException(t("Choose a user first.")) }
        let columns = try layout(database)
        let names = columns.map(quote).joined(separator: ", ")
        let places = columns.map { _ in "?" }.joined(separator: ", ")
        var id = try database.query("SELECT COALESCE(MAX(id), 0) FROM notification") { $0.int(0) ?? 0 }.first ?? 0
        for user in users {
            id += 1
            var values: [Any?] = [id, user, 0, 1, nil, nil, time, "", "xxx", "", "", "", data, nil, status, nil]
            if columns.count > knownColumns { values.append(icon) }
            if try database.execute("INSERT INTO notification (\(names)) VALUES (\(places))", values: values) != 1 {
                throw UserException(t("The notification could not be added."))
            }
        }
    }

    /// Names of the columns that get a value: the first 16 in the order of the table, then "title_icon" when it exists. Only the meaning of these is known, so other
    /// columns must allow to stay empty.
    private static func layout(_ database: SqlDatabase) throws -> [String] {
        let all = try database.query("PRAGMA table_info(notification)") { (name: $0.text(1) ?? "", needsValue: $0.int(3) != 0 && $0.text(4) == nil) }
        if all.isEmpty { throw UserException(t("The file contains no notifications. Choose the notification2.db of a PS5.")) }
        let columns = all.filter { $0.name != titleIcon }
        if columns.count < knownColumns || columns[0].name != "id" || columns[1].name != "user_id" {
            throw UserException(t("The firmware of this console stores notifications in an unknown way ({0} columns). Nothing was changed.", columns.count))
        }
        if let unknown = columns.dropFirst(knownColumns).first(where: \.needsValue) {
            throw UserException(t("The firmware of this console needs a value in the unknown column {0}. Nothing was changed.", unknown.name))
        }
        return columns.prefix(knownColumns).map(\.name) + (columns.count < all.count ? [titleIcon] : [])
    }

    private static func describe(_ json: String, _ lookedUp: String) -> (text: String, address: String) {
        guard let root = JsonText.objectOf(json) else { return (t("(unknown format)"), "") }
        let view = root.obj("viewData")
        let titles = JsonText.objectOf(lookedUp)?.list("titleInfos") ?? []
        let text = [textOf(view?["message"], titles), textOf(view?["subMessage"], titles)].filter(\.isNotBlank).joined(separator: " ")
        let address = view?.list("actions").first?["parameters"]?["actionUrl"]?.asText
        return (text.isEmpty ? t("(no text)") : text, address ?? "")
    }

    /// "%titleByTitle%: version 01.041.000" has a place for the name of a game. The console keeps the names it has found next to the notification.
    private static func textOf(_ message: Json?, _ titles: [Json]) -> String {
        guard let group = message?.object else { return "" }
        var text = group.text("body")
        guard let places = group.obj("placeHolders") else { return text }
        for (name, place) in places {
            let id = place["npTitleIds"]?.list?.first?.asText
            let entry = id.flatMap { id in titles.first { $0["titleKey"]?.asText?.contains(id) == true } }
            let title = entry?["name"]?.asText ?? id?.substringBefore("_")
            text = text.replacingOccurrences(of: "%" + name + "%", with: title ?? place["defaultValue"]?.asText ?? "")
        }
        return text
    }

    /// The name of a table or column in a statement.
    static func quote(_ name: String) -> String { "\"" + name.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
}
