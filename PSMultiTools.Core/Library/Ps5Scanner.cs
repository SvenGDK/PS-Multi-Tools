using System.Collections.Concurrent;
using System.Text.Json;
using System.Text.RegularExpressions;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Formats;
using PSMultiTools.Core.Packages;
using PSMultiTools.Core.Ps5;

namespace PSMultiTools.Core.Library;

/// <summary>
/// Finds PS5 backups on the computer: folders with sce_sys/param.json, homebrew, PS4 folders and packages, in all sub-folders.
/// Of each backup only the small files in sce_sys are read, so the size of a game does not matter.
/// </summary>
public sealed partial class Ps5Scanner(LibrarySettings settings)
{
    private const int MaxDepth = 24;

    /// <summary>Pictures in sce_sys, the best one first. The textures (DDS) show the same as the PNG files.</summary>
    internal static readonly string[] IconFiles = ["icon0.png", "icon0.dds"], BackgroundFiles = ["pic0.png", "pic1.png", "pic2.png", "pic0.dds", "pic1.dds"];
    private static readonly EnumerationOptions Entries = new() { IgnoreInaccessible = true, AttributesToSkip = FileAttributes.System };
    private long lastReport;

    /// <summary>Searches a folder and everything below it. Folders of a found backup are not searched.</summary>
    public void Scan(string root, ILibrarySink sink, Operation operation)
    {
        var options = new ParallelOptions { MaxDegreeOfParallelism = Math.Clamp(settings.ScanThreads, 1, 64), CancellationToken = operation.Token };
        int found = 0, searched = 0;
        List<string> level = [Path.GetFullPath(root)];
        for (int depth = 0; level.Count > 0 && depth < MaxDepth; depth++)
        {
            var next = new ConcurrentBag<string>();
            var packages = new ConcurrentBag<string[]>();
            Parallel.ForEach(level, options, folder =>
            {
                Interlocked.Increment(ref searched);
                try
                {
                    if (ReadFolder(folder) is { } item) { Add(item); return; }
                    if (Directory.Exists(Path.Combine(folder, "sce_sys"))) { sink.Skip(folder, T("The file sce_sys/param.json is missing.")); return; }
                    var files = new List<string>();
                    foreach (var entry in new DirectoryInfo(folder).EnumerateFileSystemInfos("*", Entries))
                    {
                        if (entry is DirectoryInfo) { if (!FolderTree.LeadsBack(entry)) next.Add(entry.FullName); }
                        else if (FileNames.HasExtension(entry.Name, ".pkg")) files.Add(entry.FullName);
                    }
                    foreach (string[] parts in GroupParts(files)) packages.Add(parts);
                }
                catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or UserException) { sink.Skip(folder, UserException.Describe(ex)); }
                Show();
            });
            Parallel.ForEach(packages, options, parts =>
            {
                try { Add(ReadPackage(parts)); }
                catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or UserException) { sink.Skip(parts[0], UserException.Describe(ex)); }
                Show();
            });
            level = [.. next];
        }

        void Add(Ps5Item item)
        {
            Interlocked.Increment(ref found);
            sink.Add(item);
        }

        void Show()
        {
            long now = Environment.TickCount64, last = Interlocked.Read(ref lastReport);
            if (now - last < 100 || Interlocked.CompareExchange(ref lastReport, now, last) != last) return;
            operation.Begin(ListOf([T(found, $"{found} backup found", $"{found} backups found"), T(searched, $"{searched} folder searched", $"{searched} folders searched")]));
        }
    }

    /// <summary>Reads one backup folder. Null when the folder is none.</summary>
    public Ps5Item? ReadFolder(string folder)
    {
        string param = Path.Combine(folder, "sce_sys", "param.json");
        if (File.Exists(param)) return ReadApplication(folder, param);
        string sfo = Path.Combine(folder, "sce_sys", "param.sfo");
        if (File.Exists(sfo))
        {
            var item = New(folder);
            item.Use(SfoFile.Load(sfo), Path.GetFileName(folder));
            // Folders of the PS Vita have the same structure.
            if (item.Id.StartsWith("PCS", StringComparison.OrdinalIgnoreCase)) return null;
            return Finish(item, isGame: false);
        }
        string script = Path.Combine(folder, "homebrew.js");
        if (!File.Exists(script)) return null;
        var homebrew = New(folder);
        homebrew.Title = TitleOfScript(File.ReadAllText(script)) ?? Path.GetFileName(folder);
        homebrew.Group = Ps5Item.Homebrew;
        return Finish(homebrew, isGame: false);
    }

    /// <summary>Reads param.json again after it was changed and updates title, ids and texts.</summary>
    public static void Reload(Ps5Item item, byte[] param)
    {
        string name = Path.GetFileName(Path.TrimEndingDirectorySeparator(item.Path));
        item.Use(Parse(param), name, KindOf(name));
    }

    /// <summary>Checks the text completely, so damaged files are reported with the place of the error.</summary>
    internal static Ps5ParamInfo Parse(byte[] param) => Ps5ParamInfo.Parse(JsonFile.Read(param, "param.json").ToText());

    /// <summary>The name in homebrew.js, null when it is calculated by the script.</summary>
    internal static string? TitleOfScript(string script) => MainText().Match(script) is { Success: true } match && match.Groups["text"].Value.Trim() is { Length: > 0 } title ? title : null;

    /// <summary>"PPSA01234-patch0" is the folder of an update.</summary>
    internal static string KindOf(string folderName) => PatchFolder().IsMatch(folderName) ? "Update" : "";

    /// <summary>All ids of contentids.json. Files with a missing bracket are read as well.</summary>
    internal static IReadOnlyList<string> ReadContentIds(string text)
    {
        try { return JsonSerializer.Deserialize<string[]>(text, new JsonSerializerOptions { AllowTrailingCommas = true, ReadCommentHandling = JsonCommentHandling.Skip }) ?? []; }
        catch (JsonException) { return [.. QuotedText().Matches(text).Select(m => m.Groups[1].Value)]; }
    }

    private Ps5Item ReadApplication(string folder, string param)
    {
        string name = Path.GetFileName(folder);
        var item = New(folder);
        item.Use(Parse(File.ReadAllBytes(param)), name, KindOf(name));
        string ids = Path.Combine(folder, "contentids.json");
        if (File.Exists(ids)) item.ContentIds = ReadContentIds(File.ReadAllText(ids));
        return Finish(item, isGame: item.Group == Ps5Item.Games);
    }

    private static Ps5Item New(string folder) => new() { Path = folder, Title = Path.GetFileName(folder), Source = Ps5Source.Folder, Format = "Folder" };

    private Ps5Item Finish(Ps5Item item, bool isGame)
    {
        var names = Names(item.Path, "");
        item.Content = names;
        if (settings.LoadIcons) item.Cover = Ps5Pictures.Icon(ReadFirst(item.Path, IconFiles));
        if (!settings.SkipFileChecks && item.Param is not null)
        {
            var files = new HashSet<string>(names, StringComparer.OrdinalIgnoreCase);
            foreach (string sub in new[] { "sce_module", "sce_sys", "sce_sys/about", "sce_sys/trophy2", "sce_sys/uds" }) files.UnionWith(Names(item.Path, sub));
            item.Files = Ps5FileCheck.Of(files, isGame);
        }
        if (File.Exists(Path.Combine(item.Path, "sce_sys", "snd0.at9"))) item.LoadSound = _ => Task.FromResult<string?>(Path.Combine(item.Path, "sce_sys", "snd0.at9"));
        if (settings.LoadBackgrounds) item.LoadBackground = Once(_ => Task.FromResult(ReadFirst(item.Path, BackgroundFiles)));
        item.Describe();
        return item;
    }

    /// <summary>Loads a background once and keeps the small version.</summary>
    internal static Func<CancellationToken, Task<byte[]?>> Once(Func<CancellationToken, Task<byte[]?>> load)
    {
        byte[]? kept = null;
        return async token => kept ??= Ps5Pictures.Backdrop(await load(token).ConfigureAwait(false));
    }

    private static HashSet<string> Names(string folder, string sub)
    {
        string path = sub.Length == 0 ? folder : Path.Combine([folder, .. sub.Split('/')]);
        if (!Directory.Exists(path)) return [];
        string prefix = sub.Length == 0 ? "" : sub + "/";
        return new HashSet<string>(Directory.EnumerateFileSystemEntries(path, "*", Entries).Select(e => prefix + Path.GetFileName(e)), StringComparer.OrdinalIgnoreCase);
    }

    private static byte[]? ReadFirst(string folder, params ReadOnlySpan<string> names)
    {
        foreach (string name in names)
        {
            var file = new FileInfo(Path.Combine(folder, "sce_sys", name));
            if (file.Exists && file.Size is > 0 and < 64 << 20) return File.ReadAllBytes(file.FullName);
        }
        return null;
    }

    /// <summary>
    /// The parts "_0.pkg", "_1.pkg" ... and "_sc.pkg" of one package become one entry. The first file of a group is the one to open.
    /// </summary>
    internal static IEnumerable<string[]> GroupParts(IReadOnlyList<string> files)
    {
        foreach (var group in files.GroupBy(f => PartName().Match(f) is { Success: true } part ? part.Groups["base"].Value : f, StringComparer.OrdinalIgnoreCase))
        {
            string[] all = [.. group.Order(StringComparer.OrdinalIgnoreCase)];
            string? first = Array.Find(all, f => f.EndsWith("_0.pkg", StringComparison.OrdinalIgnoreCase));
            if (all.Length > 1 && first is not null) { yield return [first, .. all.Where(f => f != first)]; continue; }
            // Without the first part the files have nothing to do with each other. Only two files of a package are different: their first one has no number.
            foreach (string file in all)
            {
                var pair = PackageMerger.PairOf(file, files);
                if (pair.Count == 0) yield return [file];
                else if (pair[0] == file) yield return [.. pair];
            }
        }
    }

    /// <summary>Reads a package. More paths are the other parts of it.</summary>
    public Ps5Item ReadPackage(params IReadOnlyList<string> parts)
    {
        string path = parts[0];
        long size = parts.Sum(p => ByteSize.OfFile(p));
        var item = new Ps5Item { Path = path, Title = Path.GetFileNameWithoutExtension(path), Source = Ps5Source.Package, Format = "PKG", Size = size, Parts = parts.Count > 1 ? parts : [] };
        try
        {
            using var package = Ps5Package.Open(path);
            if (package.Param is { } param) item.Use(param, package.TitleId, package.Kind);
            else (item.Title, item.Id, item.Group) = (package.TitleId, package.TitleId, package.Kind switch { "Update" => Ps5Item.Updates, "Add-on" => Ps5Item.AddOns, _ => Ps5Item.Games });
            item.Problem = package.ParamError;
            item.PackageType = package.Type switch { Ps5PackageType.Debug => package.IsFakeSigned ? T("Fake-signed") : T("Debug"), Ps5PackageType.Retail => T("Retail"), _ => T("Metadata only") };
            if (settings.LoadIcons) item.Cover = Ps5Pictures.Icon(package.ReadIcon());
            if (package.Find("snd0.at9") is { IsEncrypted: false }) item.LoadSound = token => ExtractSoundAsync(item.Path, token);
            if (settings.LoadBackgrounds) item.LoadBackground = Once(_ => { using var again = Ps5Package.Open(item.Path); return Task.FromResult(again.ReadBackground()); });
        }
        catch (UserException) when (TryReadPs4(path, item)) { /* The PS5 installs packages of the PS4 as well. */ }
        item.Describe();
        return item;
    }

    private bool TryReadPs4(string path, Ps5Item item)
    {
        try
        {
            using var package = Ps4Package.Open(path);
            if (package.ReadSfo() is not { } sfo) return false;
            item.Use(sfo, package.TitleId);
            item.PackageType = $"PS4: {ListOf([T(package.Kind), package.IsFake ? T("fake-signed") : ""])}";
            if (settings.LoadIcons) item.Cover = Ps5Pictures.Icon(package.ReadEntry("icon0.png"));
            if (settings.LoadBackgrounds)
                item.LoadBackground = Once(_ => { using var again = Ps4Package.Open(item.Path); return Task.FromResult(again.ReadEntry("pic1.png") ?? again.ReadEntry("pic0.png")); });
            return true;
        }
        catch (UserException) { return false; }
    }

    private static Task<string?> ExtractSoundAsync(string path, CancellationToken token)
    {
        using var package = Ps5Package.Open(path);
        token.ThrowIfCancellationRequested();
        return Task.FromResult(package.ReadFile("snd0.at9") is { } sound ? KeepSound(sound) : null);
    }

    /// <summary>Puts a sound into the cache, where the player can open it.</summary>
    public static string KeepSound(byte[] sound)
    {
        string file = Path.Combine(AppPaths.CacheFolder("Sound"), $"{Checksums.Crc32(sound):x8}.at9");
        if (!File.Exists(file)) OutputFile.WriteAllBytes(file, sound);
        return file;
    }

    [GeneratedRegex(@"^(?<base>.+)_(\d+|sc)\.pkg$", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant)]
    private static partial Regex PartName();

    [GeneratedRegex(@"-patch\d", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant)]
    private static partial Regex PatchFolder();

    [GeneratedRegex("""mainText\s*:\s*(?<quote>["'`])(?<text>.*?)\k<quote>""", RegexOptions.CultureInvariant)]
    private static partial Regex MainText();

    [GeneratedRegex("\"([^\"]+)\"", RegexOptions.CultureInvariant)]
    private static partial Regex QuotedText();
}
