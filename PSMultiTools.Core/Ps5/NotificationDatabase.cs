using System.Globalization;
using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.Json.Nodes;
using Microsoft.Data.Sqlite;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Ps5;

/// <summary>A web page that the notification with the web browser offers.</summary>
public sealed record NotificationBookmark(string Name, string Url);

/// <summary>A notification in the database.</summary>
public sealed record NotificationEntry(long Id, long User, string Text, string Address)
{
    public override string ToString() => Text;
}

/// <summary>
/// The list of notifications of a PS5 (notification2.db). A notification can carry buttons that open pages of the system or the web browser,
/// so an entry in this list works like a shortcut.
/// </summary>
public static class NotificationDatabase
{
    public const string ToolId = "ps5.notifications";
    public const string RemotePath = "/system_data/priv/mms/notification2.db";

    /// <summary>Older list of the console. It knows the users when the new one is still empty.</summary>
    public const string OldRemotePath = "/system_data/priv/mms/notification.db";

    /// <summary>Number of columns that get a value, without the column "title_icon" that newer firmware has.</summary>
    private const int KnownColumns = 16;

    private static readonly JsonSerializerOptions Compact = new() { Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping };

    /// <summary>Shortcuts of the page with one click: name and address. The names stay English, because the console shows them that way in every language.</summary>
    public static IReadOnlyList<NotificationBookmark> ReadyLinks { get; } =
    [
        new("★Debug Settings", "pssettings:play?function=debug_settings"),
        new("★Saved Data Management", "pssettings:play?function=savedata"),
        new("★Saved Data Management PS4", "pssettings:play?function=savedata_ps4"),
    ];

    /// <summary>Known addresses of the system. The ones that end with "=" need a value of the user, for example a title ID.</summary>
    public static IReadOnlyList<string> Actions { get; } = """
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
        """.Split('\n', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);

    /// <summary>The users that have notifications.</summary>
    public static IReadOnlyList<long> Users(string file) => ConsoleDatabase.Read(file, connection =>
    {
        using var command = Command(connection, null, "SELECT DISTINCT user_id FROM notification WHERE user_id IS NOT NULL ORDER BY user_id");
        using var reader = command.ExecuteReader();
        var users = new List<long>();
        while (reader.Read()) if (long.TryParse(Convert.ToString(reader.GetValue(0), CultureInfo.InvariantCulture), NumberStyles.Integer, CultureInfo.InvariantCulture, out long user)) users.Add(user);
        return (IReadOnlyList<long>)users;
    });

    /// <summary>All notifications, newest first.</summary>
    public static IReadOnlyList<NotificationEntry> List(string file) => ConsoleDatabase.Read(file, connection =>
    {
        // The text of the notification, and what the console has looked up for it, for example the names of games.
        var columns = Layout(connection, null);
        using var command = Command(connection, null, $"SELECT id, user_id, CAST({Quote(columns[12])} AS TEXT), CAST({Quote(columns[14])} AS TEXT) FROM notification ORDER BY id DESC");
        using var reader = command.ExecuteReader();
        var entries = new List<NotificationEntry>();
        while (reader.Read())
        {
            var (text, address) = Describe(reader.IsDBNull(2) ? "" : reader.GetString(2), reader.IsDBNull(3) ? "" : reader.GetString(3));
            entries.Add(new NotificationEntry(reader.GetInt64(0), reader.IsDBNull(1) ? 0 : reader.GetInt64(1), text, address));
        }
        return (IReadOnlyList<NotificationEntry>)entries;
    });

    /// <summary>Adds a shortcut for each user.</summary>
    public static void AddLink(SqliteConnection connection, SqliteTransaction transaction, IReadOnlyCollection<long> users, string name, string address)
        => Insert(connection, transaction, users, Notification(name, [new NotificationBookmark(T("Open"), address)], isBrowser: false), "1740177210",
            """{"titleInfos":[],"userInfos":[],"completed":true,"updatedDateTime":"2022-10-08T17:16:03.512Z"}""", "");

