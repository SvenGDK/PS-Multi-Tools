using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Formats;
using PSMultiTools.Core.Packages;

namespace PSMultiTools.Core.Library;

/// <summary>A package or an extracted application of the PS4.</summary>
public sealed class Ps4Backup : LibraryItem
{
    public string ContentId { get; init; } = "";

    public bool IsPackage => Format == "PKG";
}

/// <summary>Finds packages and application folders of the PS4.</summary>
public static class Ps4LibraryScanner
{
    public static void Scan(string folder, ILibrarySink sink, Operation operation, int threads = 4)
        => BackupWalk.Read(BackupWalk.Find(folder, IsApplication, [".pkg"], operation), threads, p => Read(p, operation.Token), sink, operation);

    private static bool IsApplication(string folder) => BackupWalk.FileIn(folder, "sce_sys", "param.sfo") is not null;

    /// <summary>Reads one package or folder. Null for backups of other consoles in folders.</summary>
    internal static Ps4Backup? Read(string path, CancellationToken token)
    {
        if (Directory.Exists(path)) return ReadFolder(path, token);
        var kind = FileInspector.Identify(path);
        if (kind == FileKind.Ps4Package) return ReadPackage(path);
        // Only the first file of a split package has a header.
        if (kind == FileKind.Unknown && FirstPartOf(path) is not null) return null;
        throw new UserException(kind == FileKind.Unknown ? T("This is not a package.") : T($"{FileInspector.Describe(kind)}, not a PS4 package."));
    }

    private static Ps4Backup ReadPackage(string path)
    {
        using var package = Ps4Package.Open(path);
        var sfo = package.ReadSfo() ?? new SfoFile();
        var item = new Ps4Backup
        {
            Path = path, Format = "PKG", ContentId = package.ContentId, Id = package.TitleId, Title = TitleOf(sfo, Path.GetFileNameWithoutExtension(path)), Size = package.Size,
            Group = GroupOf(sfo.Text("CATEGORY")), Cover = package.ReadEntry("icon0.png"),
        };
        AddTexts(item, sfo);
        item.AddDetail(T("Package"), package.IsTheme ? T("Theme") : package.IsFake ? T("Fake package") : T("Retail package"));
        item.AddDetail(T("Folder"), Path.GetFileName(Path.GetDirectoryName(path)));
        if (!package.IsComplete) item.Note = FirstPartOf(path) is not null ? T("This package consists of several files. The PKG sender joins them while it sends. Merge the parts before you extract the package.") : T($"The package is incomplete. {ByteSize.Format(package.ExpectedSize - package.Size)} is missing.");

        string? picture = new[] { "pic1.png", "pic0.png" }.FirstOrDefault(n => package.Find(n) is { IsEncrypted: false });
        if (picture is not null) item.LoadBackground = _ => Task.FromResult(ReadEntry(path, picture));
        if (package.Find("snd0.at9") is { IsEncrypted: false }) item.LoadSound = _ => Task.FromResult(ReadEntry(path, "snd0.at9") is { } sound ? SoundCache.Save(sound, ".at9") : null);
        return item;
    }

    private static Ps4Backup? ReadFolder(string path, CancellationToken token)
    {
        var sfo = SfoFile.Load(BackupWalk.FileIn(path, "sce_sys", "param.sfo")!);
        // PS Vita applications look the same and are often stored in the same place.
        if (sfo.Console is not (ConsoleId.PS4 or null)) return null;
        var item = new Ps4Backup
        {
            Path = path, ContentId = sfo.Text("CONTENT_ID"), Id = sfo.Text("TITLE_ID"), Title = TitleOf(sfo, Path.GetFileName(path)), Size = ByteSize.OfFolder(path, token),
            Group = GroupOf(sfo.Text("CATEGORY")), Cover = BackupWalk.FileIn(path, "sce_sys", "icon0.png") is { } icon ? File.ReadAllBytes(icon) : null,
        };
        AddTexts(item, sfo);
        item.AddDetail(T("Folder"), Path.GetFileName(path));
        if (BackupWalk.FileIn(path, "eboot.bin") is null && item.Group == "Games") item.Note = T("The program file eboot.bin is missing.");
        if ((BackupWalk.FileIn(path, "sce_sys", "pic1.png") ?? BackupWalk.FileIn(path, "sce_sys", "pic0.png")) is { } picture) item.LoadBackground = async t => await File.ReadAllBytesAsync(picture, t).ConfigureAwait(false);
        if (BackupWalk.FileIn(path, "sce_sys", "snd0.at9") is { } sound) item.LoadSound = _ => Task.FromResult<string?>(sound);
        return item;
    }

    private static void AddTexts(Ps4Backup item, SfoFile sfo)
    {
        item.AddDetail(T("Content ID"), item.ContentId);
        item.AddDetail(T("Region"), T(TitleTexts.ContentIdRegion(item.ContentId)));
        item.AddDetail(T("Category"), TitleTexts.Ps4Category(sfo.Text("CATEGORY")));
        item.AddDetail(T("Size"), ByteSize.Format(item.Size));
        item.AddDetail(T("Version"), TitleTexts.Version(sfo.Text("VERSION")));
        item.AddDetail(T("App version"), TitleTexts.Version(sfo.Text("APP_VER")));
        item.AddDetail(T("Firmware"), TitleTexts.Ps4Firmware(sfo.Number("SYSTEM_VER")) is { Length: > 0 } firmware ? T($"{firmware} or newer") : "");
    }

    private static string TitleOf(SfoFile sfo, string fallback) => TitleTexts.OneLine(sfo.Text("TITLE")) is { Length: > 0 } title ? title : fallback;

    /// <summary>The filters are those of earlier versions: games, updates, add-ons and the rest.</summary>
    private static string GroupOf(string category) => category switch
    {
        "gd" or "gdO" => Mark("Games"),
        "gp" => Mark("Updates"),
        "ac" => Mark("Add-ons"),
        _ => Mark("Others"),
    };

    private static byte[]? ReadEntry(string path, string name)
    {
        using var package = Ps4Package.Open(path);
        return package.ReadEntry(name);
    }

    /// <summary>"game_0.pkg" for "game_3.pkg" when it exists.</summary>
    private static string? FirstPartOf(string path)
    {
        string name = Path.GetFileNameWithoutExtension(path);
        int cut = name.LastIndexOf('_');
        if (cut <= 0 || cut == name.Length - 1 || !name.AsSpan(cut + 1).ContainsOnlyDigits()) return null;
        string first = Path.Combine(Path.GetDirectoryName(path)!, name[..cut] + "_0.pkg");
        return File.Exists(first) ? first : null;
    }

    extension(ReadOnlySpan<char> text)
    {
        private bool ContainsOnlyDigits()
        {
            foreach (char c in text) if (!char.IsAsciiDigit(c)) return false;
            return true;
        }
    }
}

/// <summary>Sounds from packages and disc images as files, because the player needs a file.</summary>
internal static class SoundCache
{
    public static string Save(byte[] sound, string extension)
    {
        string file = Path.Combine(AppPaths.CacheFolder("Sound"), $"{Checksums.Crc32(sound):x8}{extension}");
        if (!File.Exists(file)) OutputFile.WriteAllBytes(file, sound);
        return file;
    }
}
