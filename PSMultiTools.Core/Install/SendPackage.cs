namespace PSMultiTools.Core.Install;

/// <summary>A package that can be sent to a console.</summary>
public sealed record SendPackage
{
    /// <summary>Name for the lists, also the one on the console.</summary>
    public required string Title { get; init; }

    public required string FileName { get; init; }

    /// <summary>Tells files with the same name apart, for example the path. A paused download on the console never continues with another file.</summary>
    public required string Key { get; init; }

    /// <summary>0 when an internet address does not tell it.</summary>
    public required long Size { get; init; }

    public string ContentId { get; init; } = "";

    /// <summary>GD, AC, AL or DP, as the header of a PS4 package says.</summary>
    public string ContentType { get; init; } = "GD";

    /// <summary>Checksum in the header of PS4 packages as hex text.</summary>
    public string Digest { get; init; } = "";

    /// <summary>The icon as PNG, or null.</summary>
    public byte[]? Icon { get; init; }

    /// <summary>Place within one game: the game itself is 0, its update 1, everything else comes later.</summary>
    public int Order { get; init; }

    /// <summary>What the package is, for example "Update, Version 1.05".</summary>
    public string KindText { get; init; } = "";

    /// <summary>A PS4 cannot install such a package.</summary>
    public bool IsForPs5 { get; init; }

    /// <summary>Set when the console loads the package from the internet by itself.</summary>
    public Uri? Address { get; init; }

    /// <summary>Opens the file. Null for packages that the console loads by itself.</summary>
    public Func<CancellationToken, Task<Stream>>? OpenAsync { get; init; }

    /// <summary>ID of the game that the package belongs to, such as CUSA00001.</summary>
    internal string Group => ContentId.Length == 36 ? ContentId[7..16] : Key;
}
