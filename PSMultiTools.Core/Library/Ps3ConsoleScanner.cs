using System.Text.RegularExpressions;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Discs;
using PSMultiTools.Core.Formats;
using PSMultiTools.Core.Net;
using PSMultiTools.Core.Ps3;

namespace PSMultiTools.Core.Library;

/// <summary>
/// Finds the backups a PS3 can start: on its hard disk, on USB drives and in the folders of the ps3netsrv servers that webMAN MOD is connected with.
/// </summary>
/// <param name="address">Address and FTP login of the console.</param>
/// <param name="webPort">Port of webMAN MOD.</param>
public sealed partial class Ps3ConsoleScanner(ConsoleAddress address, int webPort = 80)
{
    /// <summary>Here webMAN MOD keeps parameters and pictures of the disc images it has scanned.</summary>
    private const string ScanFolder = "/dev_hdd0/tmp/wmtmp";

    /// <summary>What is loaded of an image when only its start can be read.</summary>
    private const int ImageStart = 48 << 20;

    private enum Content { DiscFolders, InstalledGames, Images, Packages }

    /// <summary>Folders that webMAN MOD searches. The names are the same on all drives and servers.</summary>
    private static readonly (string Name, Content Content, ConsoleId Platform)[] Folders =
    [
        ("PS3ISO", Content.Images, ConsoleId.PS3), ("PS2ISO", Content.Images, ConsoleId.PS2), ("PSXISO", Content.Images, ConsoleId.PS1), ("PSPISO", Content.Images, ConsoleId.PSP),
        ("GAMES", Content.DiscFolders, ConsoleId.PS3), ("GAMEZ", Content.DiscFolders, ConsoleId.PS3), ("GAMEI", Content.InstalledGames, ConsoleId.PS3),
        ("PKG", Content.Packages, ConsoleId.PS3), ("packages", Content.Packages, ConsoleId.PS3),
    ];

    private IReadOnlyDictionary<string, WebManGame> games = new Dictionary<string, WebManGame>();
    private IReadOnlyDictionary<string, RemoteFile> scanFiles = new Dictionary<string, RemoteFile>();

    /// <summary>Reads everything. Servers that do not answer are reported as skipped.</summary>
    public async Task ScanAsync(ILibrarySink sink, Operation operation)
    {
        var token = operation.Token;
        operation.Begin(T($"Connecting to {address.Host}"));
        var remote = new Ps3Remote(address, webPort);
        await using var console = await remote.OpenAsync(token).ConfigureAwait(false);
        using var web = new WebManClient(address.Host, webPort);
        IReadOnlyList<WebManServer> servers = [];
        if (await web.IsReachableAsync(token).ConfigureAwait(false))
        {
            operation.Begin(T("Reading the game list from webMAN MOD"));
            games = await web.ReadGamesAsync(token).ConfigureAwait(false);
            servers = await web.ListServersAsync(token).ConfigureAwait(false);
        }
        else sink.Skip(address.Host, T("webMAN MOD does not answer. Network folders and commands are not available."));

        var root = new RemoteFile("", "", "", IsFolder: true, 0);
        var drives = await ListOrEmptyAsync(console, root with { Path = "/", WebPath = "/" }, token).ConfigureAwait(false);
        var found = drives.Where(d => DriveName().IsMatch(d.Name)).OrderBy(d => d.Name != "dev_hdd0").ThenBy(d => d.Name, StringComparer.Ordinal).ToList();
        if (found.Count == 0) found.Add(new RemoteFile("dev_hdd0", "/dev_hdd0", "/dev_hdd0", IsFolder: true, 0));
        scanFiles = await ReadScanFolderAsync(console, token).ConfigureAwait(false);

        double steps = found.Count + servers.Count;
        for (int i = 0; i < found.Count; i++) await ScanPlaceAsync(console, remote, found[i], sink, operation.Part(i / steps, (i + 1) / steps)).ConfigureAwait(false);
        for (int i = 0; i < servers.Count; i++)
        {
            var place = new Ps3Remote(address, webPort, servers[i]);
            operation.Begin(T($"Connecting to {servers[i].Host}"));
            await using var source = await place.OpenAsync(token).ConfigureAwait(false);
            await ScanPlaceAsync(source, place, new RemoteFile(servers[i].Name, "/" + servers[i].Name, "/" + servers[i].Name, IsFolder: true, 0), sink,
                operation.Part((found.Count + i) / steps, (found.Count + i + 1) / steps)).ConfigureAwait(false);
        }
    }

