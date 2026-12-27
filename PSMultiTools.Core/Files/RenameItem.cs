using PSMultiTools.Core.Discs;
using PSMultiTools.Core.Formats;

namespace PSMultiTools.Core.Files;

/// <summary>What happens with an entry of a rename list.</summary>
public enum RenameState
{
    /// <summary>Gets a new name.</summary>
    Ready,

    /// <summary>Already has the name.</summary>
    Unchanged,

    /// <summary>The new name is taken.</summary>
    Conflict,

    /// <summary>Cannot be renamed, see <see cref="RenameItem.Note"/>.</summary>
    Skipped,

    /// <summary>The user does not want to rename it.</summary>
    Excluded,

    /// <summary>Was renamed in this run.</summary>
    Done,

    /// <summary>The system refused the new name.</summary>
    Failed,
}

/// <summary>A backup or package that was found, with its new name.</summary>
public sealed class RenameItem
{
    private CueSheet? sheet;
    private string path = "";

    /// <summary>Full path of the file or folder. Changes when it is renamed.</summary>
    public required string Path
    {
        get => path;
        set => (path, sheet) = (value, null);
    }

    public required FileKind Kind { get; init; }

    public bool IsFolder { get; init; }

    /// <summary>Null when the details cannot be read.</summary>
    public BackupInfo? Info { get; init; }

    /// <summary>Why the entry cannot be renamed at all, or null.</summary>
    public string? Problem { get; init; }

    /// <summary>Files that belong to the entry and get the same name: parts of a split package, tracks of a disc.</summary>
    public IReadOnlyList<string> Parts { get; set; } = [];

    /// <summary>Other files with the same name, for example covers. They are only renamed when the user wants it.</summary>
    public IReadOnlyList<string> Companions { get; set; } = [];

    /// <summary>The CUE sheet of the entry. It is read once, because the plan is calculated again with every change of the pattern.</summary>
    internal CueSheet Sheet => sheet ??= CueSheet.Load(Path);

    /// <summary>Size of a file, 0 for folders.</summary>
    public long Size { get; init; }

    public string Folder => System.IO.Path.GetDirectoryName(Path)!;

    /// <summary>Present name with extension.</summary>
    public string Name => System.IO.Path.GetFileName(Path);

    /// <summary>The part of the name that changes: the name of a folder, "Game" of "Game.iso", and "Game" of the split package "Game_0.pkg".</summary>
    public required string Stem { get; set; }

    /// <summary>The end of the name that always stays, for example ".iso" or "_0.pkg".</summary>
    public string Ending => Name[Stem.Length..];

    /// <summary>False when the user has taken the entry out of the run.</summary>
    public bool IsIncluded { get; set; } = true;

    /// <summary>New name with extension, "" when there is none.</summary>
    public string NewName { get; internal set; } = "";

    public RenameState State { get; internal set; } = RenameState.Skipped;

    /// <summary>Reason for a conflict, a skipped entry or an error.</summary>
    public string Note { get; internal set; } = "";
}
