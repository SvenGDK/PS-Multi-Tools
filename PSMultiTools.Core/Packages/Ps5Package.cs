using System.IO.Compression;
using System.Text;
using System.Text.RegularExpressions;
using LibProsperoPkg.NpDrm;
using LibProsperoPkg.PKG;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Packages;

/// <summary>What a PS5 package file is.</summary>
public enum Ps5PackageType
{
    /// <summary>Metadata only (CNT), for example the last part "_sc.pkg" of a split package.</summary>
    Metadata,

    /// <summary>Complete image for consoles in debug mode (FIH).</summary>
    Debug,

    /// <summary>Complete image of the store (FIH). Its files are encrypted.</summary>
    Retail,
}

/// <summary>One file in the metadata container of a package.</summary>
/// <param name="Name">For example "param.json", "icon0.png" or "trophy2/trophy00.ucp". Tables of the format have names that start with a dot.</param>
/// <param name="Offset">Position in the file that holds the metadata.</param>
public sealed record Ps5Entry(string Name, uint Id, long Offset, long Size, bool IsEncrypted);

/// <summary>PS5 package (CNT metadata package or FIH image). Built on LibProsperoPkg. Reads the metadata, never the encrypted game files.</summary>
public sealed partial class Ps5Package : IDisposable
{
    internal const int ContentIdLength = 36;
    private const uint AddOnType = 0x21;

    /// <summary>An add-on without files. It only unlocks something in its game.</summary>
    private const uint KeyType = 0x22;
    private readonly Stream data;
    private readonly ProsperoPkg package;
    private readonly long containerOffset;
    private readonly Ps5ParamInfo? param;

    private Ps5Package(string path, string metadataPath, long size, Ps5PackageType type, Stream data, ProsperoPkg package, ProsperoFihHeader? image, bool isFakeSigned)
    {
        (Path, MetadataPath, Size, Type, this.data, this.package, IsFakeSigned) = (path, metadataPath, size, type, data, package, isFakeSigned);
        // The last part of a split package starts with the container itself.
        containerOffset = package.ContainerOffset;
        ContainerOffset = image is null ? 0 : (long)image.EmbeddedCntOffset;
        Image = image is null ? default : ((long)image.PfsImageOffset, (long)image.PfsImageSize);
        Entries = [.. package.Entries.Select(e => new Ps5Entry(NameOf(e), e.RawId, containerOffset + e.DataOffset, e.DataSize, e.Encrypted))];
        ParamJson = ReadFile("param.json", 4 << 20) is { } json ? Encoding.UTF8.GetString(json).Trim('\uFEFF', '\0') : null;
        try { param = ParamJson is null ? null : Ps5ParamInfo.Parse(ParamJson); }
        catch (UserException ex) { ParamError = ex.Message; }
    }

    public string Path { get; }

    /// <summary>File with the metadata. For the first part of a split package this is the part "_sc.pkg".</summary>
    public string MetadataPath { get; }

    public Ps5PackageType Type { get; }

    /// <summary>True when kstuff accepts the package: its image is not encrypted and has the mark of fake-signed packages.</summary>
    public bool IsFakeSigned { get; }

    /// <summary>What the package is made for, for example "Store".</summary>
    public string MadeFor => Type switch { Ps5PackageType.Debug => IsFakeSigned ? Mark("kstuff (fake-signed)") : Mark("Debug mode"), Ps5PackageType.Retail => Mark("Store"), _ => Mark("Metadata only") };

    /// <summary>True for a complete image (FIH), false for metadata only (CNT).</summary>
    public bool IsImage => Type != Ps5PackageType.Metadata;

    /// <summary>False for the first part of a split package and for a file that is cut off.</summary>
    public bool IsComplete => MetadataPath == Path && package.Length >= package.ContainerEnd;

    public bool IsAddOn => package.Header is { ContentType: AddOnType or KeyType };

    public long Size { get; }

    public string ContentId => package.Header?.ContentId ?? "";

    /// <summary>What is wrong with the content ID, or null. It ends at the first NUL character, so a damaged one is too short.</summary>
    public string? ContentIdProblem => ContentId.Length is 0 or ContentIdLength ? null : T($"The content ID {ContentId} has {ContentId.Length} instead of 36 characters.");

    public string TitleId => Ps5ParamInfo.TitleIdOf(ContentId) is { Length: > 0 } id ? id : param?.TitleId ?? "";

    /// <summary>Title of param.json, else the title ID.</summary>
    public string Title => param?.Title is { Length: > 0 } title ? title : TitleId;

    /// <summary>Content version such as "01.000.000", "" when unknown.</summary>
    public string Version => param is null ? "" : param.ContentVersion is { Length: > 0 } version ? version : param.MasterVersion;

