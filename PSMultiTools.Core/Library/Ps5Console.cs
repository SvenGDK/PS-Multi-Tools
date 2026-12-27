using System.Text;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Formats;
using PSMultiTools.Core.Net;

namespace PSMultiTools.Core.Library;

/// <summary>A drive of the console with the folder for backups.</summary>
public sealed record Ps5Storage(string Name, string Root)
{
    public string Name { get => T(field); init; } = Name;

    /// <summary>All drives backups can be copied to, in the order of the menu.</summary>
    public static IReadOnlyList<Ps5Storage> All =>
    [
        new(Mark("Console storage"), "/data"), .. Enumerable.Range(0, 8).Select(i => new Ps5Storage(T($"USB drive {i}"), $"/mnt/usb{i}")),
        new(Mark("Extended storage 0"), "/mnt/ext0"), new(Mark("Extended storage 1"), "/mnt/ext1"),
    ];

    /// <summary>Where websrv looks for homebrew and backups.</summary>
    public string Folder => Root + "/homebrew";

    /// <summary>The drive a path is on, or null.</summary>
    public static Ps5Storage? Of(string path) => All.FirstOrDefault(s => path.StartsWith(s.Root + "/", StringComparison.Ordinal));
}

/// <summary>Finds the backups on a console and handles their folders. Every function gets an open connection.</summary>
public static class Ps5Console
{
    private const string DumpRunner = "dump_runner.elf";

    /// <summary>Connects with the port of the settings. Only when nothing answers there the other usual ports are tried, because that takes some seconds.</summary>
    public static async Task<ConsoleFtp> ConnectAsync(ConsoleAddress address, CancellationToken token)
    {
        try { return await ConsoleFtp.ConnectAsync(address, token).ConfigureAwait(false); }
        catch (UserException) { return await ConsoleFtp.ConnectToAnyAsync(address, token).ConfigureAwait(false); }
    }

    /// <summary>The folders that are searched: "homebrew" is used by websrv, "etaHEN/games" by etaHEN.</summary>
    public static IReadOnlyList<string> SearchFolders(LibrarySettings settings) =>
    [
        .. Ps5Storage.All.Where(s => s.Root switch
        {
            "/mnt/ext0" => settings.FtpScanExt0,
            "/mnt/ext1" => settings.FtpScanExt1,
            "/data" or "/mnt/usb0" or "/mnt/usb1" => true,
            _ => settings.FtpScanAllUsb,
        }).SelectMany(s => new[] { s.Folder, s.Root + "/etaHEN/games" }),
    ];

    /// <summary>
    /// Reads title, icon and state of all backups. Backgrounds and sounds are loaded later, when an entry is selected.
    /// </summary>
    public static async Task ScanAsync(ConsoleFtp ftp, LibrarySettings settings, ILibrarySink sink, Operation operation)
    {
        var address = new ConsoleAddress { Host = ftp.Host, FtpPort = ftp.Port };
        // The second value is false for folders inside a folder that is no backup itself.
        var folders = new List<(FtpEntry Folder, bool IsTop)>();
        foreach (string root in SearchFolders(settings))
        {
            operation.Begin(T($"Searching {root}"));
            // The answer to a missing folder differs between the servers, so its parent is asked first.
            if (await ftp.FindAsync(root, operation.Token).ConfigureAwait(false) is not { IsFolder: true }) continue;
            folders.AddRange((await ftp.ListAsync(root, operation.Token).ConfigureAwait(false)).Where(e => e.IsFolder).Select(e => (e, true)));
        }

        HashSet<string>? registered = null;
        for (int i = 0; i < folders.Count; i++)
        {
            var (folder, isTop) = folders[i];
            operation.Report(i, folders.Count, T($"Reading {folder.Name} ({i + 1} of {folders.Count})"));
            try
            {
                if (await ReadAsync(ftp, folder.Path, settings, address, operation.Token).ConfigureAwait(false) is not { } item)
                {
                    // A folder such as "games" can hold the backups.
                    if (isTop) folders.AddRange((await ftp.ListAsync(folder.Path, operation.Token).ConfigureAwait(false)).Where(e => e.IsFolder).Select(e => (e, false)));
                    continue;
                }
                registered ??= await NamesAsync(ftp, "/user/app", operation.Token).ConfigureAwait(false);
                if (item.Param is not null) item.IsInstalled = await IsInstalledAsync(ftp, registered, item.Id, operation.Token).ConfigureAwait(false);
                item.Describe();
                sink.Add(item);
            }
            catch (UserException ex)
            {
                // Without a connection everything else would fail as well.
                if (!await ftp.IsAliveAsync(operation.Token).ConfigureAwait(false)) throw;
                sink.Skip(folder.Path, ex.Message);
            }
        }
    }

