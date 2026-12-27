using System.Globalization;
using System.Text;
using System.Xml;
using System.Xml.Linq;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Formats;
using PSMultiTools.Core.Library;
using PSMultiTools.Core.Ps5;

namespace PSMultiTools.Core.Packages;

/// <summary>A file that belongs to a package.</summary>
public sealed record PackageFile(string Name, long Size, bool IsFolder = false, bool IsEncrypted = false)
{
    /// <summary>What a screen reader says for the line of the file.</summary>
    public override string ToString() => Name;
}

/// <summary>Text about one version of a game from changeinfo.xml.</summary>
public sealed record VersionNote(string Version, string Text);

/// <summary>
/// Everything that can be read from a package of any console, a folder with a game, a PBP file or a single PARAM.SFO.
/// Methods that read files can be used from several threads.
/// </summary>
public abstract class PackageInfo : IDisposable
{
    private readonly List<DetailRow> details = [];
    private readonly Dictionary<string, PackageFile> byName = new(StringComparer.OrdinalIgnoreCase);

    protected PackageInfo(string path) => Path = System.IO.Path.GetFullPath(path);

    public string Path { get; }

    /// <summary>Null when the file does not tell its console.</summary>
    public ConsoleId? Console { get; protected set; }

    public string ConsoleName => Console switch { null => T("Unknown"), ConsoleId.Vita => "PS Vita", _ => Console.ToString()! };

    /// <summary>Title of the game, else its id, else the file name.</summary>
    public string Title { get; protected set; } = "";

    public string TitleId { get; protected set; } = "";

    public string ContentId { get; protected set; } = "";

    /// <summary>"Game", "Update", "Add-on", "Theme", ...</summary>
    public string Kind { get; protected set; } = "";

    /// <summary>"Retail package", "Fake package", "Debug package", "Folder", ...</summary>
    public string Format { get; protected set; } = "";

    public string Region { get; protected set; } = "";

    public long Size { get; protected set; }

    public SfoFile? Sfo { get; protected set; }

    /// <summary>Text of param.json, for the PS5.</summary>
    public string? Json { get; protected set; }

    public IReadOnlyList<DetailRow> Details => details;

    public IReadOnlyList<PackageFile> Files { get; private set; } = [];

    /// <summary>Says why files are missing in the list, or null.</summary>
    public string? FilesProblem { get; protected set; }

    /// <summary>Something the user should know, for example that the download is incomplete.</summary>
    public string? Warning { get; protected set; }

    /// <summary>True when the files are inside of a package and saving them makes sense.</summary>
    public virtual bool CanSaveFiles => true;

    /// <summary>Opens a package, a folder with a game, a PBP file or a PARAM.SFO.</summary>
    public static PackageInfo Open(string path)
    {
        if (!File.Exists(path) && !Directory.Exists(path)) throw new FileNotFoundException(null, path);
        var kind = FileInspector.Identify(path);
        return kind switch
        {
            FileKind.Ps3Package or FileKind.PspPackage or FileKind.VitaPackage => new NpPackageInfo(path),
            FileKind.Ps4Package => new Ps4PackageInfo(path),
            FileKind.Ps5Package => new Ps5PackageInfo(path),
            FileKind.Ps3Folder or FileKind.PspFolder or FileKind.Ps4Folder or FileKind.Ps5Folder or FileKind.VitaFolder => new FolderInfo(path),
            FileKind.ParamSfo or FileKind.ParamJson => new FolderInfo(path),
            FileKind.Pbp => new PbpInfo(path),
            // The middle parts of split PS5 packages have no header. Their reader says which file to open instead.
            FileKind.Unknown when FileNames.HasExtension(path, ".pkg") => new Ps5PackageInfo(path),
            _ => throw new UserException(T($"{System.IO.Path.GetFileName(path)} is not a package. Open a PKG or PBP file, a PARAM.SFO or the folder of a game.")),
        };
    }

