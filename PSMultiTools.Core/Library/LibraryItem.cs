namespace PSMultiTools.Core.Library;

/// <summary>One line in the details of a library entry.</summary>
public sealed record DetailRow(string Label, string Value);

/// <summary>A backup found by a scanner. Scanners derive from it when their console needs more data for its actions.</summary>
public class LibraryItem
{
    /// <summary>Local path, or the path on the console for remote entries. Changes when an action renames or moves the backup.</summary>
    public required string Path { get; set; }

    public required string Title { get; set; }

    /// <summary>Title ID such as SLES-01234, or empty.</summary>
    public string Id { get; set; } = "";

    /// <summary>Filter this entry belongs to: "Games", "Updates", ...</summary>
    public string Group { get; set; } = Mark("Games");

    /// <summary>"Folder", "PKG", "ISO", "BIN", ...</summary>
    public string Format { get; set; } = Mark("Folder");

    public long Size { get; set; }

    public bool IsRemote { get; init; }

    /// <summary>Encoded cover picture (PNG, JPG or WebP).</summary>
    public byte[]? Cover { get; set; }

    /// <summary>Addresses to try when there is no cover in the backup.</summary>
    public IReadOnlyList<string> CoverUrls { get; set; } = [];

    /// <summary>True when the picture from the internet is better than the one in the backup, for example box art instead of a small icon.</summary>
    public bool PrefersOnlineCover { get; init; }

    /// <summary>Loads the large background picture when the entry is selected. Returns null when there is none.</summary>
    public Func<CancellationToken, Task<byte[]?>>? LoadBackground { get; set; }

    /// <summary>Provides a playable sound file when the entry is selected. Returns null when there is none.</summary>
    public Func<CancellationToken, Task<string?>>? LoadSound { get; set; }

    /// <summary>
    /// More data that needs time or the internet. Runs when the entry is selected for the first time,
    /// and again at the next selection when it was interrupted, so it has to add its rows at the end in one go.
    /// </summary>
    public Func<LibraryItem, CancellationToken, Task>? LoadDetails { get; set; }

    /// <summary>What the details panel shows, in this order.</summary>
    public List<DetailRow> Details { get; } = [];

    /// <summary>Longer text, for example the description of the game.</summary>
    public string? Description { get; set; }

    /// <summary>A warning that belongs to the entry, for example missing files.</summary>
    public string? Note { get; set; }

    /// <summary>Adds a line when the value is not empty.</summary>
    public void AddDetail(string label, string? value)
    {
        if (!string.IsNullOrWhiteSpace(value)) Details.Add(new DetailRow(label, value.Trim()));
    }
}

/// <summary>Receives the results of a scan. Can be used from several threads.</summary>
public interface ILibrarySink
{
    void Add(LibraryItem item);

    /// <summary>A backup that could not be read. The scan continues.</summary>
    void Skip(string path, string reason);
}
