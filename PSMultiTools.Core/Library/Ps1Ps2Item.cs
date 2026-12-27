using PSMultiTools.Core.Consoles;

namespace PSMultiTools.Core.Library;

/// <summary>A PS1 or PS2 backup in the library.</summary>
public sealed class Ps1Ps2Item : LibraryItem
{
    public required ConsoleId Console { get; init; }

    /// <summary>All files of the backup: the CUE sheet with its tracks, or the image alone.</summary>
    public required IReadOnlyList<string> Files { get; init; }

    /// <summary>True for a VCD file of POPS. Emulators cannot open it.</summary>
    public bool IsPops { get; init; }

    /// <summary>True when the backup is a CUE sheet.</summary>
    public bool HasSheet => Common.FileNames.HasExtension(Path, ".cue");

    /// <summary>The page of the game on the internet, known after the details were loaded.</summary>
    public string? WebPage { get; set; }

    /// <summary>Uses the id and everything that depends on it from a second, more thorough reading of the same backup.</summary>
    public void TakeOver(Ps1Ps2Item other)
    {
        (Id, Title, CoverUrls, LoadDetails, Note) = (other.Id, other.Title, other.CoverUrls, other.LoadDetails, other.Note);
        Details.Clear();
        Details.AddRange(other.Details);
    }
}
