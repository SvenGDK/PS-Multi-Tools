using System.Globalization;
using System.Text;
using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using Microsoft.Data.Sqlite;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Net;

namespace PSMultiTools.Core.Ps5;

/// <summary>Which files the update blocker changes.</summary>
[Flags]
public enum BlockedFiles
{
    AppInfo = 1,
    App = 2,
    Param = 4,
    All = AppInfo | App | Param,
}

/// <summary>
/// Stops the PS5 from asking for updates of an app: the console gets a very high version number and an address that leads nowhere.
/// The values are in appinfo.db, app.db and the param.json of the app.
/// </summary>
public static partial class UpdateBlocker
{
    /// <summary>Backups are stored under the name of the tool.</summary>
    public const string ToolId = "ps5.app-database";

    public const string Version = "99.999.999";
    public const string Address = "http://127.0.0.2";
    public const string YouTubeId = "PPSA01650";
    public const string AppInfoPath = "/system_data/priv/mms/appinfo.db";
    public const string AppPath = "/system_data/priv/mms/app.db";
    private const string VersionKey = "CONTENT_VERSION", AddressKey = "VERSION_FILE_URI";
    private static readonly JsonSerializerOptions Compact = new() { Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping };

    /// <summary>Title IDs have four letters and five digits.</summary>
    public static bool IsTitleId(string text) => TitleId().IsMatch(text);

    /// <summary>The two places of the param.json of an app on the console.</summary>
    public static string[] ParamPaths(string titleId) => [$"/user/appmeta/{titleId}/param.json", $"/system_data/priv/appmeta/{titleId}/param.json"];

    /// <summary>
    /// Changes the files on the console. All files are downloaded and changed on the computer first, so nothing is uploaded when one of them cannot be changed.
    /// </summary>
    /// <returns>The original files.</returns>
    public static async Task<ConsoleBackup> BlockOnConsoleAsync(ConsoleFtp ftp, string titleId, BlockedFiles files, Operation operation)
    {
        var backup = ConsoleBackup.Create(ftp.Host, ToolId, T($"updates of {titleId} blocked"));
        ConsoleDatabase? appInfo = null, app = null;
        try
        {
            if (files.HasFlag(BlockedFiles.AppInfo))
            {
                appInfo = await ConsoleDatabase.DownloadAsync(ftp, AppInfoPath, backup, operation.Part(0, 0.2)).ConfigureAwait(false);
                appInfo.Change((c, t) => ChangeAppInfo(c, t, titleId, operation.Log));
            }
            if (files.HasFlag(BlockedFiles.App))
            {
                app = await ConsoleDatabase.DownloadAsync(ftp, AppPath, backup, operation.Part(0.2, 0.4)).ConfigureAwait(false);
                app.Change((c, t) => ChangeApp(c, t, titleId, operation.Log));
            }
            var texts = new List<(string Path, byte[] Data)>();
            if (files.HasFlag(BlockedFiles.Param))
            {
                foreach (string path in ParamPaths(titleId))
                {
                    if (await ftp.ReadAsync(path, operation.Token).ConfigureAwait(false) is not { } original) { operation.Log(T($"{path} does not exist and is left out.")); continue; }
                    backup.Add(path.StartsWith("/user/", StringComparison.Ordinal) ? "user/param.json" : "system_data/param.json", path, original);
                    texts.Add((path, ChangeParam(original)));
                }
                if (texts.Count == 0) throw new UserException(T($"The console has no param.json for {titleId}. Check the title ID."));
            }

            operation.Begin(T("Writing the files to the console"));
            foreach (var (path, data) in texts)
            {
                await ftp.WriteAsync(path, data, operation.Token).ConfigureAwait(false);
                operation.Log(T($"{path} was changed."));
            }
            if (appInfo is not null) await appInfo.UploadAsync(ftp, operation).ConfigureAwait(false);
            if (app is not null) await app.UploadAsync(ftp, operation).ConfigureAwait(false);
            return backup;
        }
        finally
        {
            appInfo?.Dispose();
            app?.Dispose();
        }
    }

