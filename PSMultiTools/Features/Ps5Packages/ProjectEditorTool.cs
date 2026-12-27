using System.Globalization;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Packages;
using PSMultiTools.Dialogs;
using PSMultiTools.Services;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Ps5Packages;

/// <summary>Editor for package projects (*.gp5): which files and folders belong into a PS5 package and where.</summary>
public sealed partial class ProjectEditorTool : ToolViewModel
{
    private static readonly FileType Projects = new(Mark("PS5 package projects"), "*.gp5");
    private Ps5Project project = Ps5Project.Create();
    private CancellationTokenSource? counting;
    private bool isLoading;

    public ProjectEditorTool() => Show();

    public override bool FillsWindow => true;

    public override bool HasUnsavedChanges => IsChanged;

    public IReadOnlyList<TextColumn> Columns { get; } = [new(T("Place in the package")), new(T("Source")), new(T("Chunk"), 64, IsRight: true), new(T("Kind"), 180)];

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasRows))]
    public partial IReadOnlyList<TextRow> Rows { get; private set; } = [];

    public bool HasRows => Rows.Count > 0;

    /// <summary>Marked rows, set by the view.</summary>
    public IReadOnlyList<TextRow> SelectedRows
    {
        get;
        set
        {
            field = value;
            RemoveCommand.NotifyCanExecuteChanged();
            MoveCommand.NotifyCanExecuteChanged();
        }
    } = [];

    /// <summary>Name of the project file with a mark for changes that are not saved.</summary>
    [ObservableProperty]
    public partial string FileText { get; private set; } = "";

    [ObservableProperty]
    public partial bool IsChanged { get; private set; }

    [ObservableProperty]
    public partial string Passcode { get; set; } = "";

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasPasscodeError))]
    public partial string? PasscodeError { get; private set; }

    public bool HasPasscodeError => PasscodeError is not null;

    [ObservableProperty]
    public partial bool IsAddOn { get; set; }

    /// <summary>The key of an add-on that its game can ask for.</summary>
    [ObservableProperty]
    public partial string EntitlementKey { get; set; } = "";

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasEntitlementKeyError))]
    public partial string? EntitlementKeyError { get; private set; }

    public bool HasEntitlementKeyError => EntitlementKeyError is not null;

    /// <summary>Folder in the package for the next files.</summary>
    [ObservableProperty]
    public partial string TargetFolder { get; set; } = "";

    [ObservableProperty]
    public partial decimal? Chunk { get; set; } = 0;

    /// <summary>Number and size of all files, or what is wrong.</summary>
    [ObservableProperty]
    public partial string Summary { get; private set; } = "";

    [ObservableProperty]
    public partial bool HasProblem { get; private set; }

    public bool HasParamEditor => AppHost.Tools.Find("ps5.param") is not null;
    public bool HasManifestEditor => AppHost.Tools.Find("ps5.manifest") is not null;

    public override void UseFiles(IReadOnlyList<string> files)
    {
        if (files.FirstOrDefault(Projects.Matches) is { } file) _ = OpenAsync(file);
        else if (files.Count == 1 && File.Exists(Path.Combine(files[0], "sce_sys", "param.json"))) _ = ImportAsync(files[0]);
        else Add(files);
    }

    partial void OnPasscodeChanged(string value)
    {
        if (isLoading) return;
        PasscodeError = Ps5Project.CheckPasscode(value.Trim());
        if (PasscodeError is not null || project.Passcode == value.Trim()) return;
        project.Passcode = value.Trim();
        MarkChanged();
    }

    partial void OnIsAddOnChanged(bool value)
    {
        if (isLoading || project.IsAddOn == value) return;
        project.IsAddOn = value;
        // Games have no key. The one on the page counts again when the project becomes an add-on.
        if (value && EntitlementKeyError is null) project.EntitlementKey = EntitlementKey.Trim();
        MarkChanged();
    }

    partial void OnEntitlementKeyChanged(string value)
    {
        if (isLoading) return;
        EntitlementKeyError = Ps5Project.CheckEntitlementKey(value.Trim());
        if (EntitlementKeyError is not null || !IsAddOn || project.EntitlementKey.Equals(value.Trim(), StringComparison.OrdinalIgnoreCase)) return;
        project.EntitlementKey = value.Trim();
        MarkChanged();
    }

    [RelayCommand]
    private async Task CreateAsync()
    {
        if (!await MayDiscardAsync()) return;
        project = Ps5Project.Create();
        Show();
    }

    [RelayCommand]
    private async Task OpenAsync()
    {
        if (await AppHost.Files.OpenFileAsync(T("Open project"), "ps5.gp5", Projects) is { } file) await OpenAsync(file);
    }

    /// <summary>Creates a project with everything from the folder of an app.</summary>
    [RelayCommand]
    private async Task ImportAsync()
    {
        if (await AppHost.Files.OpenFolderAsync(T("Folder of the app or game"), "ps5.app") is { } folder) await ImportAsync(folder);
    }

    [RelayCommand]
    private Task SaveAsync() => SaveAsync(project.Path);

    [RelayCommand]
    private Task SaveAsAsync() => SaveAsync(null);

    [RelayCommand]
    private async Task AddFilesAsync() => Add(await AppHost.Files.OpenFilesAsync(T("Files for the package"), "ps5.gp5.files"));

    [RelayCommand]
    private async Task AddFolderAsync()
    {
        if (await AppHost.Files.OpenFolderAsync(T("Folder for the package"), "ps5.gp5.files") is { } folder) Add([folder]);
    }

    [RelayCommand(CanExecute = nameof(HasSelection))]
    private void Remove()
    {
        foreach (var entry in SelectedRows.Select(r => r.Source).OfType<Ps5ProjectEntry>()) project.Remove(entry);
        MarkChanged();
        ShowEntries();
    }

    /// <summary>Changes the place of the marked entry in the package.</summary>
    [RelayCommand(CanExecute = nameof(HasOneSelected))]
    private async Task MoveAsync()
    {
        if (SelectedRows is not [{ Source: Ps5ProjectEntry entry }]) return;
        string? target = await AppHost.Dialogs.AskTextAsync(T("Place in the package"), T($"Path of {Path.GetFileName(entry.Source)} in the package."), entry.Target, T("Change"),
            "sce_sys/param.json");
        if (target is null || target == entry.Target) return;
        try
        {
            project.Remove(entry);
            try { project.Add(entry.Source, target, entry.Chunk); }
            catch (UserException) { project.Add(entry.Source, entry.Target, entry.Chunk); throw; }
            MarkChanged();
        }
        catch (Exception ex) { ShowError(ex); }
        ShowEntries();
    }

    [RelayCommand]
    private void EditParam() => AppHost.Navigator.OpenTool("ps5.param", SourceOf("sce_sys/param.json"));

    [RelayCommand]
    private void EditManifest() => AppHost.Navigator.OpenTool("ps5.manifest", SourceOf("manifest.json"));

    /// <summary>Saves the project and opens it in the package builder.</summary>
    [RelayCommand]
    private async Task BuildAsync()
    {
        if ((IsChanged || project.Path is null) && !await SaveAsync(project.Path)) return;
        AppHost.Navigator.OpenTool("ps5.pkg.builder", [project.Path!]);
    }

    private bool HasSelection() => SelectedRows.Count > 0;

    private bool HasOneSelected() => SelectedRows is [{ Source: Ps5ProjectEntry { Target.Length: > 0 } }];

    /// <summary>Opens a file of the project in its editor when it is in the project.</summary>
    private Action<ToolViewModel> SourceOf(string target) => tool =>
    {
        try { if (project.ListFiles(out _).FirstOrDefault(f => f.Target.Equals(target, StringComparison.OrdinalIgnoreCase)) is { } file) tool.UseFiles([file.Source]); }
        catch (UserException) { /* The editor opens empty. */ }
    };

    private async Task OpenAsync(string file)
    {
        if (!await MayDiscardAsync()) return;
        try { project = await Task.Run(() => Ps5Project.Load(file)); }
        catch (Exception ex) { ShowError(ex); return; }
        Show();
        if (project.HasGlobalFilter)
            Result = new ToolResult(T("This project has a filter for all folders. It is used for the package, but not shown here."));
    }

    private async Task ImportAsync(string folder)
    {
        if (!await MayDiscardAsync()) return;
        try { project = await Task.Run(() => Ps5Project.FromFolder(folder)); }
        catch (Exception ex) { ShowError(ex); return; }
        Show();
        MarkChanged();
    }

    internal async Task<bool> SaveAsync(string? path)
    {
        if ((PasscodeError ?? (IsAddOn ? EntitlementKeyError : null)) is { } problem) { Result = new ToolResult(problem) { IsError = true }; return false; }
        path ??= await AppHost.Files.SaveFileAsync(T("Save project"), "ps5.gp5", project.Path is { } old ? Path.GetFileName(old) : "project.gp5", Projects);
        if (path is null) return false;
        try { project.Save(path); }
        catch (Exception ex) { ShowError(ex); return false; }
        IsChanged = false;
        ShowName();
        AppHost.Toasts.Success(T($"{Path.GetFileName(path)} was saved."));
        return true;
    }

    private async Task<bool> MayDiscardAsync()
    {
        if (!IsChanged) return true;
        string? choice = await AppHost.Dialogs.ChooseAsync(T("Save the changes?"), T("The project has changes that are not saved."),
            new DialogChoice("cancel", T("Cancel")), new DialogChoice("discard", T("Discard")), new DialogChoice("save", T("Save"), IsPrimary: true));
        return choice == "discard" || (choice == "save" && await SaveAsync(project.Path));
    }

    private void Add(IReadOnlyList<string> sources)
    {
        if (sources.Count == 0) return;
        Result = null;
        try
        {
            foreach (string source in sources) project.Add(source, $"{TargetFolder.Trim()}/{Path.GetFileName(Path.TrimEndingDirectorySeparator(source))}", (int)(Chunk ?? 0));
            MarkChanged();
        }
        catch (Exception ex) { ShowError(ex); }
        ShowEntries();
    }

    private void MarkChanged()
    {
        IsChanged = true;
        ShowName();
    }

    private void Show()
    {
        isLoading = true;
        (Passcode, IsAddOn, PasscodeError, Result, IsChanged) = (project.Passcode, project.IsAddOn, Ps5Project.CheckPasscode(project.Passcode), null, false);
        (EntitlementKey, EntitlementKeyError) = (project.EntitlementKey, Ps5Project.CheckEntitlementKey(project.EntitlementKey));
        isLoading = false;
        ShowName();
        ShowEntries();
    }

    private void ShowName() => FileText = (project.Path is { } path ? Path.GetFileName(path) : T("New project")) + (IsChanged ? $" ({T("not saved")})" : "");

    private void ShowEntries()
    {
        Rows = [.. project.Entries.Select(e => new TextRow([e.Target.Length == 0 ? T("/ (root of the package)") : e.Target, e.Source,
            e.Chunk.ToString(CultureInfo.InvariantCulture), ListOf([e.IsFolder ? T("Folder") : T("File"), e.Filter])], e))];
        SelectedRows = [];
        _ = CountAsync();
    }

    /// <summary>Counts the files in the background, because folders of games can be large.</summary>
    private async Task CountAsync()
    {
        counting?.Cancel();
        var stop = counting = new CancellationTokenSource();
        var current = project;
        (Summary, HasProblem) = ("", false);
        if (!HasRows) return;
        try
        {
            // The project can change while the files are counted, so a copy is used.
            var copy = Ps5Project.Parse(current.ToBytes(s => s), current.Path);
            var files = await Task.Run(() => copy.ListFiles(out _), stop.Token);
            if (stop.IsCancellationRequested) return;
            Summary = ListOf([Counts.Files(files.Count), ByteSize.Format(files.Sum(f => f.Size))]);
            if (files.All(f => !f.Target.Equals("sce_sys/param.json", StringComparison.OrdinalIgnoreCase)))
                (Summary, HasProblem) = (Sentences(Sentence(Summary), T("sce_sys/param.json is missing. Every package needs it.")), true);
        }
        catch (OperationCanceledException) { /* A newer change is counted. */ }
        catch (Exception ex) when (ex is UserException or IOException or UnauthorizedAccessException)
        {
            if (!stop.IsCancellationRequested) (Summary, HasProblem) = (UserException.Describe(ex), true);
        }
    }
}
