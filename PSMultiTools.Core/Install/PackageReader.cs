using PSMultiTools.Core.Common;
using PSMultiTools.Core.Downloads;
using PSMultiTools.Core.Formats;
using PSMultiTools.Core.Net;
using PSMultiTools.Core.Packages;
using PSMultiTools.Core.Ps3;

namespace PSMultiTools.Core.Install;

/// <summary>Reads title, icon and version of packages for the sender.</summary>
public static class PackageReader
{
    private const uint ContainerMagic = 0x7F434E54, ImageMagic = 0x7F464948;
    private const int MaxIcon = 4 << 20;

    /// <summary>Reads a package, or all parts of a split one: the console gets them as one file.</summary>
    /// <param name="path">The package or any of its parts. The other parts have to be in the same folder.</param>
    public static SendPackage FromFile(string path)
    {
        var info = new FileInfo(path);
        if (!info.Exists) throw new FileNotFoundException(null, path);
        try { return FromFile(info, info.Name, () => Open(info.FullName)); }
        catch (UserException) when (PackageMerger.FindWith(info.FullName) is { } set)
        {
            // One part is no package of its own.
            if (set.Problem is { } problem) throw new UserException(Titled(set.Name, problem));
            return FromFile(new FileInfo(set.Parts[0]), set.Name + ".pkg", () => new SplitFileStream(set.Parts));
        }
    }

    private static SendPackage FromFile(FileInfo info, string name, Func<Stream> open)
    {
        using var file = open();
        return Read(file, name) with { Key = $"{info.FullName}|{info.LastWriteTimeUtc.Ticks}", OpenAsync = _ => Task.FromResult(open()) };
    }

    /// <summary>Reads a package on a web server without downloading it.</summary>
    /// <param name="isRelayed">This computer loads the package and passes it on. Otherwise the console loads it itself.</param>
    public static async Task<SendPackage> FromAddressAsync(Uri address, bool isRelayed, CancellationToken token)
    {
        if (!isRelayed && await new FileDownload().ProbeAsync(address, token).ConfigureAwait(false) is { CanResume: false } file) return Unknown(address) with { Title = Path.GetFileNameWithoutExtension(file.FileName), FileName = file.FileName, Size = file.Size ?? 0 };
        await using var source = await HttpRangeStream.OpenAsync(address, token).ConfigureAwait(false);
        // The addresses of some servers end after a while, so the console gets the one that the user has entered.
        return await Task.Run(() => Read(new BufferedStream(source, 1 << 16), source.FileName), token).ConfigureAwait(false) with
        {
            Key = address.AbsoluteUri, Address = isRelayed ? null : address, OpenAsync = isRelayed ? async cancel => await HttpRangeStream.OpenAsync(address, cancel).ConfigureAwait(false) : null,
        };
    }

    /// <summary>A package whose address does not answer this computer. The console may still reach it.</summary>
    public static SendPackage Unknown(Uri address)
    {
        string name = Uri.UnescapeDataString(address.Segments[^1].Trim('/'));
        return new SendPackage { Title = name.Length > 0 ? name : address.Host, FileName = name, Key = address.AbsoluteUri, Size = 0, Address = address };
    }

    private static Stream Open(string path) => new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read, 1, FileOptions.Asynchronous | FileOptions.SequentialScan);

    internal static SendPackage Read(Stream file, string name)
    {
        byte[] head = file.ReadUpTo(0, 0x78);
        uint magic = head.Length < 0x78 ? 0 : head.Bytes.U32Be(0);
        return magic switch
        {
            // The PS5 uses the same container for its metadata packages, with other content types.
            ContainerMagic when head.Bytes.U32Be(0x74) < 0x20 => ReadPs4(file, name),
            ContainerMagic => throw new UserException(T($"{name} only contains the details of a PS5 package. Merge the parts of the package first.")),
            ImageMagic => ReadPs5(file, name),
            _ => throw new UserException(T($"{name} is not a package of the PS4 or PS5.")),
        };
    }

    private static SendPackage ReadPs4(Stream file, string name)
    {
        using var package = Ps4Package.Open(file, name);
        if (!package.IsComplete)
            throw new UserException(T($"{name} is incomplete: {ByteSize.Format(package.ExpectedSize - package.Size)} is missing at the end. Download it again, or merge its parts first."));
        var sfo = package.ReadSfo();
        string version = sfo?.Text("APP_VER") is { Length: > 0 } app ? app : sfo?.Text("VERSION") ?? "";
        return new SendPackage
        {
            Title = TitleOf(sfo?.Text("TITLE") ?? "", package.TitleId, name),
            FileName = name,
            Key = name,
            Size = package.Size,
            ContentId = package.ContentId,
            ContentType = Enum.GetName((LibOrbisPkg.PKG.ContentType)package.ContentType) ?? "GD",
            Digest = package.Digest,
            Icon = package.Find("icon0.png") is { IsEncrypted: false, Size: > 0 and <= MaxIcon } icon ? package.ReadEntry(icon) : null,
            Order = OrderOf(package.Kind),
            KindText = KindOf(package.IsTheme ? Mark("Theme") : package.Kind, version),
        };
    }

    private static SendPackage ReadPs5(Stream file, string name)
    {
        using var package = Ps5Package.Open(file, name);
        return new SendPackage
        {
            Title = TitleOf(package.Title, package.TitleId, name),
            FileName = name,
            Key = name,
            Size = package.Size,
            ContentId = package.ContentId,
            Icon = package.ReadIcon() is { Length: <= MaxIcon } icon ? icon : null,
            Order = OrderOf(package.Kind),
            KindText = KindOf(package.Kind, package.Version),
            IsForPs5 = true,
        };
    }

    private static string TitleOf(string title, string titleId, string name)
    {
        string line = string.Join(' ', title.Split(['\r', '\n', '\t', ' '], StringSplitOptions.RemoveEmptyEntries));
        return line.Length > 0 ? line : titleId.Length > 0 ? titleId : Path.GetFileNameWithoutExtension(name);
    }

    private static int OrderOf(string kind) => kind switch { "Game" => 0, "Update" => 1, "Add-on" => 2, _ => 3 };

    private static string KindOf(string kind, string version) => ListOf([T(kind), version.Length > 0 ? T($"Version {version}") : null]);
}
