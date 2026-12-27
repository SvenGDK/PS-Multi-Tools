using PSMultiTools.Core.Common;
using PSMultiTools.Core.Discs;
using PSMultiTools.Core.Formats;
using PSMultiTools.Core.Packages;

namespace PSMultiTools.Core.Library;

/// <summary>A PSP game: folder, disc image, PBP file or package.</summary>
public sealed class PspBackup : LibraryItem
{
    /// <summary>What is inside of a PBP file.</summary>
    public PbpContent Content { get; init; }

    /// <summary>ISO, CSO, ZSO or DAX.</summary>
    public bool IsDiscImage => Format is "ISO" or "CSO" or "ZSO" or "DAX";
}

/// <summary>Finds games of the PSP.</summary>
public static class PspLibraryScanner
{
    private const string Icon = "ICON0.PNG", Picture = "PIC1.PNG", Sound = "SND0.AT3";
    private const string PackedGame = "USRDIR/CONTENT/EBOOT.PBP";

    public static void Scan(string folder, ILibrarySink sink, Operation operation, int threads = 4)
        => BackupWalk.Read(BackupWalk.Find(folder, IsGame, [".iso", ".cso", ".zso", ".dax", ".pbp", ".pkg"], operation), threads, p => Read(p, operation.Token), sink, operation);

    private static bool IsGame(string folder) => BackupWalk.FileIn(folder, "PSP_GAME", "PARAM.SFO") is not null;

    internal static PspBackup Read(string path, CancellationToken token)
    {
        if (Directory.Exists(path)) return ReadFolder(path, token);
        return Path.GetExtension(path).ToLowerInvariant() switch
        {
            ".pbp" => ReadPbp(path),
            ".pkg" => ReadPackage(path),
            _ => ReadImage(path),
        };
    }

    private static PspBackup ReadFolder(string path, CancellationToken token)
    {
        var sfo = SfoFile.Load(BackupWalk.FileIn(path, "PSP_GAME", "PARAM.SFO")!);
        var item = Create(path, "Folder", sfo, ByteSize.OfFolder(path, token), PbpContent.None);
        item.Cover = BackupWalk.FileIn(path, "PSP_GAME", Icon) is { } icon ? File.ReadAllBytes(icon) : null;
        if (BackupWalk.FileIn(path, "PSP_GAME", Picture) is { } picture) item.LoadBackground = async t => await File.ReadAllBytesAsync(picture, t).ConfigureAwait(false);
        if (BackupWalk.FileIn(path, "PSP_GAME", Sound) is { } sound) item.LoadSound = _ => Task.FromResult<string?>(sound);
        return item;
    }

    private static PspBackup ReadImage(string path)
    {
        using var disc = DiscImage.Open(path);
        // Films and music on UMD have the same files in another folder.
        string folder = new[] { "PSP_GAME", "UMD_VIDEO", "UMD_AUDIO" }.FirstOrDefault(f => disc.FileExists($"{f}/PARAM.SFO")) ?? throw new UserException(T("This is not a PSP disc."));
        var item = Create(path, disc.Format, SfoFile.Parse(disc.ReadFile($"{folder}/PARAM.SFO", 1 << 20)), ByteSize.OfFile(path), PbpContent.None);
        item.Cover = disc.ReadFile($"{folder}/{Icon}");
        if (disc.FileExists($"{folder}/{Picture}")) item.LoadBackground = _ => Task.FromResult(ReadFromDisc(path, $"{folder}/{Picture}"));
        if (disc.FileExists($"{folder}/{Sound}")) item.LoadSound = _ => Task.FromResult(ReadFromDisc(path, $"{folder}/{Sound}") is { } sound ? SoundCache.Save(sound, ".at3") : null);
        return item;
    }

    private static PspBackup ReadPbp(string path)
    {
        using var pbp = PbpFile.Open(path);
        var item = Create(path, "PBP", pbp.ReadSfo() ?? new SfoFile(), pbp.Size, pbp.Content);
        if (item.Id.Length == 0) item.Id = pbp.DiscId;
        item.Cover = pbp.Read(Icon);
        if (!pbp[Picture].IsEmpty) item.LoadBackground = _ => Task.FromResult(ReadFromPbp(path, Picture));
        if (!pbp[Sound].IsEmpty) item.LoadSound = _ => Task.FromResult(ReadFromPbp(path, Sound) is { } sound ? SoundCache.Save(sound, ".at3") : null);
        return item;
    }

