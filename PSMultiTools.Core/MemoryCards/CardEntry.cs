using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.MemoryCards;

/// <summary>A file or folder on a memory card.</summary>
/// <param name="Path">Path with "/", without one at the start.</param>
/// <param name="IsFolder">True for folders.</param>
/// <param name="Size">Size in bytes. Null for folders and when the adaptor does not tell it.</param>
/// <param name="Modified">Time of the last change as stored on the card.</param>
public sealed record CardEntry(string Path, bool IsFolder, long? Size, DateTime? Modified)
{
    public string Name => CardPath.Split(Path).Name;
}

/// <summary>What is known about a memory card.</summary>
public sealed record CardInfo
{
    /// <summary>Size in bytes.</summary>
    public long Size { get; init; }

    /// <summary>Free space in bytes. Null when the card is not formatted.</summary>
    public long? Free { get; init; }

    public int PageSize { get; init; }

    /// <summary>Pages that are erased together.</summary>
    public int PagesPerBlock { get; init; }

    public bool HasEcc { get; init; }

    public bool HasBadBlockManagement { get; init; }

    /// <summary>Value of erased memory. Null when it is not known.</summary>
    public byte? EraseByte { get; init; }
}

/// <summary>Paths on a memory card.</summary>
public static class CardPath
{
    public const int MaxNameLength = 31;

    /// <summary>"/A//B/" becomes "A/B". Names can begin and end with a space, so spaces stay.</summary>
    public static string Clean(string path) => string.Join('/', path.Split(['/', '\\'], StringSplitOptions.RemoveEmptyEntries));

    public static string Join(string folder, string name) => folder.Length == 0 ? name : $"{folder}/{name}";

    public static (string Folder, string Name) Split(string path)
    {
        path = Clean(path);
        int cut = path.LastIndexOf('/');
        return cut < 0 ? ("", path) : (path[..cut], path[(cut + 1)..]);
    }

    public static string Parent(string path) => Split(path).Folder;

    /// <summary>Error text for a name that a memory card cannot store, or null.</summary>
    public static string? Problem(string name)
    {
        if (name.Length == 0) return T("Enter a name.");
        if (name.Length > MaxNameLength) return T($"Names on a memory card can have at most {MaxNameLength} characters.");
        if (name is "." or "..") return T("This name is reserved.");
        return name.Any(c => c is < ' ' or > '~' or '/' or '\\' or '*' or '?') ? T("Only digits, simple symbols and letters without accents are allowed.") : null;
    }

    internal static void CheckName(string name)
    {
        if (Problem(name) is { } problem) throw new UserException(T($"\"{name}\" cannot be stored on a memory card. {problem}"));
    }
}
