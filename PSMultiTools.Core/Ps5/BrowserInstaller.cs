using System.Text;
using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.Json.Nodes;
using Microsoft.Data.Sqlite;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Net;

namespace PSMultiTools.Core.Ps5;

/// <summary>
/// Puts the web browser of the PS5 on its home screen. Either as a system app in /system_ex, when the FTP server can make this folder writable,
/// or as an entry in app.db. The files of the app come from an earlier version of PS Multi Tools.
/// </summary>
public static class BrowserInstaller
{
    public const string ToolId = "ps5.browser-app";

    /// <summary>Start page of the entry in app.db.</summary>
    public const string StartPage = "https://cthugha.exploit.menu/";

    /// <summary>Folder below Tools with the system app, and its files.</summary>
    public const string SystemId = "NPXS40169";
    public static readonly string[] SystemFiles =
    [
        "license.txt", "manifest.json", "appdb/NPXS40169/icon0.png", "appdb/NPXS40169/ignore_devkit.dat", "appdb/NPXS40169/ignore_testkit.dat", "appdb/NPXS40169/param.json",
    ];

    /// <summary>Folder below Tools with the picture and data of the entry in app.db.</summary>
    public const string AppId = "NPXS20102";
    public static readonly string[] AppFiles = ["icon0.png", "param.json"];

    private const string Title = "Internet browser", Concept = "cid:local:NPXS20102", ContentId = "IV9999-NPXS20102_00-XXXXXXXXXXXXXXXX", Hub = "pshome:gamehub?titleId=NPXS20102";
    private const string AppFolder = "/system_ex/app/NPXS20102", Settings = "pssettings:play?mode=settings&function=update", Icon = "/user/data/apps/NPXS20102/icon0.png?ts=315532800";
    private const string OldDate = "1994-12-03 00:00:00.110", PromoteDate = "2022-06-15 09:58:16.693", IconDate = "2022-10-12 13:16:03.571";
    private static readonly JsonSerializerOptions Relaxed = new() { Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping, WriteIndented = true };

    /// <summary>First file that is missing in a folder, or null.</summary>
    public static string? MissingFile(string folder, IEnumerable<string> files) => files.Select(f => Path.Combine([folder, .. f.Split('/')])).FirstOrDefault(f => !File.Exists(f));

    /// <summary>Asks the FTP server to make /system_ex writable. ftpsrv and FTPS5 know the command.</summary>
    public static async Task<bool> MakeSystemWritableAsync(ConsoleFtp ftp, Operation operation)
    {
        var (accepted, answer) = await ftp.TryCommandAsync("MTRW", operation.Token).ConfigureAwait(false);
        operation.Log(accepted ? T("/system_ex is writable.") : T($"/system_ex cannot be made writable: {answer}"));
        return accepted;
    }

    /// <summary>Copies the system app. <see cref="MakeSystemWritableAsync"/> has to be called first.</summary>
    public static async Task InstallToSystemAsync(ConsoleFtp ftp, string folder, string? startPage, Operation operation)
    {
        Require(folder, SystemFiles);
        string target = $"/system_ex/rnps/apps/{SystemId}";
        for (int i = 0; i < SystemFiles.Length; i++)
        {
            string file = SystemFiles[i];
            operation.Report(i, SystemFiles.Length, T($"Uploading {Path.GetFileName(file)}"));
            byte[] data = await File.ReadAllBytesAsync(Path.Combine([folder, .. file.Split('/')]), operation.Token).ConfigureAwait(false);
            if (startPage is { Length: > 0 } && file.EndsWith("param.json", StringComparison.Ordinal)) data = WithStartPage(data, startPage);
            await ftp.WriteAsync($"{target}/{file}", data, operation.Token).ConfigureAwait(false);
            operation.Log($"{target}/{file}");
        }
        operation.Report(1, 1);
    }

    /// <summary>Adds the entry to app.db for all users and copies the picture. Returns the backup of app.db.</summary>
    public static async Task<ConsoleBackup> InstallToDatabaseAsync(ConsoleFtp ftp, string folder, string? startPage, Operation operation)
    {
        Require(folder, AppFiles);
        var backup = ConsoleBackup.Create(ftp.Host, ToolId, T("web browser added"));
        using var database = await ConsoleDatabase.DownloadAsync(ftp, UpdateBlocker.AppPath, backup, operation).ConfigureAwait(false);
        database.Change((c, t) => AddRows(c, t, startPage is { Length: > 0 } ? startPage : StartPage, operation.Log));
        // The picture goes first: an entry without picture would show an empty tile.
        foreach (string file in AppFiles)
        {
            byte[] data = await File.ReadAllBytesAsync(Path.Combine(folder, file), operation.Token).ConfigureAwait(false);
            await ftp.WriteAsync($"/data/apps/{AppId}/{file}", data, operation.Token).ConfigureAwait(false);
            operation.Log($"/data/apps/{AppId}/{file}");
        }
        await database.UploadAsync(ftp, operation).ConfigureAwait(false);
        return backup;
    }