    public PackageFile? Find(string name) => byName.GetValueOrDefault(name);

    /// <summary>A small file, or null when it is missing, encrypted or larger than <paramref name="maxSize"/>.</summary>
    public byte[]? ReadFile(string name, int maxSize = 64 << 20)
    {
        if (Find(name) is not { IsFolder: false, IsEncrypted: false } file || file.Size > maxSize || file.Size == 0) return null;
        using var stream = OpenFile(file);
        byte[] data = new byte[file.Size];
        stream.ReadExactly(data);
        return data;
    }

    /// <summary>Saves files with their folders. Existing files are replaced.</summary>
    public void SaveFiles(IReadOnlyList<PackageFile> files, string targetFolder, Operation operation)
    {
        long total = files.Sum(f => f.Size), done = 0;
        Folders.Create(targetFolder);
        DiskSpace.Require(targetFolder, total);
        foreach (var file in files)
        {
            operation.ThrowIfCancelled();
            string path = FileNames.CombineInside(targetFolder, file.Name);
            if (file.IsFolder) { Folders.Create(path); continue; }
            using var source = OpenFile(file);
            using var output = new OutputFile(path);
            source.CopyBytesTo(output.Stream, file.Size, operation, done, Math.Max(1, total), T($"Saving {file.Name}"));
            output.Commit();
            done += file.Size;
        }
        operation.Report(1, 1);
    }

    /// <summary>The icon as it is stored (PNG or DDS), or null.</summary>
    public virtual byte[]? ReadIcon() => ReadFirst("ICON0.PNG", "icon0.dds");

    /// <summary>The large picture as it is stored, or null.</summary>
    public virtual byte[]? ReadBackground() => ReadFirst("PIC1.PNG", "PIC0.PNG", "PIC2.PNG", "pic1.dds", "pic0.dds");

    /// <summary>Address of a cover for packages whose own pictures cannot be read.</summary>
    public virtual string? CoverUrl => null;

    /// <summary>The pictures that belong to the game. Textures are left out when the same picture is there as PNG.</summary>
    public IReadOnlyList<PackageFile> Pictures()
    {
        var pictures = Files.Where(f => f is { IsFolder: false, IsEncrypted: false, Size: > 0 } && !f.Name.StartsWith("USRDIR/", StringComparison.OrdinalIgnoreCase) && FileNames.HasExtension(f.Name, ".png", ".jpg", ".dds")).ToList();
        pictures.RemoveAll(f => FileNames.HasExtension(f.Name, ".dds") && Find(f.Name[..^4] + ".png") is not null);
        return [.. pictures.OrderBy(f => f.Name.Contains('/')).ThenBy(f => f.Name, StringComparer.OrdinalIgnoreCase)];
    }

    /// <summary>The music of the game (AT3 or AT9), or null.</summary>
    public PackageFile? Sound() => Find("SND0.AT3") ?? Find("snd0.at9");

    public IReadOnlyList<TrophySet> ReadTrophies()
        => [.. Files.Where(f => !f.IsFolder && FileNames.HasExtension(f.Name, ".trp", ".ucp") && !f.Name.Contains("uds", StringComparison.OrdinalIgnoreCase)).Take(50).Select(f => ReadFile(f.Name, 256 << 20)).OfType<byte[]>().Select(TrophySet.TryRead).OfType<TrophySet>()];

    /// <summary>What is new in each version, newest first. English when there are several languages.</summary>
    public IReadOnlyList<VersionNote> ReadChanges()
    {
        if (ReadFirst("changeinfo/changeinfo_01.xml", "changeinfo/changeinfo.xml") is not { } data) return [];
        try
        {
            using var reader = XmlReader.Create(new MemoryStream(data), new XmlReaderSettings { DtdProcessing = DtdProcessing.Prohibit, XmlResolver = null });
            return [.. XDocument.Load(reader).Descendants("changes").Select(c => new VersionNote(c.Attribute("app_ver")?.Value ?? "", c.Value.Trim())).Where(c => c.Text.Length > 0).OrderByDescending(c => c.Version, StringComparer.Ordinal)];
        }
        catch (XmlException) { return []; }
    }