    /// <summary>Searches one drive or server.</summary>
    private async Task ScanPlaceAsync(RemoteSource source, Ps3Remote remote, RemoteFile place, ILibrarySink sink, Operation operation)
    {
        var token = operation.Token;
        operation.Begin(T($"Searching {place.Path}"));
        IReadOnlyList<RemoteFile>? content;
        try { content = await source.ListAsync(place, token).ConfigureAwait(false); }
        catch (UserException ex) { sink.Skip(place.Path, ex.Message); return; }
        if (content is null) { sink.Skip(place.Path, T("The network server does not answer.")); return; }

        var candidates = new List<(RemoteFile File, Content Content, ConsoleId Platform)>();
        foreach (var (name, type, platform) in Folders)
        {
            var folders = content.Where(f => f.IsFolder && f.Name.Equals(name, StringComparison.OrdinalIgnoreCase)).ToList();
            // Folders that a server adds with an INI file are not in its list, but they can be opened.
            if (folders.Count == 0 && remote.Server is not null) folders.Add(place.Child(name) with { IsFolder = true });
            foreach (var folder in folders) await CollectAsync(source, folder, type, platform, candidates, sink, token).ConfigureAwait(false);
        }
        if (place.Name == "dev_hdd0")
        {
            if (content.FirstOrDefault(f => f is { IsFolder: true, Name: "game" }) is { } installed)
                await CollectAsync(source, installed, Content.InstalledGames, ConsoleId.PS3, candidates, sink, token).ConfigureAwait(false);
        }
        else if (remote.Server is null)
            candidates.AddRange(content.Where(f => !f.IsFolder && FileNames.HasExtension(f.Name, ".pkg")).Select(f => (f, Content.Packages, ConsoleId.PS3)));

        for (int i = 0; i < candidates.Count; i++)
        {
            var (file, type, platform) = candidates[i];
            operation.Report(i, candidates.Count, T($"{place.Path}: {file.Name} ({i + 1} of {candidates.Count})"));
            try { if (await ReadAsync(source, remote, file, type, platform, token).ConfigureAwait(false) is { } item) sink.Add(item); }
            catch (Exception ex) when (ex is UserException or InvalidDataException or EndOfStreamException) { sink.Skip(file.Path, UserException.Describe(ex)); }
        }
    }

    /// <summary>Lists a folder with backups. Games can be sorted into subfolders.</summary>
    private static async Task CollectAsync(RemoteSource source, RemoteFile folder, Content type, ConsoleId platform, List<(RemoteFile, Content, ConsoleId)> found,
        ILibrarySink sink, CancellationToken token, int depth = 0)
    {
        IReadOnlyList<RemoteFile> entries;
        try { entries = await source.ListAsync(folder, token).ConfigureAwait(false) ?? []; }
        catch (UserException ex) { if (depth == 0) sink.Skip(folder.Path, ex.Message); return; }
        if (type is Content.DiscFolders or Content.InstalledGames)
        {
            found.AddRange(entries.Where(e => e.IsFolder && e.Name[0] is not ('.' or '$')).Select(e => (e, type, platform)));
            return;
        }
        foreach (var file in entries.Where(e => !e.IsFolder && (type == Content.Packages ? FileNames.HasExtension(e.Name, ".pkg") : IsImage(e.Name, entries))))
            found.Add((file, type, platform));
        if (depth < 2)
            foreach (var subfolder in entries.Where(e => e.IsFolder && e.Name[0] is not ('.' or '$')))
                await CollectAsync(source, subfolder, type, platform, found, sink, token, depth + 1).ConfigureAwait(false);
    }