    /// <summary>For example "09.00", "" when the package has no limit.</summary>
    public string RequiredFirmware => param?.RequiredFirmware ?? "";

    /// <summary>"America", "Europe", "Japan", ...</summary>
    public string Region => Ps5ParamInfo.RegionOf(ContentId);

    /// <summary>"Game", "Update", "Add-on", "Media app", ...</summary>
    public string Kind => package.Header is null ? Mark("Unknown") : IsAddOn ? Mark("Add-on")
        : ProsperoNpDrmContentInfo.FromPackage(package).IsPatch ? Mark("Update") : param?.CategoryText is { Length: > 0 } category ? category : Mark("Game");

    public IReadOnlyList<Ps5Entry> Entries { get; }

    /// <summary>Text of param.json, null when it cannot be read.</summary>
    public string? ParamJson { get; }

    /// <summary>The parsed param.json, null when it is missing or damaged.</summary>
    public Ps5ParamInfo? Param => param;

    /// <summary>Why param.json could not be read, or null.</summary>
    public string? ParamError { get; }

    /// <summary>DRM type, content type and content flags of the header.</summary>
    public (uint Drm, uint Content, uint Flags) Types => package.Header is { } header ? (header.DrmType, header.ContentType, header.ContentFlags) : default;

    /// <summary>Position of the metadata container. In a split package this is the total size of the numbered parts.</summary>
    public long ContainerOffset { get; }

    /// <summary>Position and size of the encrypted file system, 0 for metadata only.</summary>
    public (long Offset, long Size) Image { get; }