    /// <summary>True for formats that contain a checksum of the complete file.</summary>
    public virtual bool CanVerify => false;

    /// <summary>Compares the package with the checksum it contains. Null when it has none.</summary>
    public virtual bool? Verify(Operation operation) => null;

    public virtual void Dispose() => GC.SuppressFinalize(this);

    protected abstract Stream OpenFile(PackageFile file);

    protected void SetFiles(IEnumerable<PackageFile> files)
    {
        Files = [.. files];
        foreach (var file in Files) byName.TryAdd(file.Name, file);
    }

    protected void Add(string label, string? value)
    {
        if (!string.IsNullOrWhiteSpace(value)) details.Add(new DetailRow(label, value.Trim()));
    }

    /// <summary>Fills title, ids and the rows that all consoles share. Called after the console is known.</summary>
    protected void Describe(SfoFile? sfo)
    {
        Sfo = sfo;
        if (sfo is not null)
        {
            Title = OneLine(sfo.Text("TITLE"));
            if (TitleId.Length == 0) TitleId = sfo.Text("TITLE_ID") is { Length: > 0 } id ? id : sfo.Text("DISC_ID");
            if (ContentId.Length == 0) ContentId = sfo.Text("CONTENT_ID");
            if (Kind.Length == 0) Kind = SfoKeys.CategoryName(sfo.Text("CATEGORY"), Console);
        }
        if (Region.Length == 0) Region = PackageRegions.Of(ContentId, TitleId);
        string shown = Title;
        if (Title.Length == 0) Title = TitleId.Length > 0 ? TitleId : System.IO.Path.GetFileNameWithoutExtension(Path.TrimEnd(System.IO.Path.DirectorySeparatorChar));

        Add(T("Title"), shown);
        Add(T("Title ID"), TitleId);
        Add(T("Content ID"), ContentId);
        Add(T("Console"), ConsoleName);
        Add(T("Type"), T(Kind));
        Add(T("Format"), T(Format));
        Add(T("Region"), T(Region));
    }

    /// <summary>Rows with values of the PARAM.SFO.</summary>
    protected void DescribeValues(string firmware = "")
    {
        if (Sfo is not { } sfo) { Add(T("Required firmware"), firmware); return; }
        string category = sfo.Text("CATEGORY");
        if (category.Length > 0) Add(T("Category"), SfoKeys.CategoryName(category, Console) is var name && name != category ? $"{name} ({category})" : category);
        Add(T("Version"), sfo.Text("VERSION") is { Length: > 0 } version ? version : sfo.Text("DISC_VERSION"));
        Add(T("App version"), sfo.Text("APP_VER"));
        Add(T("Required firmware"), SfoKeys.Firmware(sfo) is { Length: > 0 } own ? own : firmware);
        foreach (string key in new[] { "PARENTAL_LEVEL", "APP_TYPE", "RESOLUTION", "SOUND_FORMAT", "ATTRIBUTE", "BOOTABLE", "REGION", "NP_COMMUNICATION_ID", "DOWNLOAD_DATA_SIZE" })
            if (sfo.Find(key) is { } entry && SfoKeys.Find(key, Console) is { } info) Add(key == "REGION" ? T("Allowed regions") : info.Label, SfoKeys.Describe(entry, sfo));

        var tool = PublishingInfo(sfo.Text("PUBTOOLINFO"));
        Add(T("Build date"), tool.GetValueOrDefault("c_date") is { } date ? DateText(date) : null);
        Add(T("SDK version"), tool.GetValueOrDefault("sdk_ver") is { } sdk && SfoKeys.TryParseVersion(sdk, out uint value) ? SfoKeys.VersionText(value) : null);
        Add(T("Storage type"), tool.GetValueOrDefault("st_type"));
        Add(T("Languages"), ListOf(sfo.Entries.Where(e => e.Key.StartsWith("TITLE_", StringComparison.Ordinal)).Select(e => SfoKeys.LanguageOf(e.Key)).OfType<string>()));
    }