    /// <summary>Reads one backup on the console. Null when the folder is none.</summary>
    public static async Task<Ps5Item?> ReadAsync(ConsoleFtp ftp, string folder, LibrarySettings settings, ConsoleAddress address, CancellationToken token)
    {
        var names = await NamesAsync(ftp, folder, token).ConfigureAwait(false);
        string name = RemotePath.NameOf(folder);
        string place = Ps5Storage.Of(folder) is { Root: not "/data" } storage ? RemotePath.NameOf(storage.Root).ToUpperInvariant() : Mark("Console");
        var item = new Ps5Item { Path = folder, Title = name, Source = Ps5Source.Console, Format = place, IsRemote = true, Content = names };
        string system = folder + "/sce_sys";
        var files = names.Contains("sce_sys") ? await NamesAsync(ftp, system, token).ConfigureAwait(false) : [];
        if (files.Contains("param.json") && await ftp.ReadAsync(system + "/param.json", token).ConfigureAwait(false) is { } param) item.Use(Ps5Scanner.Parse(param), name, Ps5Scanner.KindOf(name));
        else if (files.Contains("param.sfo") && await ftp.ReadAsync(system + "/param.sfo", token).ConfigureAwait(false) is { } sfo && SfoFile.TryParse(sfo) is { } values) item.Use(values, name);
        else if (names.Contains("homebrew.js"))
        {
            item.Group = Ps5Item.Homebrew;
            if (await ftp.ReadAsync(folder + "/homebrew.js", token).ConfigureAwait(false) is { } script) item.Title = Ps5Scanner.TitleOfScript(Encoding.UTF8.GetString(script)) ?? name;
        }
        else return null;

        if (names.Contains("contentids.json") && await ftp.ReadAsync(folder + "/contentids.json", token).ConfigureAwait(false) is { } ids)
            item.ContentIds = Ps5Scanner.ReadContentIds(Encoding.UTF8.GetString(ids));
        if (settings.FtpLoadIcons && Ps5Scanner.IconFiles.FirstOrDefault(files.Contains) is { } icon)
            item.Cover = Ps5Pictures.Icon(await ftp.ReadAsync($"{system}/{icon}", token).ConfigureAwait(false));
        if (settings.FtpLoadBackgrounds && Ps5Scanner.BackgroundFiles.FirstOrDefault(files.Contains) is { } picture)
            item.LoadBackground = Ps5Scanner.Once(t => FetchAsync(address, $"{item.Path}/sce_sys/{picture}", t));
        if (files.Contains("snd0.at9"))
        {
            string? kept = null;
            item.LoadSound = async t =>
            {
                if (!File.Exists(kept) && await FetchAsync(address, item.Path + "/sce_sys/snd0.at9", t).ConfigureAwait(false) is { } sound) kept = Ps5Scanner.KeepSound(sound);
                return kept;
            };
        }
        return item;
    }

    /// <summary>
    /// dump_runner.elf on the console: in the folder of the game, else in the homebrew folder of a drive. Null when it is nowhere.
    /// </summary>
    public static async Task<string?> FindDumpRunnerAsync(ConsoleFtp ftp, string game, CancellationToken token)
    {
        foreach (string folder in new[] { game }.Concat(Ps5Storage.All.Select(s => s.Folder)))
            if ((await NamesAsync(ftp, folder, token).ConfigureAwait(false)).Contains(DumpRunner)) return $"{folder}/{DumpRunner}";
        return null;
    }

    /// <summary>Number and size of all files of a folder.</summary>
    public static async Task<(int Files, long Size)> MeasureAsync(ConsoleFtp ftp, string folder, Operation operation)
    {
        var files = (await ftp.ListTreeAsync(folder, operation).ConfigureAwait(false)).Where(e => !e.IsFolder).ToList();
        return (files.Count, files.Sum(f => f.Size));
    }