    /// <summary>
    /// Adds the rows of the browser. Only the meaning of the rows of two firmware generations is known, so the number of columns has to match.
    /// </summary>
    internal static void AddRows(SqliteConnection connection, SqliteTransaction transaction, string startPage, Action<string> log)
    {
        var tables = new List<string>();
        using (var command = connection.CreateCommand())
        {
            command.Transaction = transaction;
            command.CommandText = "SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name";
            using var reader = command.ExecuteReader();
            while (reader.Read()) tables.Add(reader.GetString(0));
        }
        string[] icons = [.. tables.Where(t => t.StartsWith("tbl_iconinfo", StringComparison.Ordinal))], concepts = [.. tables.Where(t => t.StartsWith("tbl_concepticoninfo", StringComparison.Ordinal))];
        if (!tables.Contains("tbl_contentinfo") || !tables.Contains("tbl_conceptmetadata") || icons.Length == 0) throw new UserException(T("app.db has an unknown layout. Nothing was changed."));

        Insert("tbl_contentinfo", ContentRow(startPage));
        Insert("tbl_conceptmetadata", ConceptRow());
        foreach (string table in icons) Insert(table, IconRow(false), IconRow(true));
        foreach (string table in concepts) Insert(table, ConceptIconRow(false), ConceptIconRow(true));
        // Only the browser itself is noted. The order of the home screen and the entries of other titles stay as they are.
        foreach (string table in tables.Where(t => t.StartsWith("tbl_info", StringComparison.Ordinal))) Insert(table, [$"nsx_content_flag_{AppId}", """{"deleted":false,"pushed":true}"""]);
        log(T(icons.Length, $"app.db: the browser was added for {icons.Length} user.", $"app.db: the browser was added for {icons.Length} users."));

        void Insert(string table, params object?[][] layouts)
        {
            string quoted = "\"" + table.Replace("\"", "\"\"", StringComparison.Ordinal) + "\"";
            int columns = 0;
            using (var info = connection.CreateCommand())
            {
                info.Transaction = transaction;
                info.CommandText = $"PRAGMA table_info({quoted})";
                using var reader = info.ExecuteReader();
                while (reader.Read()) columns++;
            }
            if (layouts.FirstOrDefault(l => l.Length == columns) is not { } row)
            {
                string expected = AnyOf(layouts.Select(l => $"{l.Length}"));
                throw new UserException(T($"The firmware of this console uses a different layout of app.db: {table} has {columns} columns instead of {expected}. Nothing was changed."));
            }
            using var insert = connection.CreateCommand();
            insert.Transaction = transaction;
            insert.CommandText = $"INSERT OR REPLACE INTO {quoted} VALUES ({string.Join(", ", row.Select((_, i) => $"$p{i}"))})";
            for (int i = 0; i < row.Length; i++) insert.Parameters.AddWithValue($"$p{i}", row[i] ?? DBNull.Value);
            if (insert.ExecuteNonQuery() != 1) throw new UserException(T($"The browser could not be added to {table}. Nothing was changed."));
        }
    }

    private static void Require(string folder, string[] files)
    {
        if (MissingFile(folder, files) is { } missing)
            throw new UserException(T($"The file {missing} is missing. Copy the folder {Path.GetFileName(folder)} from the Tools folder of PS Multi Tools 16 to {Path.GetDirectoryName(folder)}."));
    }

    private static byte[] WithStartPage(byte[] param, string startPage)
    {
        try
        {
            var root = (JsonObject)JsonNode.Parse(param)!;
            root["deeplinkUri"] = startPage;
            return Encoding.UTF8.GetBytes(root.ToJsonString(Relaxed));
        }
        catch (Exception ex) when (ex is JsonException or InvalidCastException or ArgumentException) { throw new UserException(T("The param.json of the browser has an unknown format."), ex); }
    }

    private static IEnumerable<object?> Empty(int count) => Enumerable.Repeat<object?>(null, count);

    /// <summary>58 values.</summary>
    private static object?[] ContentRow(string startPage) =>
    [
        AppId, ContentId, Title, AppFolder, OldDate, 0, 2, null, 100, 0, 22, 146, 0, null, 0, 0, PromoteDate, OldDate, "game", .. Empty(8), 0, 0, "2022-10-03 09:08:36.703", 0, 1, 67108864, null, 0, 0, 0,
        Concept, startPage, Hub, 0, 0, null, Icon, null, null, 0, null, 0, 196611, null, null, 4, 0, 0, null, 0, AppInformation(),
    ];

    /// <summary>32 values.</summary>
    private static object?[] ConceptRow() => [Concept, AppId, Title, AppFolder + "/sce_sys", "2022-06-15 10:00:35.132", 847, 5, 0, 0, 146, 0, 1, 1, 2, 66049, Settings, Hub, Icon, .. Empty(14)];

