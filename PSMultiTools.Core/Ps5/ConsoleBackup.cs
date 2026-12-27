using System.Globalization;
using System.Text.Json;
using System.Text.Json.Serialization;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Net;

namespace PSMultiTools.Core.Ps5;

/// <summary>One saved file of a console.</summary>
public sealed class BackupFile
{
    /// <summary>Path below the backup folder with "/".</summary>
    public required string Name { get; init; }

    public required string RemotePath { get; init; }

    /// <summary>Databases are checked and merged with their journal before they go back.</summary>
    public bool IsDatabase { get; init; }
}

/// <summary>
/// Original files of a console, saved in a dated folder before a tool changes them. The folders are kept until the user deletes them.
/// </summary>
public sealed class ConsoleBackup
{
    private const string ListName = "backup.json";

    [JsonIgnore]
    public string Folder { get; private set; } = "";

    public string Host { get; init; } = "";

    /// <summary>The tool that made the backup, for example "ps5.notifications".</summary>
    public string Tool { get; init; } = "";

    /// <summary>What the tool was about to do.</summary>
    public string Reason { get; init; } = "";

    public DateTime Date { get; init; }

    public List<BackupFile> Files { get; init; } = [];

    [JsonIgnore]
    public string Title => $"{Date.ToString("g", CultureInfo.CurrentCulture)}, {Reason}";

    /// <summary>Folder with all backups.</summary>
    public static string Root => Path.Combine(AppPaths.UserData, "Backups");

    /// <summary>Creates a new, empty backup.</summary>
    public static ConsoleBackup Create(string host, string tool, string reason)
    {
        var now = DateTime.Now;
        string folder = FileNames.MakeUnique(Path.Combine(Root, "PS5 " + FileNames.Clean(host, "console"), now.ToString("yyyy-MM-dd HH-mm-ss", CultureInfo.InvariantCulture)));
        Folders.Create(folder);
        return new ConsoleBackup { Folder = folder, Host = host, Tool = tool, Reason = reason, Date = now };
    }

    /// <summary>All backups of a tool, newest first.</summary>
    public static IReadOnlyList<ConsoleBackup> List(string tool)
    {
        var found = new List<ConsoleBackup>();
        if (!Directory.Exists(Root)) return found;
        foreach (string file in FolderTree.Paths(Root, ListName))
        {
            try
            {
                if (JsonSerializer.Deserialize(File.ReadAllBytes(file), BackupJson.Default.ConsoleBackup) is not { } backup || backup.Tool != tool || backup.Files.Count == 0) continue;
                backup.Folder = Path.GetDirectoryName(file)!;
                found.Add(backup);
            }
            catch (Exception ex) when (ex is JsonException or IOException or UnauthorizedAccessException) { AppLog.Error($"{file} could not be read", ex); }
        }
        return [.. found.OrderByDescending(b => b.Date)];
    }

    /// <summary>Path of a saved file on the computer.</summary>
    public string PathOf(string name) => FileNames.CombineInside(Folder, name);

    /// <summary>Saves a small file, for example a param.json.</summary>
    public void Add(string name, string remotePath, ReadOnlySpan<byte> data)
    {
        OutputFile.WriteAllBytes(PathOf(name), data);
        Register(name, remotePath, isDatabase: false);
    }

    /// <summary>Notes a file that is in the folder already.</summary>
    public void Register(string name, string remotePath, bool isDatabase)
    {
        Files.RemoveAll(f => f.Name == name);
        Files.Add(new BackupFile { Name = name, RemotePath = remotePath, IsDatabase = isDatabase });
        OutputFile.WriteAllBytes(Path.Combine(Folder, ListName), JsonSerializer.SerializeToUtf8Bytes(this, BackupJson.Default.ConsoleBackup));
    }

    /// <summary>Writes all files back to the console.</summary>
    public async Task RestoreAsync(ConsoleFtp ftp, Operation operation)
    {
        foreach (var file in Files.Where(f => !File.Exists(PathOf(f.Name)))) throw new UserException(T($"The backup is incomplete: {PathOf(file.Name)} is missing."));
        foreach (var file in Files)
        {
            operation.ThrowIfCancelled();
            if (file.IsDatabase)
            {
                using var database = ConsoleDatabase.FromBackup(this, file);
                await database.UploadAsync(ftp, operation).ConfigureAwait(false);
                continue;
            }
            operation.Begin(T($"Writing {file.RemotePath}"));
            await ftp.WriteAsync(file.RemotePath, await File.ReadAllBytesAsync(PathOf(file.Name), operation.Token).ConfigureAwait(false), operation.Token).ConfigureAwait(false);
            operation.Log(T($"{file.RemotePath} was restored."));
        }
    }
}

[JsonSourceGenerationOptions(WriteIndented = true, PropertyNamingPolicy = JsonKnownNamingPolicy.CamelCase)]
[JsonSerializable(typeof(ConsoleBackup))]
internal sealed partial class BackupJson : JsonSerializerContext;
