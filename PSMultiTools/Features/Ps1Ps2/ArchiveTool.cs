using Avalonia.Collections;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.Common;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps1Ps2;

/// <summary>A file in the list of an archive.</summary>
/// <param name="Name">Path in the archive.</param>
/// <param name="Kind">Letters that name the kind of the file, or an empty text.</param>
/// <param name="Size">Size in bytes.</param>
/// <param name="Checksum">Checksum as text.</param>
public sealed record ArchiveRow(string Name, string Kind, long Size, string Checksum)
{
    public string SizeText => ByteSize.Format(Size);

    public override string ToString() => Name;
}

/// <summary>Base of the pages that list, extract and create archives.</summary>
public abstract partial class ArchiveTool : FormTool
{
    private readonly ChoiceField task = new(T("Task"), [new Choice(T("Open archive"), false), new Choice(T("Create archive"), true)]) { AsButtons = true };
    private readonly FileField archive;
    private readonly FolderField folder;
    private readonly TargetSuggestion folderSuggestion;
    private readonly Field[] openFields;
    private Field[] createFields = [];
    private HashSet<int>? selected;

    /// <param name="type">Files of this kind of archive.</param>
    /// <param name="dialogKey">Key of the file dialogs.</param>
    protected ArchiveTool(FileType type, string dialogKey)
    {
        archive = new FileField(T("Archive", "PAK or STAR file"), type) { IsRequired = true, DialogKey = dialogKey };
        folder = new FolderField(T("Output folder")) { IsRequired = true, DialogKey = dialogKey + ".extracted" };
        openFields = [archive, folder];
        folderSuggestion = new TargetSuggestion(folder);
        archive.Changed += path => _ = ReadAsync(path);
        task.Changed += _ => ShowFields();
        Selection.CollectionChanged += (_, _) => ShowLabel();
    }

    /// <summary>The files of the opened archive.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasRows), nameof(ShowList), nameof(ShowManifest), nameof(Summary))]
    public partial IReadOnlyList<ArchiveRow> Rows { get; private set; } = [];

    public bool HasRows => Rows.Count > 0;

    public bool ShowList => HasRows && !IsCreating;

    /// <summary>Selected rows. Without a selection everything is extracted.</summary>
    public AvaloniaList<object> Selection { get; } = [];

    public string Summary => ListOf([Counts.Files(Rows.Count), ByteSize.Format(Rows.Sum(r => r.Size))]);

    /// <summary>True when the archive names the kind of its files.</summary>
    public virtual bool HasKinds => false;

    /// <summary>True when a manifest can be saved for the opened archive.</summary>
    public bool ShowManifest => HasKinds && ShowList;

    protected bool IsCreating => task.ValueAs<bool>();

    protected string ArchivePath => archive.Value;

    public override void UseFiles(IReadOnlyList<string> files)
    {
        task.Select(false);
        archive.TryDrop(files[0]);
    }

    /// <summary>Adds the fields for creating. Has to be called once by the constructor.</summary>
    protected void AddFields(params Field[] fields)
    {
        createFields = fields;
        AddSection(null, [task, .. openFields, .. fields]);
        ShowFields();
    }

    protected abstract IReadOnlyList<ArchiveRow> ReadRows(string path);

    /// <summary>Paths of the extracted files, for the question before files are replaced.</summary>
    protected abstract IReadOnlyList<string> TargetsIn(string path, string targetFolder);

    /// <summary>Extracts all files, or those at the given positions.</summary>
    protected abstract ToolResult Extract(string path, string targetFolder, IReadOnlySet<int>? positions, Operation operation);

    /// <summary>Checks the fields for creating. Returns an error text, "" when the user stopped, or null.</summary>
    protected abstract Task<string?> ValidateCreateAsync();

    protected abstract ToolResult Create(Operation operation);

    /// <summary>Text of the manifest of the opened archive. Null when this kind of archive has none.</summary>
    protected virtual string? ReadManifest(string path) => null;

    protected override async Task<string?> ValidateAsync()
    {
        if (IsCreating) return await ValidateCreateAsync();
        string path = archive.Value, target = folder.Value;
        selected = Selection.Count == 0 || Selection.Count == Rows.Count ? null : [.. Selection.OfType<ArchiveRow>().Select(PositionOf)];
        var targets = await Task.Run(() => TargetsIn(path, target));
        var existing = targets.Where((t, i) => (selected is null || selected.Contains(i)) && File.Exists(t)).ToList();
        if (existing.Count == 0) return null;
        string text = existing.Count == 1 ? T($"{Path.GetFileName(existing[0])} is already in the output folder.") : T(existing.Count, $"{existing.Count} of these files is already in {target}.", $"{existing.Count} of these files are already in {target}.");
        return await AppHost.Dialogs.ConfirmAsync(T("Replace files?"), text, existing.Count == 1 ? T("Replace file") : T("Replace files")) ? null : "";
    }

    protected override Task<ToolResult?> ExecuteAsync(Operation operation)
        => Task.FromResult<ToolResult?>(IsCreating ? Create(operation) : Extract(archive.Value, folder.Value, selected, operation));

    [RelayCommand]
    private async Task SaveManifestAsync()
    {
        try
        {
            string path = archive.Value;
            string name = Path.GetFileNameWithoutExtension(path) + ".txt";
            if (await AppHost.Files.SaveFileAsync(T("Save manifest"), "archive.manifests", name, new FileType(T("Manifests"), "*.txt")) is not { } target) return;
            await Task.Run(() => { if (ReadManifest(path) is { } text) OutputFile.WriteAllBytes(target, System.Text.Encoding.Latin1.GetBytes(text)); });
            Result = new ToolResult(T($"{Path.GetFileName(target)} was saved.")) { OutputPath = target };
        }
        catch (Exception ex) { ShowError(ex); }
    }

    /// <summary>Two rows can have the same values, so they are compared by reference.</summary>
    private int PositionOf(ArchiveRow row)
    {
        for (int i = 0; i < Rows.Count; i++) if (ReferenceEquals(Rows[i], row)) return i;
        return -1;
    }

    private async Task ReadAsync(string path)
    {
        Rows = [];
        Selection.Clear();
        ShowLabel();
        if (!File.Exists(path)) return;
        folderSuggestion.SetNextTo(path, "_extracted");
        try
        {
            var rows = await Task.Run(() => ReadRows(path));
            if (archive.Value == path) Rows = rows;
        }
        catch (Exception ex) when (ex is UserException or IOException or UnauthorizedAccessException) { if (archive.Value == path) archive.Error = UserException.Describe(ex); }
        ShowLabel();
    }

    private void ShowFields()
    {
        foreach (var field in openFields) field.IsVisible = !IsCreating;
        foreach (var field in createFields) field.IsVisible = IsCreating;
        OnPropertyChanged(nameof(ShowList));
        OnPropertyChanged(nameof(ShowManifest));
        ShowLabel();
    }

    private void ShowLabel()
    {
        int count = Selection.Count;
        RunLabel = IsCreating ? T("Create") : count == 0 || count == Rows.Count ? T("Extract all") : T(count, $"Extract {count} file", $"Extract {count} files");
    }
}
