namespace PSMultiTools.Core.Discs;

/// <summary>A file or folder on a disc.</summary>
/// <param name="Path">Path with "/", for example "PSP_GAME/PARAM.SFO".</param>
/// <param name="IsFolder">True for folders.</param>
/// <param name="Size">Size in bytes, 0 for folders.</param>
/// <param name="FirstSector">First 2048-byte sector. -1 when the file system does not tell it (UDF).</param>
public sealed record DiscEntry(string Path, bool IsFolder, long Size, long FirstSector)
{
    public string Name => Path[(Path.LastIndexOf('/') + 1)..];

    /// <summary>All parts of the file. Files over 4 GB have more than one.</summary>
    internal IReadOnlyList<(long Offset, long Length)> Parts { get; init; } = [];
}

/// <summary>A file system on a disc.</summary>
internal interface IDiscFiles
{
    string VolumeLabel { get; }

    /// <summary>Content of one folder, "" for the root. Null when the folder does not exist.</summary>
    IReadOnlyList<DiscEntry>? List(string folder);

    Stream Open(DiscEntry file);
}