    protected void DescribeSize(long expected)
    {
        Add(T("Size"), T($"{ByteSize.Format(Size)} ({Size.ToString("N0", CultureInfo.CurrentCulture)} bytes)"));
        if (expected <= Size) return;
        Add(T("Complete size"), T($"{ByteSize.Format(expected)} ({expected.ToString("N0", CultureInfo.CurrentCulture)} bytes)"));
        Warning = T($"The file is incomplete: {ByteSize.Format(expected - Size)} is missing at the end. Download or copy it again.");
    }

    /// <summary>"c_date=20200101,sdk_ver=07508000" as pairs.</summary>
    internal static Dictionary<string, string> PublishingInfo(string text)
    {
        var pairs = new Dictionary<string, string>(StringComparer.Ordinal);
        foreach (string part in text.Split(',', StringSplitOptions.TrimEntries))
            if (part.Split('=', 2) is [var key, var value]) pairs.TryAdd(key, value);
        return pairs;
    }

    /// <summary>20200131 becomes 2020-01-31.</summary>
    internal static string DateText(string digits)
        => DateOnly.TryParseExact(digits, "yyyyMMdd", CultureInfo.InvariantCulture, DateTimeStyles.None, out var date) ? date.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture) : digits;

    protected static string OneLine(string text) => string.Join(' ', text.Split(['\r', '\n', '\t', ' '], StringSplitOptions.RemoveEmptyEntries));

    private byte[]? ReadFirst(params ReadOnlySpan<string> names)
    {
        foreach (string name in names) if (ReadFile(name) is { } data) return data;
        return null;
    }
}

/// <summary>PKG of PS3, PSP and PS Vita.</summary>
internal sealed class NpPackageInfo : PackageInfo
{
    private const string Program = "USRDIR/CONTENT/EBOOT.PBP";
    private readonly NpPackage package;
    private readonly Dictionary<string, (long Offset, long Size)> programParts = [];

    public NpPackageInfo(string path) : base(path)
    {
        package = NpPackage.Open(path);
        Console = package.Platform switch { NpPlatform.Ps3 => ConsoleId.PS3, NpPlatform.Psp => ConsoleId.PSP, NpPlatform.Vita => ConsoleId.Vita, _ => null };
        (ContentId, TitleId, Size, FilesProblem) = (package.ContentId, package.TitleId, package.Size, package.FilesProblem);
        Format = package.IsDebug ? Mark("Debug package") : Mark("Retail package");

        var files = package.Entries.Select(e => new PackageFile(e.Name, e.Size, e.IsFolder)).ToList();
        // Packages of PSP games may have their pictures only inside of the program.
        if (package.Find("ICON0.PNG") is null && package.OpenFile(Program) is { } program)
        {
            using (program)
                foreach (var (name, offset, size) in PbpFile.PartsOf(program).Where(p => !p.Name.StartsWith("DATA", StringComparison.Ordinal) && package.Find(p.Name) is null))
                {
                    programParts[name] = (offset, size);
                    files.Add(new PackageFile(name, size));
                }
        }
        SetFiles(files);
        var sfo = package.ReadSfo() ?? (ReadFile("PARAM.SFO") is { } data ? SfoFile.TryParse(data) : null);
        Kind = KindOf(package, sfo?.Text("CATEGORY") ?? "");
        Describe(sfo);
        DescribeSize(package.ExpectedSize);
        DescribeValues(package.SystemVersion);
        if (package.ContentType == 6 && package.Data(6) is { } disc) Add(T("PS1 disc ID"), Encoding.ASCII.GetString(disc).TrimEnd('\0'));
        Add(T("License"), package.DrmType switch { 0 => "", 1 => T("Online license"), 2 => T("License for this console"), 3 => T("None needed"), 0x0D => T("Free license"), _ => T($"Type {package.DrmType}") });
        Add(T("Content type"), $"0x{package.ContentType:X2}");
        if (package.Entries.Count > 0) Add(T("Files"), ListOf([Counts.Files(package.Entries.Count(e => !e.IsFolder)), Counts.Folders(package.Entries.Count(e => e.IsFolder))]));
    }