    /// <summary>Changes the files in a folder on the computer. Missing files are left out. The originals are copied into a dated folder first.</summary>
    /// <returns>Folder with the original files.</returns>
    public static string BlockInFolder(string folder, string titleId, BlockedFiles files, Operation operation)
    {
        var found = new List<(string File, BlockedFiles Kind)>();
        foreach (var (name, kind) in new[] { ("appinfo.db", BlockedFiles.AppInfo), ("app.db", BlockedFiles.App), ("param.json", BlockedFiles.Param) })
        {
            if (!files.HasFlag(kind)) continue;
            string file = Path.Combine(folder, name);
            if (File.Exists(file)) found.Add((file, kind));
            else operation.Log(T($"{name} is not in the folder and is left out."));
        }
        if (found.Count == 0) throw new UserException(T($"There is no appinfo.db, app.db or param.json in {folder}."));

        string backup = FileNames.MakeUnique(Path.Combine(folder, "Backup " + DateTime.Now.ToString("yyyy-MM-dd HH-mm-ss", CultureInfo.InvariantCulture)));
        Folders.Create(backup);
        foreach (var (file, _) in found)
            foreach (string suffix in new[] { "", "-wal" })
                if (File.Exists(file + suffix)) File.Copy(file + suffix, Path.Combine(backup, Path.GetFileName(file) + suffix));
        operation.Log(T($"The original files are in {backup}."));

        foreach (var (file, kind) in found)
        {
            operation.Begin(T($"Changing {Path.GetFileName(file)}"));
            switch (kind)
            {
                case BlockedFiles.AppInfo: ConsoleDatabase.Change(file, (c, t) => ChangeAppInfo(c, t, titleId, operation.Log)); break;
                case BlockedFiles.App: ConsoleDatabase.Change(file, (c, t) => ChangeApp(c, t, titleId, operation.Log)); break;
                default: OutputFile.WriteAllBytes(file, ChangeParam(File.ReadAllBytes(file))); operation.Log(T("param.json was changed.")); break;
            }
        }
        return backup;
    }

    /// <summary>appinfo.db: one row per value. The title must be there already, otherwise the title ID is wrong.</summary>
    internal static void ChangeAppInfo(SqliteConnection connection, SqliteTransaction transaction, string titleId, Action<string> log)
    {
        foreach (var (key, value) in new[] { (VersionKey, Version), (AddressKey, Address) })
        {
            using var count = Command(connection, transaction, "SELECT COUNT(*), MAX(val) FROM tbl_appinfo WHERE titleId = $id AND key = $key", ("$id", titleId), ("$key", key));
            long rows;
            using (var reader = count.ExecuteReader())
            {
                reader.Read();
                rows = reader.GetInt64(0);
                if (rows > 0) log(reader.IsDBNull(1) ? T($"appinfo.db: {key} had no value.") : T($"appinfo.db: {key} was {reader.GetValue(1)}."));
            }
            if (rows == 0) throw new UserException(T($"appinfo.db has no {key} for {titleId}. Check the title ID and that the app is installed."));
            using var update = Command(connection, transaction, "UPDATE tbl_appinfo SET val = $value WHERE titleId = $id AND key = $key", ("$id", titleId), ("$key", key), ("$value", value));
            int changed = update.ExecuteNonQuery();
            if (changed != rows) throw new UserException(T($"appinfo.db: {changed} instead of {rows} rows would change. Nothing was written."));
            log(T(changed, $"appinfo.db: {key} is now {value} ({changed} row).", $"appinfo.db: {key} is now {value} ({changed} rows)."));
        }
    }

    /// <summary>app.db: the values are inside of a JSON text in one row.</summary>
    internal static void ChangeApp(SqliteConnection connection, SqliteTransaction transaction, string titleId, Action<string> log)
    {
        var rows = new List<(long Id, bool IsBlob, string Json)>();
        using (var select = Command(connection, transaction, "SELECT rowid, typeof(AppInfoJson), CAST(AppInfoJson AS TEXT) FROM tbl_contentinfo WHERE titleId = $id", ("$id", titleId)))
        using (var reader = select.ExecuteReader())
            while (reader.Read())
                if (!reader.IsDBNull(2)) rows.Add((reader.GetInt64(0), reader.GetString(1) == "blob", reader.GetString(2)));
        if (rows.Count == 0) throw new UserException(T($"app.db has no app information for {titleId}. Check the title ID and that the app is installed."));
        foreach (var (id, isBlob, json) in rows)
        {
            string changed = ChangeAppInfoJson(json);
            object value = isBlob ? Encoding.UTF8.GetBytes(changed) : changed;
            using var update = Command(connection, transaction, "UPDATE tbl_contentinfo SET AppInfoJson = $json WHERE rowid = $row", ("$row", id), ("$json", value));
            if (update.ExecuteNonQuery() != 1) throw new UserException(T("app.db could not be changed. Nothing was written."));
        }
        log(T(rows.Count, $"app.db: version {Version} and address {Address} were set ({rows.Count} row).", $"app.db: version {Version} and address {Address} were set ({rows.Count} rows)."));
    }

