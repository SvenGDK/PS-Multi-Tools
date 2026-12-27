using System.IO.Compression;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Formats;
using PSMultiTools.Core.Packages;

namespace PSMultiTools.Core.Library;

/// <summary>An application of the PS Vita: folder, package or VPK file.</summary>
public sealed class VitaBackup : LibraryItem
{
    public string ContentId { get; init; } = "";

    /// <summary>The files are still protected by the file system of the PS Vita (folder sce_pfs).</summary>
    public bool IsProtected { get; init; }

    /// <summary>False for packages of PSP and PS1 games.</summary>
    public bool IsVita { get; init; } = true;
}

/// <summary>Finds applications of the PS Vita.</summary>
public static class VitaLibraryScanner
{
    private const uint Theme = 0x1F, Mobile = 0x18, MobileUnity = 0x1D;

    public static void Scan(string folder, ILibrarySink sink, Operation operation, int threads = 4)
        => BackupWalk.Read(BackupWalk.Find(folder, IsApplication, [".pkg", ".vpk"], operation), threads, p => Read(p, operation.Token), sink, operation);

    private static bool IsApplication(string folder) => BackupWalk.FileIn(folder, "sce_sys", "param.sfo") is not null;

    /// <summary>Reads one backup. Null for applications of the PS4, whose folders look the same.</summary>
    internal static VitaBackup? Read(string path, CancellationToken token)
    {
        if (Directory.Exists(path)) return ReadFolder(path, token);
        if (FileNames.HasExtension(path, ".vpk")) return ReadVpk(path);
        return FileInspector.Identify(path) switch
        {
            FileKind.VitaPackage => ReadPackage(path),
            FileKind.PspPackage => ReadPspPackage(path),
            FileKind.Unknown => throw new UserException(T("This is not a package.")),
            var kind => throw new UserException(T($"{FileInspector.Describe(kind)}, not a PS Vita package.")),
        };
    }

    private static VitaBackup? ReadFolder(string path, CancellationToken token)
    {
        var sfo = SfoFile.Load(BackupWalk.FileIn(path, "sce_sys", "param.sfo")!);
        if (sfo.Console != ConsoleId.Vita) return null;
        bool isProtected = BackupWalk.FileIn(path, "sce_pfs", "files.db") is not null;
        var item = Create(path, "Folder", sfo, ByteSize.OfFolder(path, token), sfo.Text("CONTENT_ID"), GroupOf(sfo.Text("CATEGORY")), isProtected);
        item.Cover = BackupWalk.FileIn(path, "sce_sys", "icon0.png") is { } icon ? File.ReadAllBytes(icon) : null;
        if (BackupWalk.FileIn(path, "sce_sys", "pic0.png") is { } picture) item.LoadBackground = async t => await File.ReadAllBytesAsync(picture, t).ConfigureAwait(false);
        return item;
    }

    private static VitaBackup ReadPackage(string path)
    {
        using var package = NpPackage.Open(path);
        var sfo = package.ReadSfo() ?? new SfoFile();
        string group = package.ContentType switch { Theme => Mark("Themes"), Mobile or MobileUnity => "PlayStation Mobile", _ => GroupOf(sfo.Text("CATEGORY")) };
        var item = Create(path, "PKG", sfo, package.Size, package.ContentId, group, isProtected: false);
        if (!package.IsComplete) item.Note = T($"The package is incomplete. {ByteSize.Format(package.ExpectedSize - package.Size)} is missing.");
        return item;
    }

    /// <summary>PSP and PS1 games from the store run on the PS Vita too.</summary>
    private static VitaBackup ReadPspPackage(string path)
    {
        var game = PspLibraryScanner.ReadPackage(path);
        var item = new VitaBackup { Path = path, Title = game.Title, Id = game.Id, Format = "PKG", Size = game.Size, Group = Mark("PSP and PS1"), Cover = game.Cover, LoadBackground = game.LoadBackground, Note = game.Note, IsVita = false };
        item.Details.AddRange(game.Details);
        return item;
    }

    /// <summary>VPK files are ZIP archives with homebrew.</summary>
    private static VitaBackup ReadVpk(string path)
    {
        using var archive = ZipFile.OpenRead(path);
        var sfo = Read(archive, "sce_sys/param.sfo") is { } data ? SfoFile.Parse(data) : throw new UserException(T("This VPK file has no sce_sys/param.sfo."));
        var item = Create(path, "VPK", sfo, ByteSize.OfFile(path), sfo.Text("CONTENT_ID"), "Homebrew", isProtected: false);
        item.Cover = Read(archive, "sce_sys/icon0.png");
        if (archive.GetEntry("sce_sys/pic0.png") is not null) item.LoadBackground = _ => Task.FromResult(ReadFromVpk(path, "sce_sys/pic0.png"));
        return item;
    }

    private static VitaBackup Create(string path, string format, SfoFile sfo, long size, string contentId, string group, bool isProtected)
    {
        string id = sfo.Text("TITLE_ID") is { Length: > 0 } own ? own : NpPackage.TitleIdOf(contentId);
        string name = format == "Folder" ? Path.GetFileName(path) : Path.GetFileNameWithoutExtension(path);
        bool hasCover = TitleTexts.VitaRegion(id).Length > 0;
        var item = new VitaBackup
        {
            Path = path, Format = format, Id = id, ContentId = contentId, Size = size, Group = group, IsProtected = isProtected,
            Title = TitleTexts.OneLine(sfo.Text("TITLE")) is { Length: > 0 } title ? title : name,
            // The list on the internet has box art. The icon in the backup is round and has only 128 pixels.
            CoverUrls = hasCover ? [$"{AppInfo.CoversUrl}PSVita/{id}.png"] : [], PrefersOnlineCover = true,
        };
        item.AddDetail(T("Content ID"), contentId);
        item.AddDetail(T("Region"), T(TitleTexts.VitaRegion(id) is { Length: > 0 } region ? region : TitleTexts.ContentIdRegion(contentId)));
        item.AddDetail(T("Category"), group is "Themes" ? T("Theme") : group is "PlayStation Mobile" ? group : TitleTexts.VitaCategory(sfo.Text("CATEGORY")));
        item.AddDetail(T("Size"), ByteSize.Format(size));
        item.AddDetail(T("Version"), TitleTexts.Version(sfo.Text("VERSION")));
        item.AddDetail(T("App version"), TitleTexts.Version(sfo.Text("APP_VER")));
        item.AddDetail(T("Firmware"), TitleTexts.Version(sfo.Text("PSP2_DISP_VER")) is { Length: > 0 } firmware ? T($"{firmware} or newer") : "");
        item.AddDetail(T("Backup type"), format switch { "Folder" => isProtected ? T("Folder, files encrypted (PFS)") : T("Folder"), "PKG" => T("Package"), _ => T("VPK file") });
        item.AddDetail(T("Folder"), format == "Folder" ? name : Path.GetFileName(Path.GetDirectoryName(path)));
        return item;
    }

    private static string GroupOf(string category) => category switch
    {
        "gd" => Mark("Games"),
        "gp" => Mark("Updates"),
        "ac" => Mark("Add-ons"),
        _ => Mark("Others"),
    };

    private static byte[]? ReadFromVpk(string path, string name)
    {
        using var archive = ZipFile.OpenRead(path);
        return Read(archive, name);
    }

    private static byte[]? Read(ZipArchive archive, string name)
    {
        if (archive.GetEntry(name) is not { Length: > 0 and < 16 << 20 } entry) return null;
        byte[] data = new byte[entry.Length];
        using var stream = entry.Open();
        stream.ReadExactly(data);
        return data;
    }
}