    public override string? CoverUrl => Console == ConsoleId.Vita && TitleId.Length > 0 ? $"{App.AppInfo.CoversUrl}PSVita/{Uri.EscapeDataString(TitleId)}.png" : null;

    public override bool CanVerify => true;

    public override bool? Verify(Operation operation) => package.Verify(operation);

    public override void Dispose()
    {
        package.Dispose();
        base.Dispose();
    }

    protected override Stream OpenFile(PackageFile file) => programParts.TryGetValue(file.Name, out var part) ? new RangeStream(package.OpenFile(Program)!, part.Offset, part.Size) : package.OpenFile(file.Name)!;

    /// <summary>The names that PSN_get_pkg_info gave these numbers.</summary>
    private static string KindOf(NpPackage package, string category) => package.ContentType switch
    {
        0x04 or 0x0B => package.IsUpdate || package.Data(0x0B) is not null ? Mark("Update") : Mark("Add-on"),
        0x05 or 0x13 or 0x14 => package.IsUpdate ? Mark("Update") : Mark("Game"),
        0x01 or 0x06 => Mark("PS1 classic"),
        0x07 or 0x0E or 0x0F or 0x10 => category switch { "PG" => Mark("Update"), "MG" => Mark("Add-on"), _ => package.ContentType switch { 0x0F => Mark("PSP mini"), 0x10 => Mark("NEOGEO game"), _ => Mark("Game") } },
        0x09 or 0x1F => Mark("Theme"),
        0x0D => Mark("Avatar"),
        0x12 => Mark("PS2 classic"),
        0x15 => category.StartsWith("gp", StringComparison.Ordinal) ? Mark("Update") : Mark("Game"),
        0x16 => Mark("Add-on"),
        0x17 => Mark("LiveArea"),
        0x18 or 0x1D => Mark("PlayStation Mobile game"),
        _ => Mark("Other"),
    };
}

/// <summary>PKG of the PS4.</summary>
internal sealed class Ps4PackageInfo : PackageInfo
{
    private readonly Ps4Package package;

    public Ps4PackageInfo(string path) : base(path)
    {
        package = Ps4Package.Open(path);
        Console = ConsoleId.PS4;
        (ContentId, TitleId, Size) = (package.ContentId, package.TitleId, package.Size);
        Format = package.IsFake ? Mark("Fake package") : Mark("Retail package");
        Kind = package.IsTheme ? Mark("Theme") : package.Kind;
        SetFiles(package.Entries.Where(e => !e.Name.StartsWith('.')).Select(e => new PackageFile(e.Name, e.Size, IsEncrypted: e.IsEncrypted)));
        FilesProblem = T("Only the details of the package are listed. The program files are in an encrypted image.");
        Describe(package.ReadSfo());
        DescribeSize(package.ExpectedSize);
        DescribeValues();
        if (Details.All(d => d.Label != T("Build date"))) Add(T("Tool date"), package.ToolDate?.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture));
        if (Sfo?.Number("PUBTOOLVER") is { } tool) Add(T("Tool version"), SfoKeys.VersionText((uint)tool));
        Add(T("Content type"), $"0x{package.ContentType:X2}{(package.IsDeltaPatch ? $" ({T("differences only")})" : "")}");
        Add(T("Program image"), ByteSize.Format(package.ImageSize));
    }

    public override void Dispose()
    {
        package.Dispose();
        base.Dispose();
    }

    protected override Stream OpenFile(PackageFile file) => new MemoryStream(package.ReadEntry(package.Find(file.Name)!));
}