    /// <summary>
    /// Two layouts exist: a flat object with the keys, or a "field_list" with one object per value, sorted by key, where "size" is the length of the text.
    /// </summary>
    internal static string ChangeAppInfoJson(string json)
    {
        try { return ChangeFields(json); }
        catch (Exception ex) when (ex is InvalidOperationException or ArgumentException) { throw new UserException(T("The app information in app.db has an unknown format."), ex); }
    }

    private static string ChangeFields(string json)
    {
        if (Parse(json, "app.db") is not JsonObject root) throw new UserException(T("The app information in app.db has an unknown format."));
        if (root["field_list"] is not JsonArray fields)
        {
            root[VersionKey] = Version;
            root[AddressKey] = Address;
            return root.ToJsonString(Compact);
        }
        foreach (var (key, value) in new[] { (VersionKey, Version), (AddressKey, Address) })
        {
            var field = fields.OfType<JsonObject>().FirstOrDefault(f => (string?)f["key"] == key);
            if (field is null)
            {
                field = new JsonObject { ["data"] = value, ["key"] = key, ["size"] = value.Length, ["type"] = 2 };
                int index = 0;
                while (index < fields.Count && string.CompareOrdinal((string?)fields[index]?["key"], key) < 0) index++;
                fields.Insert(index, field);
                continue;
            }
            field["data"] = value;
            field["size"] = value.Length;
            field["type"] = 2;
        }
        return root.ToJsonString(Compact);
    }

    /// <summary>param.json: only the two values change, everything else stays, also fields this program does not know.</summary>
    internal static byte[] ChangeParam(ReadOnlySpan<byte> data)
    {
        if (data.StartsWith((ReadOnlySpan<byte>)[0xEF, 0xBB, 0xBF])) data = data[3..];
        string text = Encoding.UTF8.GetString(data).TrimEnd('\0');
        if (Parse(text, "param.json") is not JsonObject root) throw new UserException(T("param.json has an unknown format."));
        root["contentVersion"] = Version;
        root["versionFileUri"] = Address;
        int lineEnd = text.IndexOf('\n');
        if (lineEnd < 0) return Encoding.UTF8.GetBytes(root.ToJsonString(Compact));
        // The indentation of the first member shows the style of the file.
        int indent = 0;
        while (lineEnd + 1 + indent < text.Length && text[lineEnd + 1 + indent] is ' ' or '\t') indent++;
        var style = new JsonSerializerOptions(Compact)
        {
            WriteIndented = true,
            IndentCharacter = indent > 0 && text[lineEnd + 1] == '\t' ? '\t' : ' ',
            IndentSize = Math.Clamp(indent, 1, 8),
            NewLine = lineEnd > 0 && text[lineEnd - 1] == '\r' ? "\r\n" : "\n",
        };
        return Encoding.UTF8.GetBytes(root.ToJsonString(style) + (text.EndsWith('\n') ? style.NewLine : ""));
    }

    private static JsonNode? Parse(string text, string name)
    {
        try { return JsonNode.Parse(text, null, new JsonDocumentOptions { AllowTrailingCommas = true, CommentHandling = JsonCommentHandling.Skip }); }
        catch (Exception ex) when (ex is JsonException or ArgumentException) { throw new UserException(Sentences(T($"The data in {name} cannot be read."), UserException.PlaceOf(ex)), ex); }
    }

    private static SqliteCommand Command(SqliteConnection connection, SqliteTransaction transaction, string sql, params (string Name, object Value)[] values)
    {
        var command = connection.CreateCommand();
        command.Transaction = transaction;
        command.CommandText = sql;
        foreach (var (name, value) in values) command.Parameters.AddWithValue(name, value);
        return command;
    }

    [GeneratedRegex("^[A-Z]{4}[0-9]{5}$")]
    private static partial Regex TitleId();
}
