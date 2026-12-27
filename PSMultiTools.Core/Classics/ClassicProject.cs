using System.Text;
using System.Text.RegularExpressions;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Discs;
using PSMultiTools.Core.Formats;
using PSMultiTools.Core.Imaging;

namespace PSMultiTools.Core.Classics;

/// <summary>A PS1, PS2 or PSP game with everything that belongs into its PS4 package.</summary>
public sealed partial class ClassicProject
{
    private const string AppVersion = "01.00";

    /// <summary>
    /// Files of an emulator folder that do not go into a package: the packaging tool creates them, or they belong to another title.
    /// </summary>
    private static readonly string[] Generated =
    [
        "sce_sys/param.sfo", "sce_sys/keystone", "sce_sys/app/", "sce_sys/playgo-chunk.dat", "sce_sys/playgo-chunk.sha", "sce_sys/playgo-manifest.xml", "sce_sys/license.dat", "sce_sys/license.info",
        "sce_sys/selfinfo.dat", "sce_sys/imageinfo.dat", "sce_sys/target-deltainfo.dat", "sce_sys/origin-deltainfo.dat", "sce_sys/psreserved.dat", "sce_sys/pubtoolinfo.dat", "sce_sys/disc_info.dat",
        "sce_discmap.plt", "sce_discmap_patch.plt", "data/", "image/",
    ];

    public required ClassicEmulator Emulator { get; init; }

    public ClassicConsole Console => Emulator.Console;

    /// <summary>Name in the menu of the console.</summary>
    public required string Title { get; init; }

    /// <summary>Four letters and five digits, for example "SLUS20002". Packages with the same id replace each other.</summary>
    public required string TitleId { get; init; }

    /// <summary>Disc images in the order of the discs.</summary>
    public required IReadOnlyList<string> Discs { get; init; }

    /// <summary>Id on the first disc, for example "SLUS-20002". PS2 configuration files are named like this. "" takes the title ID.</summary>
    public string GameId { get; init; } = "";

    /// <summary>Any picture. Null keeps the picture of the emulator.</summary>
    public byte[]? Icon { get; init; }

    /// <summary>Any picture, shown behind the menu and while the game starts. Null keeps the picture of the emulator.</summary>
    public byte[]? Background { get; init; }

    public PictureMode PictureMode { get; init; } = PictureMode.Fill;

    public Ps1Settings Ps1 { get; init; } = new();
    public Ps2Settings Ps2 { get; init; } = new();
    public PspSettings Psp { get; init; } = new();

    /// <summary>Lua script for a PS1 or PS2 game.</summary>
    public byte[]? Script { get; init; }

    /// <summary>PS2: settings of the PS2 emulator of the PS3.</summary>
    public byte[]? Ps3Settings { get; init; }

    /// <summary>PS2: Lua script with a widescreen patch.</summary>
    public string? Widescreen { get; init; }

    /// <summary>PS2: content of a memory card with checksums, see <see cref="Ps2MemoryCard"/>.</summary>
    public byte[]? MemoryCard { get; init; }

    /// <summary>PSP: replace an encrypted EBOOT.BIN by its decrypted version.</summary>
    public bool DecryptProgram { get; init; } = true;

    /// <summary>What may not work in the finished package, or null. Known after <see cref="CollectFilesAsync"/>.</summary>
    public string? Warning { get; private set; }

    /// <summary>Largest number of discs the emulators can handle.</summary>
    public static int MaxDiscs(ClassicConsole console) => console switch { ClassicConsole.Ps1 => 4, ClassicConsole.Ps2 => 5, _ => 1 };

    public string ContentId => $"UP9000-{TitleId}_00-" + Console switch { ClassicConsole.Ps1 => TitleId + "PS1FPKG", ClassicConsole.Psp => TitleId + "PSPFPKG", _ => Ps2Id.Replace("-", "", StringComparison.Ordinal) + "0000001" };

    /// <summary>File name as the publishing tools write it.</summary>
    public string PackageName => $"{ContentId}-A0100-V0100.pkg";

    private string Ps2Id => IdPattern().IsMatch(GameId.Replace("-", "", StringComparison.Ordinal)) ? GameId : TitleId.Insert(4, "-");

    /// <summary>Says what is wrong with a title ID, or null.</summary>
    public static string? CheckTitleId(string id) => IdPattern().IsMatch(id) ? null : T("The title ID needs four capital letters and five digits, for example SLUS20002.");

    /// <summary>Says what is wrong with a title, or null.</summary>
    public static string? CheckTitle(string title) => title.Trim().Length == 0 ? T("Enter a title.") : Encoding.UTF8.GetByteCount(title) > 127 ? T("The title is too long. It can have up to 127 bytes. Letters outside of A to Z need more than one byte.") : null;