/// <summary>PKG of the PS5: complete images and metadata packages.</summary>
internal sealed class Ps5PackageInfo : PackageInfo
{
    private readonly Ps5Package package;

    public Ps5PackageInfo(string path) : base(path)
    {
        package = Ps5Package.Open(path);
        Console = ConsoleId.PS5;
        (ContentId, TitleId, Size, Region, Kind, Json) = (package.ContentId, package.TitleId, package.Size, package.Region, package.Kind, package.ParamJson);
        Format = package.Type switch { Ps5PackageType.Metadata => Mark("Metadata package (_sc.pkg)"), Ps5PackageType.Debug => package.IsFakeSigned ? Mark("Fake-signed package") : Mark("Debug package"), _ => Mark("Retail package") };
        SetFiles(package.Entries.Where(e => !e.Name.StartsWith('.')).Select(e => new PackageFile(e.Name, e.Size, IsEncrypted: e.IsEncrypted)));
        FilesProblem = package.IsImage ? T("Only the details of the package are listed. The program files are in an encrypted image.") : null;
        Warning = package.ParamError;
        Title = OneLine(package.Title);
        Describe(null);
        DescribeSize(0);
        if (package.Param is { } param) Ps5Details.Add(param, Add);
        Add(T("Content type"), $"0x{package.Types.Content:X2}");
        if (package.IsImage) Add(T("Program image"), ByteSize.Format(package.Image.Size));
        if (package.MetadataPath != package.Path) Add(T("Details from"), System.IO.Path.GetFileName(package.MetadataPath));
    }

    public override byte[]? ReadIcon() => package.ReadIcon();

    public override byte[]? ReadBackground() => package.ReadBackground();

    public override void Dispose()
    {
        package.Dispose();
        base.Dispose();
    }

    protected override Stream OpenFile(PackageFile file) => new MemoryStream(package.Read(package.Find(file.Name)!));
}

/// <summary>EBOOT.PBP of the PSP.</summary>
internal sealed class PbpInfo : PackageInfo
{
    private readonly FileStream stream;
    private readonly Dictionary<string, long> offsets = [];

    public PbpInfo(string path) : base(path)
    {
        stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read);
        Console = ConsoleId.PSP;
        Size = stream.Length;
        Format = Mark("PBP file");
        var parts = PbpFile.PartsOf(stream);
        if (parts.Count == 0) { stream.Dispose(); throw new UserException(T($"{System.IO.Path.GetFileName(path)} is a damaged PBP file.")); }
        foreach (var (name, offset, _) in parts) offsets[name] = offset;
        SetFiles(parts.Select(p => new PackageFile(p.Name, p.Size)));
        Describe(ReadFile("PARAM.SFO") is { } sfo ? SfoFile.TryParse(sfo) : null);
        DescribeSize(0);
        DescribeValues();
    }

    public override void Dispose()
    {
        stream.Dispose();
        base.Dispose();
    }

    protected override Stream OpenFile(PackageFile file) => new RangeStream(File.OpenRead(Path), offsets[file.Name], file.Size);
}

/// <summary>A folder with a game of any console, or a single PARAM.SFO or param.json with the files next to it.</summary>
internal sealed class FolderInfo : PackageInfo
{
    private readonly string root;