    /// <summary>Adds a notification that opens the web browser with one button for each bookmark.</summary>
    public static void AddBrowser(SqliteConnection connection, SqliteTransaction transaction, IReadOnlyCollection<long> users, IReadOnlyList<NotificationBookmark> bookmarks)
    {
        if (bookmarks.Count == 0) throw new UserException(T("Add at least one page for the web browser."));
        Insert(connection, transaction, users, Notification(T("Web browser"), bookmarks, isBrowser: true), "2871025089",
            """{"titleInfos":[{"icon":"","name":"","titleKey":"{\"objectType\":\"TitleByTitle\",\"titleIds\":[\"\"]}"}],"userInfos":[],"completed":true,"updatedDateTime":""}""", null);
    }

    public static void Remove(SqliteConnection connection, SqliteTransaction transaction, long id)
    {
        using var command = Command(connection, transaction, "DELETE FROM notification WHERE id = $id", ("$id", id));
        if (command.ExecuteNonQuery() != 1) throw new UserException(T("The notification does not exist anymore."));
    }

    /// <summary>The content of a notification as the console stores it.</summary>
    internal static string Notification(string text, IReadOnlyList<NotificationBookmark> links, bool isBrowser) => new JsonObject
    {
        ["bundleName"] = isBrowser ? "download" : "",
        ["channelType"] = "Downloads",
        ["isAnonymous"] = true,
        ["isImmediate"] = isBrowser,
        ["platformViews"] = new JsonObject { ["previewDisabled"] = new JsonObject { ["viewData"] = new JsonObject { ["icon"] = Icon("download", isBrowser ? "" : "Predefined"), ["message"] = Body("") } } },
        ["priority"] = 1,
        ["toastOverwriteType"] = "No",
        ["useCaseId"] = "NUC249",
        ["viewData"] = new JsonObject
        {
            ["actions"] = new JsonArray([.. links.Select(l => new JsonObject
            {
                ["actionName"] = l.Name, ["actionType"] = "DeepLink", ["defaultFocus"] = true, ["parameters"] = new JsonObject { ["actionUrl"] = l.Url },
            })]),
            ["icon"] = Icon("localasset_system_software_default", "Predefined"),
            ["message"] = Body(""),
            ["subMessage"] = Body(text),
        },
        ["viewTemplateType"] = "InteractiveToastTemplateB",
    }.ToJsonString(Compact);

    private static JsonObject Icon(string name, string type) => new() { ["parameters"] = new JsonObject { ["icon"] = name }, ["type"] = type };

    private static JsonObject Body(string text) => new() { ["body"] = text };

    private static void Insert(SqliteConnection connection, SqliteTransaction transaction, IReadOnlyCollection<long> users, string data, string time, string status, string? titleIcon)
    {
        if (users.Count == 0) throw new UserException(T("Choose a user first."));
        var columns = Layout(connection, transaction);
        bool hasTitleIcon = columns.Count > KnownColumns;
        string names = string.Join(", ", columns.Select(Quote)), places = string.Join(", ", columns.Select((_, i) => $"$p{i}"));
        long id;
        using (var last = Command(connection, transaction, "SELECT COALESCE(MAX(id), 0) FROM notification")) id = Convert.ToInt64(last.ExecuteScalar(), CultureInfo.InvariantCulture);
        foreach (long user in users)
        {
            object?[] values = [++id, user, 0, 1, null, null, time, "", "xxx", "", "", "", data, null, status, null];
            if (hasTitleIcon) values = [.. values, titleIcon];
            using var command = Command(connection, transaction, $"INSERT INTO notification ({names}) VALUES ({places})", [.. values.Select((v, i) => ($"$p{i}", v))]);
            if (command.ExecuteNonQuery() != 1) throw new UserException(T("The notification could not be added."));
        }
    }