    /// <summary>Puts the files together. Large files are only listed here, they are read when the package is written.</summary>
    public async Task<IReadOnlyList<PackageFile>> CollectFilesAsync(Operation operation)
    {
        if ((CheckTitle(Title) ?? CheckTitleId(TitleId)) is { } problem) throw new UserException(problem);
        if (Discs.Count == 0 || Discs.Count > MaxDiscs(Console)) throw new UserException(T($"The emulator needs 1 to {MaxDiscs(Console)} discs."));
        operation.Begin(T("Collecting the files"));

        var files = new SortedDictionary<string, PackageFile>(StringComparer.OrdinalIgnoreCase);
        void Add(PackageFile file) => files[file.Path] = file;
        foreach (string file in FolderTree.Paths(Emulator.Folder))
        {
            string path = Path.GetRelativePath(Emulator.Folder, file).Replace('\\', '/');
            bool isPicture = path.StartsWith("sce_sys/", StringComparison.OrdinalIgnoreCase) && path.EndsWith(".dds", StringComparison.OrdinalIgnoreCase);
            if (!isPicture && !Generated.Any(g => g.EndsWith('/') ? path.StartsWith(g, StringComparison.OrdinalIgnoreCase) : path.Equals(g, StringComparison.OrdinalIgnoreCase))) Add(PackageFile.FromDisk(path, file));
        }
        AddLegalNotice();
        if (Icon is not null) Add(PackageFile.FromBytes("sce_sys/icon0.png", Pictures.ToPng(Icon, 512, 512, PictureMode, withoutTransparency: true)));
        if (Background is not null)
        {
            // pic1 is shown in the menu, pic0 while the game starts.
            byte[] picture = Pictures.ToPng(Background, 1920, 1080, PictureMode, withoutTransparency: true);
            Add(PackageFile.FromBytes("sce_sys/pic1.png", picture));
            Add(PackageFile.FromBytes("sce_sys/pic0.png", picture));
        }
        Add(PackageFile.FromBytes("sce_sys/param.sfo", CreateSfo().ToBytes()));
        switch (Console)
        {
            case ClassicConsole.Ps1: AddPs1(Add, operation); break;
            case ClassicConsole.Ps2: AddPs2(Add, files.ContainsKey, operation); break;
            default: await AddPspAsync(Add, operation).ConfigureAwait(false); break;
        }
        return [.. files.Values];

        void AddLegalNotice()
        {
            // The PS2 emulators come without this module. The original tool adds it to every package.
            const string Module = "sce_sys/about/right.sprx";
            if (files.ContainsKey(Module) || Path.GetDirectoryName(Path.TrimEndingDirectorySeparator(Emulator.Folder)) is not { } parent) return;
            string? other = new[] { ClassicEmulator.Ps1Name, ClassicEmulator.PspName }.Select(n => Path.Combine(parent, n, Module)).FirstOrDefault(File.Exists);
            if (other is not null) Add(PackageFile.FromDisk(Module, other));
        }
    }

    /// <summary>The parameters that earlier versions wrote. SYSTEM_VER 0 lets the package run on every firmware.</summary>
    internal SfoFile CreateSfo()
    {
        var sfo = new SfoFile();
        sfo.Set("APP_TYPE", 1);
        sfo.Set("APP_VER", AppVersion, 8);
        sfo.Set("ATTRIBUTE", 0);
        sfo.Set("CATEGORY", "gd", 4);
        sfo.Set("CONTENT_ID", ContentId, 48);
        sfo.Set("DOWNLOAD_DATA_SIZE", 0);
        sfo.Set("FORMAT", "obs", 4);
        sfo.Set("PARENTAL_LEVEL", 5);
        if (Console == ClassicConsole.Ps2) sfo.Set("REMOTE_PLAY_KEY_ASSIGN", 0);
        sfo.Set("SYSTEM_VER", 0);
        sfo.Set("TITLE", Title.Trim(), 128);
        sfo.Set("TITLE_ID", TitleId, 12);
        sfo.Set("VERSION", AppVersion, 8);
        return sfo;
    }