    /// <summary>The same files as in the lists of webMAN MOD. Sheets, later parts and the music tracks of a CD belong to another file.</summary>
    internal static bool IsImage(string name, IReadOnlyList<RemoteFile> folder)
    {
        if (name.EndsWith(".bin.enc", StringComparison.OrdinalIgnoreCase) || name.EndsWith(".iso.0", StringComparison.OrdinalIgnoreCase)) return true;
        if (!FileNames.HasExtension(name, ".iso", ".bin", ".img", ".mdf", ".cso") || name.Contains(".EBOOT.", StringComparison.OrdinalIgnoreCase)) return false;
        return LaterTrack().Match(name) is not { Success: true } track
            || !folder.Any(f => FirstTrack().Match(f.Name) is { Success: true } first && first.Groups[1].Value == track.Groups[1].Value);
    }

    private async Task<Ps3LibraryItem?> ReadAsync(RemoteSource source, Ps3Remote remote, RemoteFile file, Content type, ConsoleId platform, CancellationToken token) => type switch
    {
        Content.DiscFolders => await ReadFolderAsync(source, remote, file, "PS3_GAME/", Ps3BackupKind.Folder, T("PS3 game folder"), token).ConfigureAwait(false),
        Content.InstalledGames => await ReadFolderAsync(source, remote, file, "", Ps3BackupKind.Installed, T("Installed PS3 game"), token).ConfigureAwait(false),
        Content.Packages => ReadPackage(remote, file),
        _ => await ReadImageAsync(source, remote, file, platform, token).ConfigureAwait(false),
    };

    private async Task<Ps3LibraryItem?> ReadFolderAsync(RemoteSource source, Ps3Remote remote, RemoteFile folder, string content, Ps3BackupKind kind, string typeName,
        CancellationToken token)
    {
        if (await source.ReadAsync(folder.Child(content + "PARAM.SFO"), 1 << 20, token).ConfigureAwait(false) is not { } data || SfoFile.TryParse(data) is not { } sfo) return null;
        // Game data belongs to another game.
        if (kind == Ps3BackupKind.Installed && sfo.Text("CATEGORY") is "GD" or "SD" or "MS") return null;
        var item = Create(remote, folder, kind, ConsoleId.PS3, "Folder");
        item.Cover = await source.ReadAsync(folder.Child(content + "ICON0.PNG"), Ps3Details.MaxPicture, token).ConfigureAwait(false);
        item.LoadBackground = t => remote.ReadAsync(folder.Child(content + "PIC1.PNG"), Ps3Details.MaxPicture, t);
        item.LoadDetails = async (_, t) =>
        {
            await using var connection = await remote.OpenAsync(t).ConfigureAwait(false);
            var files = await connection.ListAsync(content.Length == 0 ? folder : folder.Child(content.TrimEnd('/')) with { IsFolder = true }, t).ConfigureAwait(false) ?? [];
            if (files.FirstOrDefault(f => f is { IsFolder: false, Size: > 0 } && f.Name.Equals("SND0.AT3", StringComparison.OrdinalIgnoreCase)) is { } sound)
                item.LoadSound = async s => Ps3Details.SaveSound(sound.Path, await remote.ReadAsync(sound, Ps3Details.MaxSound, s).ConfigureAwait(false));
            if (await SizeOfAsync(connection, folder, t).ConfigureAwait(false) is not (> 0 and var size)) return;
            item.Size = size;
            Ps3Details.Fill(item, sfo, typeName);
        };
        Ps3Details.Fill(item, sfo, typeName);
        return item;
    }

    /// <summary>Counting the files of a large game over FTP takes long, so it is given up after a few seconds. 0 means unknown.</summary>
    private static async Task<long> SizeOfAsync(RemoteSource source, RemoteFile folder, CancellationToken token)
    {
        using var limit = CancellationTokenSource.CreateLinkedTokenSource(token);
        limit.CancelAfter(TimeSpan.FromSeconds(6));
        try { return await source.SizeOfAsync(folder, limit.Token).ConfigureAwait(false); }
        catch (OperationCanceledException) when (!token.IsCancellationRequested) { return 0; }
    }