    /// <summary>Packages for the PSP and PS1 classics. The game itself is a PBP file inside.</summary>
    internal static PspBackup ReadPackage(string path)
    {
        using var package = NpPackage.Open(path);
        if (package.Platform != NpPlatform.Psp) throw new UserException(T("This is not a PSP package."));
        using var game = package.FilesProblem is null && package.OpenFile(PackedGame) is { } stream ? TryOpen(stream) : null;
        var item = Create(path, "PKG", game?.ReadSfo() ?? package.ReadSfo() ?? new SfoFile(), package.Size, game?.Content ?? PbpContent.None, package.ContentId);
        item.Cover = (package.FilesProblem is null ? package.ReadFile(Icon) : null) ?? game?.Read(Icon);
        if (package.FilesProblem is null && package.Find(Picture) is not null) item.LoadBackground = _ => Task.FromResult(ReadFromPackage(path, Picture));
        if (!package.IsComplete) item.Note = T($"The package is incomplete. {ByteSize.Format(package.ExpectedSize - package.Size)} is missing.");
        return item;
    }

    private static PspBackup Create(string path, string format, SfoFile sfo, long size, PbpContent content, string contentId = "")
    {
        string category = sfo.Text("CATEGORY"), packageId = NpPackage.TitleIdOf(contentId);
        string id = packageId.Length > 0 ? packageId : sfo.Text("DISC_ID") is { Length: > 0 } disc ? disc.Replace("-", "", StringComparison.Ordinal) : sfo.Text("TITLE_ID");
        string name = Path.GetFileNameWithoutExtension(path);
        // Games on a Memory Stick are all called EBOOT.PBP. Their folder has the name.
        if (name.Equals("EBOOT", StringComparison.OrdinalIgnoreCase)) name = Path.GetFileName(Path.GetDirectoryName(path)!);
        var item = new PspBackup
        {
            Path = path, Format = format, Content = content, Id = id, Size = size,
            Title = TitleTexts.OneLine(sfo.Text("TITLE")) is { Length: > 0 } title ? title : format == "Folder" ? Path.GetFileName(path) : name,
            Group = GroupOf(category, content, format),
        };
        item.AddDetail(T("Content ID"), contentId);
        // Homebrew often uses the id of the examples in the development kit, which says nothing about the region.
        if (item.Group != "Homebrew") item.AddDetail(T("Region"), T(TitleTexts.PspRegion(id)));
        item.AddDetail(T("Category"), item.Group switch { "PS1 classics" => T("PS1 classic"), "Homebrew" => T("Homebrew"), _ => TitleTexts.PspCategory(category) });
        item.AddDetail(T("Size"), ByteSize.Format(size));
        item.AddDetail(T("Version"), TitleTexts.Version(sfo.Text("DISC_VERSION") is { Length: > 0 } version ? version : sfo.Text("VERSION")));
        item.AddDetail(T("Firmware"), TitleTexts.Version(sfo.Text("PSP_SYSTEM_VER")) is { Length: > 0 } firmware ? T($"{firmware} or newer") : "");
        if (sfo.Number("DISC_TOTAL") is > 1 and var total) item.AddDetail(T("Disc"), T($"{sfo.Number("DISC_NUMBER")} of {total}"));
        item.AddDetail(T("Backup type"), format switch { "Folder" => T("Extracted folder"), "PBP" => T("PBP file"), "PKG" => T("Package"), _ => T($"{format} image") });
        item.AddDetail(T("Folder"), format == "Folder" ? Path.GetFileName(path) : Path.GetFileName(Path.GetDirectoryName(path)));
        return item;
    }

    private static string GroupOf(string category, PbpContent content, string format) => content is PbpContent.Ps1Disc or PbpContent.Ps1Discs ? Mark("PS1 classics") : category switch
    {
        "UG" or "EG" => Mark("Games"),
        "ME" or "1P" => Mark("PS1 classics"),
        "PG" => Mark("Updates"),
        // Add-ons from the store have the same category as programs on a Memory Stick.
        "MG" or "MA" => format == "PKG" ? Mark("Add-ons") : Mark("Homebrew"),
        "UV" or "UA" => Mark("Videos"),
        _ => Mark("Others"),
    };

    private static PbpFile? TryOpen(Stream stream)
    {
        try { return PbpFile.Open(stream, "EBOOT.PBP"); }
        catch (Exception ex) when (ex is UserException or IOException) { stream.Dispose(); return null; }
    }

    private static byte[]? ReadFromDisc(string path, string file)
    {
        using var disc = DiscImage.Open(path);
        return disc.ReadFile(file);
    }

    private static byte[]? ReadFromPbp(string path, string name)
    {
        using var pbp = PbpFile.Open(path);
        return pbp.Read(name);
    }

    private static byte[]? ReadFromPackage(string path, string name)
    {
        using var package = NpPackage.Open(path);
        return package.ReadFile(name);
    }
}
