using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Ps5;

/// <summary>Kind of a game file, which decides how it is shown.</summary>
public enum AssetKind
{
    Video,
    Sound,
    Picture,
    Font,
}

/// <summary>A file of a game that can be shown.</summary>
public sealed record GameAsset(string Path, string RelativePath, AssetKind Kind, long Size)
{
    public string Name => System.IO.Path.GetFileName(Path);
}

/// <summary>Finds videos, sounds, pictures and fonts in a game folder.</summary>
public static class GameAssets
{
    private static readonly Dictionary<string, AssetKind> Kinds = new(StringComparer.OrdinalIgnoreCase)
    {
        [".mp4"] = AssetKind.Video,
        [".webm"] = AssetKind.Video,
        [".ogg"] = AssetKind.Sound,
        [".at9"] = AssetKind.Sound,
        [".wav"] = AssetKind.Sound,
        [".png"] = AssetKind.Picture,
        [".jpg"] = AssetKind.Picture,
        [".jpeg"] = AssetKind.Picture,
        [".dds"] = AssetKind.Picture,
        [".ttf"] = AssetKind.Font,
        [".otf"] = AssetKind.Font,
    };

    public static AssetKind? KindOf(string path) => Kinds.TryGetValue(Path.GetExtension(path), out var kind) ? kind : null;

    /// <summary>All assets below a folder, videos first, then sounds, pictures and fonts.</summary>
    public static IReadOnlyList<GameAsset> Find(string folder, Operation operation)
    {
        if (!Directory.Exists(folder)) throw new UserException(T($"The folder {folder} does not exist."));
        operation.Begin(T($"Searching {Path.GetFileName(Path.TrimEndingDirectorySeparator(folder))}"));
        var found = new List<GameAsset>();
        foreach (var file in FolderTree.Files(folder))
        {
            operation.ThrowIfCancelled();
            if (KindOf(file.Name) is not { } kind) continue;
            found.Add(new GameAsset(file.FullName, Path.GetRelativePath(folder, file.FullName), kind, file.Size));
            if (found.Count % 500 == 0) operation.Begin(T(found.Count, $"{found.Count} file found", $"{found.Count} files found"));
        }
        return [.. found.OrderBy(a => a.Kind).ThenBy(a => a.RelativePath, StringComparer.OrdinalIgnoreCase)];
    }
}