    private Ps3LibraryItem ReadPackage(Ps3Remote remote, RemoteFile file)
    {
        var item = Create(remote, file, Ps3BackupKind.Package, ConsoleId.PS3, "PKG");
        Ps3Details.Fill(item, null, T("Package on the PS3"));
        return item;
    }

    private async Task<Ps3LibraryItem> ReadImageAsync(RemoteSource source, Ps3Remote remote, RemoteFile file, ConsoleId platform, CancellationToken token)
    {
        string format = file.Name.EndsWith(".bin.enc", StringComparison.OrdinalIgnoreCase)
            ? "BIN.ENC" : SplitFiles.IsPart(file.Name) ? "ISO" : Path.GetExtension(file.Name).TrimStart('.').ToUpperInvariant();
        var item = Create(remote, file, Ps3BackupKind.Image, platform, format);
        item.CoverUrls = Ps3Details.CoverUrls(platform, item.Id);
        string typeName = format == "BIN.ENC" ? T("PS2 classic for the PS3") : T($"{platform} disc image");
        Ps3Details.Fill(item, null, typeName);
        if (format is "BIN.ENC" or "CSO") return item;
        if (source.HasFastFiles)
        {
            await ReadDiscAsync(source, item, file, typeName, int.MaxValue, token).ConfigureAwait(false);
            return item;
        }

        // webMAN MOD may have read the image already. Otherwise it is read when the entry is selected.
        string name = BackupNames.WithoutExtension(file.Name);
        var sfo = platform == ConsoleId.PS3 && await FromScanAsync(source, name + ".SFO", token).ConfigureAwait(false) is { } data ? SfoFile.TryParse(data) : null;
        item.Cover ??= await FromScanAsync(source, name + ".PNG", token).ConfigureAwait(false) ?? await FromScanAsync(source, name + ".JPG", token).ConfigureAwait(false)
            ?? await ReadIconAsync(source, file.Path, token).ConfigureAwait(false);
        if (sfo is not null) Ps3Details.Fill(item, sfo, typeName);
        item.LoadDetails = async (_, t) =>
        {
            await using var connection = await remote.OpenAsync(t).ConfigureAwait(false);
            await ReadDiscAsync(connection, item, file, typeName, ImageStart, t).ConfigureAwait(false);
            if (item.Cover is null && item.CoverUrls.Count > 0) item.Cover = await CoverCache.GetAsync(item.CoverUrls, t).ConfigureAwait(false);
        };
        return item;
    }

    /// <summary>Reads title, id and picture out of the disc itself. An image without them stays as it is.</summary>
    private static async Task ReadDiscAsync(RemoteSource source, Ps3LibraryItem item, RemoteFile file, string typeName, int maxSize, CancellationToken token)
    {
        try
        {
            await using var data = await source.OpenStartAsync(file, maxSize, token).ConfigureAwait(false);
            if (data is null) return;
            if (item.Platform == ConsoleId.PS3)
            {
                using var iso = Ps3Iso.Open(file.Name, data);
                if (!iso.IsPs3) return;
                item.IsEncrypted = iso.IsEncrypted;
                item.Cover ??= iso.ReadIcon();
                Ps3Details.Fill(item, iso.ReadSfo(), typeName, betterTitle: iso.ReadTitle());
                return;
            }
            using var disc = DiscImage.Open(SectorsOf(data));
            if (item.Platform == ConsoleId.PSP)
            {
                item.Cover ??= disc.ReadFile("PSP_GAME/ICON0.PNG", Ps3Details.MaxPicture);
                Ps3Details.Fill(item, disc.ReadFile("PSP_GAME/PARAM.SFO", 1 << 20) is { } sfo ? SfoFile.TryParse(sfo) : null, typeName);
            }
            else if (DiscIds.Read(disc) is { } id)
            {
                item.Id = id;
                item.CoverUrls = Ps3Details.CoverUrls(item.Platform, id);
                Ps3Details.Fill(item, null, typeName);
            }
        }
        catch (Exception ex) when (ex is UserException or EndOfStreamException or InvalidDataException) { AppLog.Info($"{file.Path} could not be read: {ex.Message}"); }
    }

