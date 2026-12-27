using System.Text.RegularExpressions;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Discs;

namespace PSMultiTools.Core.Library;

/// <summary>Finds PS1 and PS2 backups below a folder.</summary>
public static partial class Ps1Ps2Scanner
{
    private const int Threads = 4;

    /// <summary>Smaller files are programs or parts of other tools, not discs.</summary>
    private const long SmallestImage = 300_000;

    private static readonly string[] Ps1Files = [".cue", ".bin", ".img", ".iso", ".vcd"];
    private static readonly string[] Ps2Files = [".cue", ".bin", ".img", ".iso", ".cso", ".zso"];

    /// <summary>Adds every backup of the console to the library. Files that belong to a CUE sheet are not listed on their own.</summary>
    /// <param name="console">PS1 or PS2.</param>
    /// <param name="folder">Folder with backups, including all folders below.</param>
    /// <param name="sink">Receives the backups.</param>
    /// <param name="operation">Progress and cancellation.</param>
    /// <param name="useInternet">Asked before game data is loaded from the internet.</param>
    public static async Task ScanAsync(ConsoleId console, string folder, ILibrarySink sink, Operation operation, Func<bool> useInternet)
    {
        string[] extensions = console == ConsoleId.PS1 ? Ps1Files : Ps2Files;
        operation.Begin(T("Searching for backups"));
        string titles = Ps1Ps2Titles.ListOf(console);
        if (!File.Exists(titles)) sink.Skip(titles, T("The title list is missing. Until it is there, the titles come from the file names."));
        var files = new List<string>();
        foreach (string file in FolderTree.Paths(Path.GetFullPath(folder)))
        {
            operation.ThrowIfCancelled();
            if (FileNames.HasExtension(file, extensions)) files.Add(file);
        }

        // Sheets first: they tell which BIN files belong together.
        var owned = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var candidates = new List<(string Path, IReadOnlyList<string> Files)>();
        foreach (string file in files.Where(f => FileNames.HasExtension(f, ".cue")).OrderBy(f => f, StringComparer.OrdinalIgnoreCase))
        {
            operation.ThrowIfCancelled();
            try
            {
                var sheet = CueSheet.Load(file);
                if (sheet.DataTrack is null || sheet.Files.All(owned.Contains)) continue;
                owned.UnionWith(sheet.Files);
                candidates.Add((file, sheet.AllFiles));
            }
            catch (Exception ex) when (ex is UserException or IOException or UnauthorizedAccessException) { sink.Skip(file, UserException.Describe(ex)); }
        }
        foreach (string file in files.Where(f => !FileNames.HasExtension(f, ".cue") && !owned.Contains(f) && !IsLaterTrack(f))) candidates.Add((file, [file]));

        int done = 0;
        await Parallel.ForEachAsync(candidates, new ParallelOptions { MaxDegreeOfParallelism = Threads, CancellationToken = operation.Token }, (candidate, token) =>
        {
            try { if (Read(console, candidate.Path, candidate.Files, useInternet, token) is { } item) sink.Add(item); }
            catch (Exception ex) when (ex is UserException or IOException or UnauthorizedAccessException) { sink.Skip(candidate.Path, UserException.Describe(ex)); }
            operation.Report(Interlocked.Increment(ref done), candidates.Count, T($"Reading {Path.GetFileName(candidate.Path)}"));
            return ValueTask.CompletedTask;
        }).ConfigureAwait(false);
    }

    /// <summary>Reads one backup. Null when the file is something else, for example a disc of another console.</summary>
    /// <param name="console">PS1 or PS2.</param>
    /// <param name="path">CUE sheet or image.</param>
    /// <param name="files">All files of the backup.</param>
    /// <param name="useInternet">Asked before game data is loaded from the internet.</param>
    /// <param name="token">Stops the search for the id.</param>
    /// <param name="searchWholeFile">Searches the complete image when the id is not found quickly.</param>
    public static Ps1Ps2Item? Read(ConsoleId console, string path, IReadOnlyList<string> files, Func<bool> useInternet, CancellationToken token, bool searchWholeFile = false)
    {
        long size = files.Sum(f => ByteSize.OfFile(f));
        if (size < SmallestImage) return null;
        string? id = null, format = null, note = null;
        try
        {
            using var disc = DiscImage.Open(path);
            format = disc.Format;
            if (IsOtherConsole(disc, console)) return null;
            id = DiscIds.Read(disc);
            // An ISO without any sign of the console can be anything.
            if (id is null && format is "ISO" or "CSO" or "ZSO" && !disc.FileExists("SYSTEM.CNF") && !disc.FileExists("PSX.EXE"))
                throw new UserException(T($"This is not a {console} disc. The file SYSTEM.CNF is missing."));
        }
        catch (UserException ex)
        {
            // BIN files of other programs are no backups. A file with another extension was meant to be one.
            if (!IsRawImage(path)) { if (FileNames.HasExtension(path, ".bin", ".img")) return null; throw; }
            note = T($"The files on this disc cannot be read. {ex.Message}");
            format = FileNames.HasExtension(path, ".vcd") ? "VCD" : "BIN";
        }
        if (id is null)
        {
            string image = FileNames.HasExtension(path, ".cue") && files.Count > 1 ? files[1] : path;
            id = DiscIds.Find(image, searchWholeFile, token);
            if (id is not null && searchWholeFile) FoundIds.Add(image, id);
            id ??= FoundIds.Get(image) ?? IdInName(path);
        }

        bool isPops = format == "VCD";
        string? listed = id is null ? null : Ps1Ps2Titles.Find(console, id);
        string title = listed ?? TitleFromName(path);
        string region = id is null ? "" : DiscIds.RegionOf(id);
        var item = new Ps1Ps2Item
        {
            Path = path, Console = console, Files = files, IsPops = isPops, Title = title, Id = id ?? "", Size = size, Note = note,
            Group = region.Length > 0 ? region : Mark("Other region"), Format = format == "CUE" ? "BIN/CUE" : format ?? "BIN",
        };
        item.AddDetail(T("Format"), isPops ? T("VCD for POPS") : files.Count > 2 ? T(files.Count - 1, $"BIN/CUE with {files.Count - 1} file", $"BIN/CUE with {files.Count - 1} files") : item.Format);
        item.AddDetail(T("Size"), ByteSize.Format(size));
        item.AddDetail(T("Region"), T(region));
        item.AddDetail(T("Folder"), Path.GetFileName(Path.GetDirectoryName(path)));
        if (id is null) return item;

        item.CoverUrls = [$"{AppInfo.CoversUrl}{console}/{id}.jpg", .. Ps1Ps2DataCenter.GuessCover(console, id, title) is { } cover ? new[] { cover } : []];
        item.LoadDetails = async (entry, stop) => { if (useInternet()) await LoadDetailsAsync((Ps1Ps2Item)entry, hasTitle: listed is not null, stop).ConfigureAwait(false); };
        return item;
    }