    /// <summary>
    /// Names of the columns that get a value: the first 16 in the order of the table, then "title_icon" when it exists. Only the meaning of these is known,
    /// so other columns must allow to stay empty.
    /// </summary>
    private static List<string> Layout(SqliteConnection connection, SqliteTransaction? transaction)
    {
        const string TitleIcon = "title_icon";
        var columns = new List<(string Name, bool Required)>();
        using (var command = Command(connection, transaction, "PRAGMA table_info(notification)"))
        using (var reader = command.ExecuteReader())
            while (reader.Read()) columns.Add((reader.GetString(1), reader.GetInt64(3) != 0 && reader.IsDBNull(4)));
        if (columns.Count == 0) throw new UserException(T("The file contains no notifications. Choose the notification2.db of a PS5."));
        bool hasTitleIcon = columns.RemoveAll(c => c.Name == TitleIcon) > 0;
        if (columns.Count < KnownColumns || columns[0].Name != "id" || columns[1].Name != "user_id")
            throw new UserException(T($"The firmware of this console stores notifications in an unknown way ({columns.Count} columns). Nothing was changed."));
        if (columns.Skip(KnownColumns).FirstOrDefault(c => c.Required).Name is { } unknown)
            throw new UserException(T($"The firmware of this console needs a value in the unknown column {unknown}. Nothing was changed."));
        return [.. columns.Take(KnownColumns).Select(c => c.Name), .. hasTitleIcon ? new[] { TitleIcon } : []];
    }

    private static (string Text, string Address) Describe(string json, string lookedUp)
    {
        try
        {
            var view = JsonNode.Parse(json)?["viewData"];
            var titles = TitlesOf(lookedUp);
            string text = string.Join(" ", new[] { TextOf(view?["message"], titles), TextOf(view?["subMessage"], titles) }.Where(t => !string.IsNullOrWhiteSpace(t)));
            return (text.Length > 0 ? text : T("(no text)"), (string?)(view?["actions"] as JsonArray)?.FirstOrDefault()?["parameters"]?["actionUrl"] ?? "");
        }
        catch (Exception ex) when (ex is JsonException or InvalidOperationException or ArgumentException) { return (T("(unknown format)"), ""); }
    }

    private static JsonArray? TitlesOf(string lookedUp)
    {
        try { return lookedUp.Length > 0 ? JsonNode.Parse(lookedUp)?["titleInfos"] as JsonArray : null; }
        catch (JsonException) { return null; }
    }

    /// <summary>"%titleByTitle%: version 01.041.000" has a place for the name of a game. The console keeps the names it has found next to the notification.</summary>
    private static string TextOf(JsonNode? message, JsonArray? titles)
    {
        string text = (string?)message?["body"] ?? "";
        if (message?["placeHolders"] is not JsonObject places) return text;
        foreach (var (name, place) in places)
        {
            string? id = (string?)(place?["npTitleIds"] as JsonArray)?.FirstOrDefault();
            string? title = id is null ? null : (string?)titles?.FirstOrDefault(t => ((string?)t?["titleKey"])?.Contains(id, StringComparison.Ordinal) == true)?["name"] ?? id.Split('_')[0];
            text = text.Replace($"%{name}%", title ?? (string?)place?["defaultValue"] ?? "", StringComparison.Ordinal);
        }
        return text;
    }

    private static string Quote(string name) => "\"" + name.Replace("\"", "\"\"", StringComparison.Ordinal) + "\"";

    private static SqliteCommand Command(SqliteConnection connection, SqliteTransaction? transaction, string sql, params (string Name, object? Value)[] values)
    {
        var command = connection.CreateCommand();
        command.Transaction = transaction;
        command.CommandText = sql;
        foreach (var (name, value) in values) command.Parameters.AddWithValue(name, value ?? DBNull.Value);
        return command;
    }
}