    /// <summary>CD images hold 2352 bytes per sector, of which 2048 are data.</summary>
    private static Stream SectorsOf(Stream data)
    {
        byte[] head = data.ReadUpTo(0, 16);
        data.Position = 0;
        return head.AsSpan().StartsWith(DiscImage.Sync) ? new SectorStream(data, 0, data.Length / 2352, 2352, head[15] == 2 ? 24 : 16) : data;
    }

    private Ps3LibraryItem Create(Ps3Remote remote, RemoteFile file, Ps3BackupKind kind, ConsoleId platform, string format)
    {
        // The title of the XMB is better than a file name.
        var (title, id) = BackupNames.Parse(file.Name);
        if (games.TryGetValue(file.Path, out var known))
        {
            var (shown, shownId) = BackupNames.Parse(known.Title);
            title = shown;
            if (id.Length == 0) id = shownId;
        }
        return new Ps3LibraryItem
        {
            Path = file.Path, Remote = remote, File = file, Title = title, Id = id, Kind = kind, Platform = platform, Group = Ps3LibraryItem.GroupOf(kind, platform),
            Format = format, Size = file.Size, IsRemote = true,
        };
    }

    private async Task<byte[]?> FromScanAsync(RemoteSource source, string name, CancellationToken token)
        => scanFiles.TryGetValue(name, out var file) && file.Size is > 0 and < Ps3Details.MaxPicture
            ? await source.ReadAsync(file, Ps3Details.MaxPicture, token).ConfigureAwait(false) : null;

    /// <summary>The picture from the XMB. The general pictures of webMAN MOD are left out.</summary>
    private async Task<byte[]?> ReadIconAsync(RemoteSource source, string path, CancellationToken token)
    {
        if (!games.TryGetValue(path, out var game) || !game.Icon.StartsWith("/dev_", StringComparison.Ordinal) || game.Icon.StartsWith("/dev_flash", StringComparison.Ordinal)
            || game.Icon.Contains("/icon_wm_", StringComparison.OrdinalIgnoreCase)
            || game.Icon.StartsWith("/dev_hdd0/xmlhost/", StringComparison.OrdinalIgnoreCase)) return null;
        string icon = WebManPath.Unescape(game.Icon);
        return await source.ReadAsync(new RemoteFile(RemotePath.NameOf(icon), icon, WebManPath.Escape(icon), IsFolder: false, 0), Ps3Details.MaxPicture, token).ConfigureAwait(false);
    }

    private static async Task<IReadOnlyDictionary<string, RemoteFile>> ReadScanFolderAsync(RemoteSource source, CancellationToken token)
    {
        var files = await ListOrEmptyAsync(source, new RemoteFile("wmtmp", ScanFolder, ScanFolder, IsFolder: true, 0), token).ConfigureAwait(false);
        return files.Where(f => !f.IsFolder).DistinctBy(f => f.Name, StringComparer.OrdinalIgnoreCase).ToDictionary(f => f.Name, StringComparer.OrdinalIgnoreCase);
    }

    private static async Task<IReadOnlyList<RemoteFile>> ListOrEmptyAsync(RemoteSource source, RemoteFile folder, CancellationToken token)
    {
        try { return await source.ListAsync(folder, token).ConfigureAwait(false) ?? []; }
        catch (UserException ex) { AppLog.Info($"{folder.Path}: {ex.Message}"); return []; }
    }

    [GeneratedRegex(@"^dev_(hdd0|usb\d{3}|ntfs\d|sd|ms|cf)")]
    private static partial Regex DriveName();

    [GeneratedRegex(@"^(.*)\(Track 0?1\)\.bin$", RegexOptions.IgnoreCase)]
    private static partial Regex FirstTrack();

    [GeneratedRegex(@"^(.*)\(Track (?!0?1\))\d+\)\.bin$", RegexOptions.IgnoreCase)]
    private static partial Regex LaterTrack();
}
