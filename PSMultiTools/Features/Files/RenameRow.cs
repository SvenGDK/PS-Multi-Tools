using CommunityToolkit.Mvvm.ComponentModel;
using PSMultiTools.Core.Files;

namespace PSMultiTools.Features.Files;

/// <summary>One line of the rename list.</summary>
public sealed partial class RenameRow(RenameItem item, Action<RenameRow> changed) : ObservableObject
{
    private bool isRefreshing;

    public RenameItem Item => item;

    public string ConsoleName => item.Info is { } info ? NamePattern.NameOf(info.Console) : "";

    public string Icon => item.IsFolder ? "Icon.Folder" : item.Path.EndsWith(".pkg", StringComparison.OrdinalIgnoreCase) ? "Icon.Package" : "Icon.Disc3";

    /// <summary>Present name.</summary>
    [ObservableProperty]
    public partial string Name { get; private set; } = item.Name;

    public override string ToString() => Name;

    /// <summary>What the line shows in the first place: the new name, or the present one when nothing changes.</summary>
    [ObservableProperty]
    public partial string Headline { get; private set; } = item.Name;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasOldName))]
    public partial string OldName { get; private set; } = "";

    public bool HasOldName => OldName.Length > 0;

    [ObservableProperty]
    public partial string Path { get; private set; } = item.Path;

    [ObservableProperty]
    public partial string Note { get; private set; } = "";

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsReady), nameof(IsConflict), nameof(IsDone), nameof(IsFailed), nameof(IsQuiet), nameof(IsPlain), nameof(CanChoose))]
    public partial RenameState State { get; private set; } = RenameState.Skipped;

    [ObservableProperty]
    public partial bool IsIncluded { get; set; } = item.IsIncluded;

    public bool IsReady => State == RenameState.Ready;
    public bool IsConflict => State == RenameState.Conflict;
    public bool IsDone => State == RenameState.Done;
    public bool IsFailed => State == RenameState.Failed;
    public bool IsQuiet => State is RenameState.Skipped or RenameState.Unchanged or RenameState.Excluded;

    /// <summary>The note is written in the usual color.</summary>
    public bool IsPlain => IsQuiet || IsReady;

    /// <summary>Entries without a new name have nothing to choose.</summary>
    public bool CanChoose => State is RenameState.Ready or RenameState.Excluded or RenameState.Conflict;

    /// <summary>Takes over the state of the entry. Called on the UI thread after the names were calculated.</summary>
    public void Refresh()
    {
        isRefreshing = true;
        (Name, Path, State, IsIncluded) = (item.Name, item.Path, item.State, item.IsIncluded);
        bool changes = item.State is RenameState.Ready or RenameState.Conflict or RenameState.Excluded or RenameState.Failed;
        (Headline, OldName) = (changes ? item.NewName : item.Name, changes ? item.Name : "");
        int more = item.Parts.Count;
        Note = item.State switch
        {
            RenameState.Ready => more > 0 ? T(more, $"with {more} more file", $"with {more} more files") : "",
            RenameState.Unchanged => T("Already has this name."),
            RenameState.Excluded => T("Not chosen."),
            RenameState.Done => T("Renamed."),
            _ => item.Note,
        };
        isRefreshing = false;
    }

    partial void OnIsIncludedChanged(bool value)
    {
        item.IsIncluded = value;
        if (!isRefreshing) changed(this);
    }
}