    public FolderInfo(string path) : base(path)
    {
        bool isFile = File.Exists(path);
        root = isFile ? System.IO.Path.GetDirectoryName(Path)! : FindDetails(Path);
        string? json = isFile ? (FileNames.HasExtension(path, ".json") ? Path : null) : Existing("param.json");
        string? sfo = isFile ? (json is null ? Path : null) : Existing("PARAM.SFO");
        SetFiles(Enumerate().Select(f => new PackageFile(System.IO.Path.GetRelativePath(root, f).Replace('\\', '/'), ByteSize.OfFile(f))));

        if (json is not null)
        {
            Json = File.ReadAllText(json);
            Console = ConsoleId.PS5;
            var param = Ps5ParamInfo.Parse(Json);
            (TitleId, ContentId, Kind, Region) = (param.TitleId, param.ContentId, param.CategoryText, Ps5ParamInfo.RegionOf(param.ContentId));
            Title = OneLine(param.Title);
            Format = isFile ? "param.json" : Mark("Folder");
            Describe(null);
            Ps5Details.Add(param, Add);
        }
        else
        {
            var file = sfo is null ? null : SfoFile.Load(sfo);
            Console = file?.Console;
            Format = isFile ? "PARAM.SFO" : Mark("Folder");
            Describe(file);
            DescribeValues();
        }
        Add(T("Folder"), isFile ? root : Path);
    }

    public override bool CanSaveFiles => false;

    protected override Stream OpenFile(PackageFile file) => File.OpenRead(System.IO.Path.Combine(root, file.Name));

    /// <summary>The part of a game that holds PARAM.SFO, pictures and music.</summary>
    private static string FindDetails(string folder)
        => new[] { "PS3_GAME", "PSP_GAME", "sce_sys" }.Select(n => System.IO.Path.Combine(folder, n)).FirstOrDefault(Directory.Exists) ?? folder;

    private string? Existing(string name) => Directory.EnumerateFiles(root, name, FileNames.TopFiles).FirstOrDefault();

    /// <summary>Files next to the parameters and in the folders with trophies, changes and pictures. The game itself is not searched.</summary>
    private IEnumerable<string> Enumerate()
    {
        string[] wanted = ["TROPDIR", "trophy", "trophy2", "changeinfo", "keymap_rp", "livearea"];
        var folders = Directory.EnumerateDirectories(root).Where(d => wanted.Contains(System.IO.Path.GetFileName(d), StringComparer.OrdinalIgnoreCase));
        return Directory.EnumerateFiles(root, "*", FileNames.TopFiles).Concat(folders.SelectMany(d => FolderTree.Paths(d)));
    }
}

/// <summary>Rows with values of a PS5 param.json.</summary>
internal static class Ps5Details
{
    public static void Add(Ps5ParamInfo param, Action<string, string?> add)
    {
        add(T("Version"), param.ContentVersion);
        add(T("Master version"), param.MasterVersion);
        add(T("Required firmware"), param.RequiredFirmware is { Length: > 0 } firmware ? Short(firmware) : T("Any"));
        add(T("SDK version"), Short(Ps5ParamInfo.FirmwareText(param.SdkVersion)));
        add(T("License"), JsonParamKeys.LicenseName(param.DrmType));
        add(T("Concept ID"), param.ConceptId);
        if (param.Root["pubtools"] is System.Text.Json.Nodes.JsonObject tools)
        {
            add(T("Build date"), tools["creationDate"]?.ToString());
            add(T("Tool version"), tools["toolVersion"]?.ToString());
        }
        if (param.Root["localizedParameters"] is System.Text.Json.Nodes.JsonObject languages)
            add(T("Languages"), ListOf(languages.Where(l => l.Value is System.Text.Json.Nodes.JsonObject).Select(l => LanguageName(l.Key)).Order(StringComparer.CurrentCulture)));
    }

    /// <summary>"06.50" becomes "6.50", as for the other consoles.</summary>
    private static string Short(string version) => version is ['0', not '.', ..] ? version[1..] : version;

    private static string LanguageName(string code)
    {
        if (Ps5.JsonRegions.LanguageName(code) is var known && known != code) return known;
        try { return CultureInfo.GetCultureInfo(code).DisplayName; }
        catch (CultureNotFoundException) { return code; }
    }
}