    private void AddPs1(Action<PackageFile> add, Operation operation)
    {
        for (int i = 0; i < Discs.Count; i++)
        {
            string name = $"disc{i + 1}";
            var disc = Ps1Disc.Open(Discs[i], name + ".bin");
            operation.Log(T($"Disc {i + 1}: {ListOf([Path.GetFileName(Discs[i]), T(disc.Tracks, $"{disc.Tracks} track", $"{disc.Tracks} tracks"), ByteSize.Format(disc.Size)])}"));
            add(disc.SingleFile is { } file ? PackageFile.FromDisk($"data/{name}.bin", file) : PackageFile.FromStream($"data/{name}.bin", disc.Size, disc.OpenRead));
            add(PackageFile.FromBytes($"data/{name}.cue", Encoding.UTF8.GetBytes(disc.CueSheet)));
            add(PackageFile.FromBytes($"data/{name}.toc", disc.Toc));
        }
        var settings = Ps1 with { ScriptId = Script is null ? null : TitleId };
        if (Script is not null) add(PackageFile.FromBytes($"scripts/{TitleId}.lua", Script));
        add(PackageFile.FromBytes("config-title.txt", Encoding.UTF8.GetBytes(settings.ToText(Discs.Count))));
    }

    private void AddPs2(Action<PackageFile> add, Func<string, bool> exists, Operation operation)
    {
        for (int i = 0; i < Discs.Count; i++)
        {
            string path = Discs[i], target = $"image/disc{i + 1:00}.iso";
            var (data, format) = DiscImage.OpenSectors(path);
            long size = data.Length;
            data.Dispose();
            operation.Log(T($"Disc {i + 1}: {Path.GetFileName(path)}, {format}, {ByteSize.Format(size)}"));
            add(format == "ISO" ? PackageFile.FromDisk(target, path) : PackageFile.FromStream(target, size, () => DiscImage.OpenSectors(path).Data));
        }
        foreach (string folder in new[] { AppPaths.Tool("PS4", "lua_include"), Path.Combine(Emulator.Folder, "..", "..", "lua_include") }.Where(Directory.Exists))
            foreach (string file in Directory.EnumerateFiles(folder, "*.lua", FileNames.TopFiles))
                if (!exists($"lua_include/{Path.GetFileName(file)}")) add(PackageFile.FromDisk($"lua_include/{Path.GetFileName(file)}", file));

        if (Script is not null) add(PackageFile.FromBytes($"patches/{Ps2Id}_config.lua", Script));
        if (Ps3Settings is not null) add(PackageFile.FromBytes($"patches/{Ps2Id}_lopnor.cfgbin", Ps3Settings));
        if (Widescreen is not null) add(PackageFile.FromBytes($"trophy_data/{Ps2Id}_trophies.lua", Encoding.UTF8.GetBytes(Widescreen)));
        string scripts = (Script is null ? "" : Encoding.UTF8.GetString(Script)) + "\n" + Widescreen;
        string[] missing = [.. LoadedScript().Matches(scripts).Select(m => m.Groups[1].Value + ".lua").Distinct().Where(n => !exists("lua_include/" + n))];
        if (missing.Length > 0) Warning = T($"The Lua script loads {ListOf(missing)}, but this emulator does not have it. Put it into {AppPaths.Tool("PS4", "lua_include")} and create the package again.");

        // The emulator formats new memory cards with this file.
        if (MemoryCard is not null) add(PackageFile.FromBytes("formatted.card", MemoryCard));
        string config = Ps2.ToText(Ps2Id, Discs.Count, Script is not null || Ps3Settings is not null, Ps3Settings is not null, Widescreen is not null, Emulator.Knows);
        add(PackageFile.FromBytes("config-emu-ps4.txt", Encoding.UTF8.GetBytes(config)));
    }

    private async Task AddPspAsync(Action<PackageFile> add, Operation operation)
    {
        var disc = PspDisc.Open(Discs[0]);
        operation.Log(T($"Disc: {Path.GetFileName(Discs[0])}, {ByteSize.Format(disc.Size)}"));
        if (disc.Program is null) operation.Log(T("The image has no EBOOT.BIN. The game may not start."));
        else if (disc.IsEncrypted && DecryptProgram) await disc.DecryptProgramAsync(operation).ConfigureAwait(false);
        add(PackageFile.FromStream("data/USER_L0.IMG", disc.Size, disc.OpenRead));
        add(PackageFile.FromBytes("config-title.txt", Encoding.UTF8.GetBytes(Psp.ToText())));
    }

    /// <summary>local gpr = require( "ee-gpr-alias" ), but not in comments.</summary>
    [GeneratedRegex(@"^(?!\s*--)[^\r\n]*?\brequire\b\s*\(?\s*[""']([^""'\r\n]+)[""']", RegexOptions.Multiline)]
    private static partial Regex LoadedScript();

    [GeneratedRegex("^[A-Z]{4}[0-9]{5}$")]
    private static partial Regex IdPattern();
}
