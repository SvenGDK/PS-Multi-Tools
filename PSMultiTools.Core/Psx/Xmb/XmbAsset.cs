using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Psx.Xmb;

public enum XmbAssetKind
{
    Picture,
    Video,
    Sound,
    Font,
    Xml,
    Dictionary,
}

/// <summary>A file of the menu of the PSX (folder "xosd" or "_system").</summary>
public sealed record XmbAsset(string Path, string RelativePath, XmbAssetKind Kind, long Size)
{
    private static readonly Dictionary<string, XmbAssetKind> Kinds = new(StringComparer.OrdinalIgnoreCase)
    {
        [".png"] = XmbAssetKind.Picture, [".jpg"] = XmbAssetKind.Picture, [".jpeg"] = XmbAssetKind.Picture, [".dds"] = XmbAssetKind.Picture,
        [".mp4"] = XmbAssetKind.Video, [".webm"] = XmbAssetKind.Video,
        [".ogg"] = XmbAssetKind.Sound,
        [".ttf"] = XmbAssetKind.Font,
        [".xml"] = XmbAssetKind.Xml,
        [".dic"] = XmbAssetKind.Dictionary,
    };

    public string Name => System.IO.Path.GetFileName(Path);

    /// <summary>Folder below the opened one.</summary>
    public string Folder => System.IO.Path.GetDirectoryName(RelativePath) ?? "";

    public bool IsText => Kind is XmbAssetKind.Xml or XmbAssetKind.Dictionary;

    public static XmbAssetKind? KindOf(string path) => Kinds.TryGetValue(System.IO.Path.GetExtension(path), out var kind) ? kind : null;

    /// <summary>File endings of the same kind, for the dialog to replace a file.</summary>
    public static IReadOnlyList<string> ExtensionsOf(XmbAssetKind kind) => [.. Kinds.Where(k => k.Value == kind).Select(k => k.Key)];

    /// <summary>Finds all assets below a folder. Folders that cannot be read are skipped.</summary>
    public static IReadOnlyList<XmbAsset> FindAll(string folder, Operation operation)
    {
        if (!Directory.Exists(folder)) throw new UserException(T($"The folder {folder} does not exist."));
        operation.Begin(T("Searching the files of the menu"));
        var assets = new List<XmbAsset>();
        foreach (var file in FolderTree.Files(folder))
        {
            operation.ThrowIfCancelled();
            if (KindOf(file.Name) is { } kind) assets.Add(new XmbAsset(file.FullName, System.IO.Path.GetRelativePath(folder, file.FullName), kind, file.Size));
        }
        assets.Sort((a, b) => string.Compare(a.RelativePath, b.RelativePath, StringComparison.OrdinalIgnoreCase));
        return assets;
    }

    /// <summary>Replaces the content of an asset. The first replacement keeps the original file as "name.bak".</summary>
    public static string Replace(string path, ReadOnlySpan<byte> data)
    {
        string backup = path + ".bak";
        if (!File.Exists(backup)) File.Copy(path, backup);
        OutputFile.WriteAllBytes(path, data);
        AppLog.Info($"{path} was replaced");
        return backup;
    }
}