    /// <summary>
    /// Moves a folder to another place on the console. Between two drives FTP cannot do that, so each file goes through a temporary file on the computer.
    /// The original is only deleted after the copy was compared by names and sizes. An incomplete copy is removed.
    /// </summary>
    public static async Task MoveAsync(ConsoleFtp ftp, string from, string to, Operation operation)
    {
        from = RemotePath.Clean(from);
        to = RemotePath.Clean(to);
        if (from == to || to.StartsWith(from + "/", StringComparison.Ordinal)) throw new UserException(T("Source and target are the same folder."));
        if (await ftp.ExistsAsync(to, operation.Token).ConfigureAwait(false)) throw new UserException(T($"{to} already exists."));
        // Within one drive only the name changes.
        if (Ps5Storage.Of(from)?.Root == Ps5Storage.Of(to)?.Root)
        {
            await ftp.CreateFolderAsync(RemotePath.FolderOf(to), operation.Token).ConfigureAwait(false);
            await ftp.RenameAsync(from, to, operation.Token).ConfigureAwait(false);
            return;
        }
        try { await CopyAsync(ftp, from, to, operation).ConfigureAwait(false); }
        catch (Exception ex)
        {
            // The folder did not exist before, so everything in it belongs to this copy.
            try { await ftp.DeleteFolderAsync(to, Operation.None).ConfigureAwait(false); }
            catch (UserException left)
            {
                AppLog.Error($"The incomplete copy {to} could not be removed", left);
                if (ex is UserException) throw new UserException(T($"{ex.Message} The original is still in {from}. An incomplete copy is left in {to}."), ex);
            }
            throw;
        }
        operation.Begin(T($"Deleting {from}"));
        await ftp.DeleteFolderAsync(from, operation).ConfigureAwait(false);
    }

    private static async Task CopyAsync(ConsoleFtp ftp, string from, string to, Operation operation)
    {
        var entries = await ftp.ListTreeAsync(from, operation).ConfigureAwait(false);
        var files = entries.Where(e => !e.IsFolder && !e.IsLink).ToList();
        long total = Math.Max(1, files.Sum(f => f.Size) * 2), done = 0;
        await ftp.CreateFolderAsync(to, operation.Token).ConfigureAwait(false);
        foreach (var folder in entries.Where(e => e.IsFolder)) await ftp.CreateFolderAsync(RemotePath.Combine(to, RemotePath.Relative(from, folder.Path)), operation.Token).ConfigureAwait(false);
        string temporary = Path.Combine(AppPaths.CacheFolder("Transfer"), Guid.NewGuid().ToString("N"));
        try
        {
            foreach (var file in files)
            {
                operation.Report(done, total);
                await ftp.DownloadFileAsync(file.Path, temporary, operation.Part((double)done / total, (double)(done + file.Size) / total)).ConfigureAwait(false);
                done += file.Size;
                await ftp.UploadFileAsync(temporary, RemotePath.Combine(to, RemotePath.Relative(from, file.Path)),
                    operation.Part((double)done / total, (double)(done + file.Size) / total)).ConfigureAwait(false);
                done += file.Size;
            }
        }
        finally { File.Delete(temporary); }

        operation.Begin(T("Comparing the copy"));
        var copied = (await ftp.ListTreeAsync(to, operation).ConfigureAwait(false)).Where(e => !e.IsFolder).ToDictionary(e => RemotePath.Relative(to, e.Path), e => e.Size, StringComparer.Ordinal);
        var wrong = files.Where(f => !copied.TryGetValue(RemotePath.Relative(from, f.Path), out long size) || size != f.Size).ToList();
        if (wrong.Count > 0) throw new UserException(T(wrong.Count, $"{wrong.Count} file of the copy is missing or has a different size: {wrong[0].Name}. The original in {from} was kept.", $"{wrong.Count} files of the copy are missing or have a different size, for example {wrong[0].Name}. The original in {from} was kept."));
    }

    private static async Task<bool> IsInstalledAsync(ConsoleFtp ftp, HashSet<string> registered, string titleId, CancellationToken token)
        => titleId.Length > 0 && registered.Contains(titleId) && (await NamesAsync(ftp, $"/user/app/{titleId}", token).ConfigureAwait(false)).Contains("mount.lnk")
            && (await NamesAsync(ftp, $"/system_ex/app/{titleId}/sce_sys", token).ConfigureAwait(false)).Contains("param.json");

    /// <summary>Names in a folder, empty when it does not exist or is not accessible.</summary>
    private static async Task<HashSet<string>> NamesAsync(ConsoleFtp ftp, string folder, CancellationToken token)
    {
        try { return new HashSet<string>((await ftp.ListAsync(folder, token).ConfigureAwait(false)).Select(e => e.Name), StringComparer.OrdinalIgnoreCase); }
        catch (UserException)
        {
            if (!await ftp.IsAliveAsync(token).ConfigureAwait(false)) throw;
            return new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        }
    }

    private static async Task<byte[]?> FetchAsync(ConsoleAddress address, string path, CancellationToken token)
    {
        await using var ftp = await ConsoleFtp.ConnectAsync(address, token).ConfigureAwait(false);
        return await ftp.ReadAsync(path, token).ConfigureAwait(false);
    }
}