    /// <summary>72 values before firmware 4.00, 77 since then.</summary>
    private static object?[] IconRow(bool isNew) =>
    [
        AppId, Title, .. isNew ? new object?[] { Concept, 0 } : [], IconDate, 847, .. Empty(4), OldDate, OldDate, .. isNew ? new object?[] { 2 } : [], 146, 1, 0, 0, Settings, Hub, 0, 0, 0, 0, 0, 4295163907L, ContentId, .. Empty(isNew ? 51 : 49),
    ];

    /// <summary>53 values before firmware 4.00, 54 since then.</summary>
    private static object?[] ConceptIconRow(bool isNew) =>
    [
        Concept, 1, 0, Title, IconDate, 847, null, null, 0, null, OldDate, AppId, Title, 0, null, IconDate, 2194, 1, 1, 0, 0, 1, 0, null, PromoteDate, OldDate, 0, Settings, Hub, AppFolder, Icon,
        null, null, 1, 0, .. Empty(4), 0, .. isNew ? new object?[] { 0 } : [], "0", .. Empty(12),
    ];

    /// <summary>
    /// The column AppInfoJson: one object per value, sorted by key. Numbers have type 0 and size 8, texts type 2 and their length.
    /// </summary>
    private static string AppInformation()
    {
        (string Key, object Value)[] values =
        [
            ("#_access_index", 22L), ("#_contents_status", 0L), ("#_install_time", OldDate), ("#_last_access_time", "2022-06-15 10:00:35.132"), ("#_mtime", "2022-10-03 09:08:36.703"), ("#_promote_time", PromoteDate),
            ("#_size", 0L), ("#exit_type", 0L), ("APP_TYPE", 0L), ("ATTRIBUTE", 0L), ("ATTRIBUTE2", 0L), ("ATTRIBUTE3", 0L), ("ATTRIBUTE_EXE", 0L), ("ATTRIBUTE_INTERNAL", 0L), ("CATEGORY_TYPE", 67108864L),
            ("CONTENT_BADGE_TYPE", 0L), ("CONTENT_ID", ContentId), ("DISPLAYLOCATION", 146L), ("DISP_LOCATION_1", 0L), ("DISP_LOCATION_2", 0L), ("DOWNLOAD_DATA_SIZE", 0L), ("HUBAPP_URI", Hub), ("MASS_SIZE", 0L),
            ("METADATA_ID", "prior:shellapp"), ("NOTICE_SCREEN_VERSION", 0L), ("PARENTAL_LEVEL", 0L), ("PUBTOOL_VERSION", 0L), ("SERVICE_LAUNCH_BUTTON_KEY_CODE", 0L), ("TITLE", Title), ("TITLE_01", Title), ("TITLE_ID", AppId),
            ("USER_DEFINED_PARAM_1", 0L), ("USER_DEFINED_PARAM_2", 0L), ("USER_DEFINED_PARAM_3", 0L), ("USER_DEFINED_PARAM_4", 0L), ("_app_format_type", 1L), ("_contents_ext_type", 0L), ("_contents_location", 2L),
            ("_current_slot", 0L), ("_disable_live_detail", 0L), ("_external_hdd_app_status", 0L), ("_hdd_location", 0L), ("_install_status", 0L), ("_install_sub_status", 1L), ("_install_version", 289074801081843713L),
            ("_local_concept_id", Concept), ("_m2_device_id", 0L), ("_metadata_path", AppFolder + "/sce_sys"), ("_not_install_sub_status", 0L), ("_org_path", AppFolder), ("_path_changeinfo_info", 0L),
            ("_path_icon0_info", -8070450532247928832L), ("_path_icon0_info_time_stamp", 315532800L), ("_path_info", 0L), ("_path_info_2", 0L), ("_path_pic0_info", 0L), ("_path_pic0_info_time_stamp", 0L), ("_path_pic1_info", 0L),
            ("_path_pic1_info_time_stamp", 0L), ("_path_promotion0_info", 0L), ("_primary_title_sort", 196611L), ("_ps_platform", 0L), ("_size_other_hdd", 0L), ("_sort_priority", 6L), ("_uninstallable", 0L),
            ("_view_category", 0L), ("sync_index", 195L),
        ];
        var fields = new JsonArray([.. values.Select(v => new JsonObject
        {
            ["data"] = v.Value is long number ? number : (string)v.Value,
            ["key"] = v.Key,
            ["size"] = v.Value is string text ? text.Length : 8,
            ["type"] = v.Value is string ? 2 : 0,
        })]);
        var root = new JsonObject { ["field_list"] = fields, ["mimeType"] = 0, ["mimeTypeFormatVersion"] = 0, ["parserId"] = 0, ["promoterFormatVersion"] = 0 };
        return root.ToJsonString(new JsonSerializerOptions { Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping });
    }
}
