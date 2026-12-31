using System.Collections.ObjectModel;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Discs;
using PSMultiTools.Services;

namespace PSMultiTools.Tools.Fields;

/// <summary>Base of the fields with a path, a button and drag and drop.</summary>
public abstract partial class PathField(string label) : Field(label)
{
    /// <summary>The path in the text that is being typed.</summary>
    private string? typed;

    /// <summary>Remembers the folder of the dialog. Fields with the same key share it.</summary>
    public string DialogKey { get; init; } = "general";

    public string Placeholder { get; init; } = "";

    public abstract string BrowseLabel { get; }

    /// <summary>Raised on the UI thread after the path changed.</summary>
    public event Action<string>? Changed;

    /// <summary>The path. Names can end with a space, so a chosen or dropped one stays exactly as it is.</summary>
    [ObservableProperty]
    public partial string Path { get; set; } = "";

    /// <summary>What the box shows. While somebody types, it can have spaces and quotes around the path.</summary>
    [ObservableProperty]
    public partial string Text { get; set; } = "";

    /// <summary>The path under the name that the values of all fields have.</summary>
    public string Value => Path;

    public bool IsEmpty => Path.Length == 0;

    partial void OnPathChanged(string value)
    {
        if (value != typed) Text = value;
        Error = null;
        Changed?.Invoke(value);
    }

    partial void OnTextChanged(string value)
    {
        if (value == Path) return;
        typed = FileNames.FromInput(value);
        Path = typed;
        typed = null;
    }

    /// <summary>Takes a dropped file or folder. Returns false when it does not fit.</summary>
    public abstract bool TryDrop(string path);

    [RelayCommand]
    private async Task BrowseAsync()
    {
        if (await PickAsync() is { } path) Path = path;
    }

    protected abstract Task<string?> PickAsync();
}

/// <summary>An existing file.</summary>
public sealed class FileField(string label, params FileType[] types) : PathField(label)
{
    public override string BrowseLabel => T("Choose file");

    public override bool TryDrop(string path)
    {
        if (!File.Exists(path) || (types.Length > 0 && !types.Any(t => t.Matches(path)))) return false;
        Path = path;
        return true;
    }

    public override string? Check() => IsEmpty ? (IsRequired ? T("Choose a file.") : null) : File.Exists(Value) ? null : T("This file does not exist.");

    protected override Task<string?> PickAsync() => AppHost.Files.OpenFileAsync(Label, DialogKey, types);
}

/// <summary>A folder. With <see cref="MustExist"/> it has to be there already, otherwise it is created when needed.</summary>
public sealed class FolderField(string label) : PathField(label)
{
    public bool MustExist { get; init; }

    public override string BrowseLabel => T("Choose folder");

    public override bool TryDrop(string path)
    {
        if (!Directory.Exists(path)) return false;
        Path = path;
        return true;
    }

    public override string? Check()
    {
        if (IsEmpty) return IsRequired ? T("Choose a folder.") : null;
        if (File.Exists(Value)) return T("This is a file, not a folder.");
        if (!System.IO.Path.IsPathFullyQualified(Value)) return T("Enter the full path of the folder.");
        return MustExist && !Directory.Exists(Value) ? T("This folder does not exist.") : null;
    }

    protected override Task<string?> PickAsync() => AppHost.Files.OpenFolderAsync(Label, DialogKey);
}

/// <summary>A file that will be written.</summary>
public sealed class SaveField(string label, params FileType[] types) : PathField(label)
{
    /// <summary>Suggested file name of the dialog.</summary>
    public Func<string>? SuggestName { get; init; }

    public override string BrowseLabel => T("Save as");

    public override bool TryDrop(string path) => false;

    public override string? Check()
    {
        if (IsEmpty) return IsRequired ? T("Choose where to save the file.") : null;
        if (!System.IO.Path.IsPathFullyQualified(Value)) return T("Enter the full path of the file.");
        return Directory.Exists(Value) ? T("This is a folder, not a file name.") : null;
    }

    protected override Task<string?> PickAsync() => AppHost.Files.SaveFileAsync(Label, DialogKey, IsEmpty ? SuggestName?.Invoke() ?? "" : System.IO.Path.GetFileName(Value), types);
}

/// <summary>A list of files that can be sorted.</summary>
public sealed partial class FileListField(string label, params FileType[] types) : Field(label)
{
    public string DialogKey { get; init; } = "general";

    /// <summary>Largest number of files, 0 for no limit.</summary>
    public int MaxFiles { get; init; }

    /// <summary>True when the order of the files matters.</summary>
    public bool CanSort { get; init; }

    public ObservableCollection<string> Files { get; } = [];

    [ObservableProperty]
    public partial string? Selected { get; set; }

    /// <summary>Raised after files were added, removed or moved.</summary>
    public event Action? Changed;

    public override string? Check() => IsRequired && Files.Count == 0 ? T("Add at least one file.") : Files.FirstOrDefault(f => !File.Exists(f)) is { } missing ? T($"{missing} does not exist.") : null;

    /// <summary>Takes dropped files. Returns false when none of them fits. A file that the list has already changes nothing.</summary>
    public bool TryDrop(IReadOnlyList<string> paths)
    {
        if (!paths.Any(Fits)) return false;
        Add(paths);
        return true;
    }

    private bool Fits(string path) => File.Exists(path) && (types.Length == 0 || types.Any(t => t.Matches(path)));

    /// <summary>Adds files that fit and are not in the list yet. A CUE sheet stands for its whole disc, so the list does not show its BIN files.</summary>
    public int Add(IEnumerable<string> paths)
    {
        int count = 0;
        var wanted = CueSheet.WithoutOwnFiles([.. Files, .. paths.Where(Fits)]);
        var unwanted = Files.Except(wanted).ToList();
        foreach (string path in unwanted) Files.Remove(path);
        foreach (string path in wanted)
        {
            if (Files.Contains(path) || (MaxFiles > 0 && Files.Count >= MaxFiles)) continue;
            Files.Add(path);
            count++;
        }
        if (count > 0 || unwanted.Count > 0) { Error = null; Changed?.Invoke(); }
        return count;
    }

    [RelayCommand]
    private async Task BrowseAsync() => Add(await AppHost.Files.OpenFilesAsync(Label, DialogKey, types));

    [RelayCommand]
    private void Remove(string file)
    {
        if (Files.Remove(file)) Changed?.Invoke();
    }

    [RelayCommand]
    private void Clear()
    {
        Files.Clear();
        Changed?.Invoke();
    }

    [RelayCommand]
    private void MoveUp(string file) => Move(file, -1);

    [RelayCommand]
    private void MoveDown(string file) => Move(file, 1);

    private void Move(string file, int offset)
    {
        int from = Files.IndexOf(file), to = from + offset;
        if (from < 0 || to < 0 || to >= Files.Count) return;
        Files.Move(from, to);
        Selected = file;
        Changed?.Invoke();
    }
}