    /// <summary>
    /// Opens a package. The first part of a split package takes its details from the part "_sc.pkg" in the same folder.
    /// </summary>
    public static Ps5Package Open(string path) => Open(new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read), System.IO.Path.GetFullPath(path));

    /// <summary>Opens a package that is not a file, for example one on a web server. The stream has to support seeking and is closed with the package.</summary>
    /// <param name="path">Full path, or only a name for messages.</param>
    public static Ps5Package Open(Stream file, string path)
    {
        string name = System.IO.Path.GetFileName(path);
        FileStream? metadata = null;
        try
        {
            if (ProsperoPkgReader.DetectType(file) is not { } type)
                throw new UserException(SplitPart().Match(name) is { Success: true } part
                    ? T($"{name} is a middle part of a split package. Open {part.Groups["base"].Value}_sc.pkg.") : T($"{name} is not a PS5 package."));
            var package = ProsperoPkgReader.Read(file);
            var (image, isFakeSigned) = (package.Fih, package.HasPlainImage);
            var kind = type switch { ProsperoPkgType.Meta => Ps5PackageType.Metadata, ProsperoPkgType.FullDebug => Ps5PackageType.Debug, _ => Ps5PackageType.Retail };
            if (package.Header is null)
            {
                // A package with only two files has no number in the name of the first one.
                var part = SplitPart().Match(name);
                string last = (part.Success ? part.Groups["base"].Value : System.IO.Path.GetFileNameWithoutExtension(name)) + "_sc.pkg";
                string expected = System.IO.Path.Combine(System.IO.Path.GetDirectoryName(path) ?? "", last);
                if (!File.Exists(expected))
                    throw new UserException(part.Success ? T($"{name} is incomplete. Its details are in {last}, which is not in the same folder.") : T($"{name} is incomplete. Its details are in the missing end of the file."));
                metadata = new FileStream(expected, FileMode.Open, FileAccess.Read, FileShare.Read);
                package = ProsperoPkgReader.Read(metadata);
                if (package.Header is null) throw new UserException(T($"{last} contains no package details."));
            }
            if (package.Entries.All(e => e.RawId != (uint)ProsperoEntryId.ParamJson) && package.Entries.Any(e => e.RawId == (uint)ProsperoEntryId.ParamSfo))
                throw new UserException(T($"{name} is a PS4 package."));

            var result = new Ps5Package(path, metadata?.Name ?? path, file.Length, kind, metadata ?? file, package, image, isFakeSigned);
            if (metadata is not null) file.Dispose();
            return result;
        }
        catch (Exception ex)
        {
            file.Dispose();
            metadata?.Dispose();
            if (ex is InvalidDataException or EndOfStreamException) throw new UserException(Sentences(T($"{name} is damaged or incomplete."), ex is InvalidDataException ? UserException.Describe(ex) : null), ex);
            throw;
        }
    }

    /// <summary>The icon as PNG, null when there is none.</summary>
    public byte[]? ReadIcon() => ReadPicture("icon0.png", "icon0.dds");

    /// <summary>The background as PNG, null when there is none.</summary>
    public byte[]? ReadBackground() => ReadPicture("pic0.png", "pic1.png", "pic2.png", "pic0.dds", "pic1.dds", "pic2.dds");

    /// <summary>Finds an entry by name. "sce_sys/" in front of the name is allowed, the case does not matter.</summary>
    public Ps5Entry? Find(string name)
    {
        string wanted = name.Replace('\\', '/').TrimStart('/');
        if (wanted.StartsWith("sce_sys/", StringComparison.OrdinalIgnoreCase)) wanted = wanted["sce_sys/".Length..];
        return Entries.FirstOrDefault(e => e.Name.Equals(wanted, StringComparison.OrdinalIgnoreCase));
    }

    /// <summary>Content of an entry. Null when it is missing, encrypted, larger than <paramref name="maxSize"/> or cut off.</summary>
    public byte[]? ReadFile(string name, int maxSize = 32 << 20)
        => Find(name) is { IsEncrypted: false } entry && entry.Size <= maxSize && entry.Offset + entry.Size <= data.Length ? Read(entry) : null;

    /// <summary>The stored bytes of an entry.</summary>
    public byte[] Read(Ps5Entry entry) { lock (data) return data.ReadAt(entry.Offset, checked((int)entry.Size)); }

    /// <summary>
    /// Content of an encrypted entry, for example nptitle.dat. Null when the passcode is wrong. The passcodes of store packages are not known.
    /// </summary>
    public byte[]? Decrypt(Ps5Entry entry, string passcode)
    {
        if (package.Entries.FirstOrDefault(e => e.RawId == entry.Id) is not { } stored) return null;
        lock (data) return ProsperoPkgReader.ReadEntry(data, package, stored, passcode);
    }

    /// <summary>Copies the stored bytes of an entry of any size.</summary>
    public void Copy(Ps5Entry entry, Stream target, Operation operation)
    {
        lock (data)
        {
            data.Position = entry.Offset;
            data.CopyBytesTo(target, entry.Size, operation);
        }
    }

    /// <summary>
    /// A file of the installation data behind the metadata, for example "common/etc/pfsimage.xml". Only packages for debug mode have it in a readable form.
    /// </summary>
    public byte[]? ReadSupplement(string name)
    {
        byte[]? result = null;
        UseSupplement(archive =>
        {
            if (archive.GetEntry(name) is not { } entry || entry.Length > 512 << 20) return;
            using var stream = entry.Open();
            using var copy = new MemoryStream((int)entry.Length);
            stream.CopyTo(copy);
            result = copy.ToArray();
        });
        return result;
    }

    /// <summary>Saves the installation data of a package for debug mode and returns the number of files. Packages of the store have it encrypted.</summary>
    public int ExtractSupplement(string folder, Operation operation)
    {
        int count = 0;
        UseSupplement(archive =>
        {
            foreach (var entry in archive.Entries.Where(e => e.Name.Length > 0))
            {
                operation.ThrowIfCancelled();
                using var stream = entry.Open();
                using var output = new OutputFile(FileNames.CombineInside(folder, entry.FullName), entry.Length);
                stream.CopyTo(output.Stream);
                output.Commit();
                count++;
            }
        });
        return count;
    }

    public void Dispose() => data.Dispose();

    /// <summary>Opens the ZIP archive behind the metadata. Does nothing when there is none.</summary>
    private void UseSupplement(Action<ZipArchive> use)
    {
        if (package.Fih is null || Type != Ps5PackageType.Debug || package.Header is not { } header) return;
        long offset = containerOffset + (long)header.BodyOffset + (long)header.BodySize;
        if (offset <= 0 || offset + 22 > data.Length) return;
        lock (data)
        {
            ZipArchive archive;
            try { archive = new ZipArchive(new RangeStream(data, offset, data.Length - offset), ZipArchiveMode.Read, leaveOpen: true); }
            catch (InvalidDataException) { return; }
            using (archive) use(archive);
        }
    }

    private byte[]? ReadPicture(params ReadOnlySpan<string> names)
    {
        foreach (string name in names)
        {
            if (ReadFile(name, 64 << 20) is not { Length: > 0 } picture) continue;
            try { return Imaging.Pictures.ToPng(picture); }
            catch (UserException) { /* The next one may be readable. */ }
        }
        return null;
    }

    private static string NameOf(ProsperoPkgEntry entry)
    {
        if (entry.Name is { Length: > 0 } name) return name.Replace('\\', '/');
        if (entry.RawId == (uint)ProsperoEntryId.Imagedigs) return "imagedigs.dat";
        return ProsperoCntEntryNames.IdToName.TryGetValue((ProsperoCntEntryId)entry.RawId, out string? known) ? known : $".entry_{entry.RawId:x4}";
    }

    [GeneratedRegex(@"^(?<base>.+)_\d+\.pkg$", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant)]
    private static partial Regex SplitPart();
}