    /// <summary>Adds the data of the game from the internet.</summary>
    private static async Task LoadDetailsAsync(Ps1Ps2Item item, bool hasTitle, CancellationToken token)
    {
        if (await Ps1Ps2DataCenter.GetAsync(item.Console, item.Id, item.Title, token).ConfigureAwait(false) is not { } data) return;
        byte[]? cover = item.Cover;
        if (cover is null && await CoverCache.GetAsync(data.CoverUrl.Length > 0 ? [.. item.CoverUrls, data.CoverUrl] : item.CoverUrls, token).ConfigureAwait(false) is { } found) cover = found;
        token.ThrowIfCancellationRequested();
        item.Cover = cover;
        item.WebPage = data.Page;
        item.AddDetail(T("Genre"), data.Genre);
        item.AddDetail(T("Developer"), data.Developer);
        item.AddDetail(T("Publisher"), data.Publisher);
        item.AddDetail(T("Release date"), data.ReleaseDate);
        if (data.Description.Length > 0) item.Description = data.Description;
        // The title list does not know every game. Then the title is still the name of the file.
        if (data.Title.Length > 0 && !hasTitle) item.Title = data.Title;
    }

    /// <summary>"Game (Track 2).bin" belongs to "Game (Track 1).bin". A name such as "Track &amp; Field.bin" is a game.</summary>
    internal static bool IsLaterTrack(string path)
        => TrackNumber().Match(Path.GetFileNameWithoutExtension(path)) is { Success: true } match && match.Groups[1].Value.TrimStart('0') is not ("1" or "");

    /// <summary>The file name without region, languages, version and track.</summary>
    internal static string TitleFromName(string path)
    {
        string name = Path.GetFileNameWithoutExtension(path);
        // POPS wants every image to be called IMAGE0.VCD. The folder has the name of the game.
        if (PopsName().IsMatch(name) && Path.GetFileName(Path.GetDirectoryName(path)) is { Length: > 0 } folder) return folder;
        var disc = DiscNumber().Match(name);
        string clean = Brackets().Replace(name, "").Replace('_', ' ').Trim(' ', '-', '.');
        if (clean.Length == 0) return name;
        return disc.Success ? $"{clean} (Disc {disc.Groups[1].Value.TrimStart('0')})" : clean;
    }

    private static bool IsOtherConsole(DiscImage disc, ConsoleId console)
    {
        if (disc.FolderExists("PS3_GAME") || disc.FolderExists("PSP_GAME") || disc.FileExists("PS3_DISC.SFB") || disc.FileExists("UMD_DATA.BIN")) return true;
        if (DiscIds.BootFile(disc) is not null) return DiscIds.IsPs2(disc) != (console == ConsoleId.PS2);
        return console == ConsoleId.PS2 && disc.FileExists("PSX.EXE");
    }

    /// <summary>An id in the file name counts only with letters that the console uses.</summary>
    private static string? IdInName(string path) => DiscIds.Normalize(Path.GetFileName(path)) is { } id && DiscIds.RegionOf(id).Length > 0 ? id : null;

    private static bool IsRawImage(string path)
    {
        try
        {
            var (data, format) = DiscImage.OpenSectors(path);
            data.Dispose();
            return format is not "ISO";
        }
        catch (Exception ex) when (ex is UserException or IOException or UnauthorizedAccessException) { return false; }
    }

    [GeneratedRegex(@"\(Track\s*(\d+)\)\s*$", RegexOptions.IgnoreCase)]
    private static partial Regex TrackNumber();

    [GeneratedRegex(@"\(Dis[ck]\s*(\d+)", RegexOptions.IgnoreCase)]
    private static partial Regex DiscNumber();

    [GeneratedRegex(@"\s*[\(\[][^\)\]]*[\)\]]")]
    private static partial Regex Brackets();

    [GeneratedRegex(@"^IMAGE\d$", RegexOptions.IgnoreCase)]
    private static partial Regex PopsName();
}
