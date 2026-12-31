using System.Collections.ObjectModel;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using AvaloniaEdit.Document;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Formats;
using PSMultiTools.Core.Net;
using PSMultiTools.Core.Packages;
using PSMultiTools.Core.Ps5;
using PSMultiTools.Dialogs;
using PSMultiTools.Features.Shared;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps5Library;

/// <summary>
/// Editor for param.json and manifest.json: one row per value, or the plain text. The text is what gets saved.
/// A changed row replaces only its own part of the text, so everything the program does not know stays.
/// </summary>
public sealed partial class JsonEditorTool : ToolViewModel
{
    private const string LastConsolePath = "ps5.json.path";
    private readonly JsonGroup others;
    private JsonFile? file;
    private byte[] savedData = [];
    private string savedText = "";
    private bool isUpdating;
    private bool isUnread;
    private int edits;

    public JsonEditorTool(JsonFileType type)
    {
        FileType = type;
        others = new JsonGroup(T("Other values"), []);
        Groups = [.. type.Groups.Select(g => new JsonGroup(g.Name, g.Keys.Select(k => JsonKeyRow.Create(this, k)))), others];
        SelectedGroup = Groups[0];
        Document.TextChanged += OnTextChanged;
        Document.UndoStack.PropertyChanged += (_, _) => { UndoCommand.NotifyCanExecuteChanged(); RedoCommand.NotifyCanExecuteChanged(); };
    }

    /// <summary>Raised on the UI thread after a file was saved, with its new content.</summary>
    internal static PageEvent<(JsonSource Source, byte[] Data)> Saved { get; } = new();

    /// <summary>Asks the view to show a place in the text.</summary>
    public event Action<int, int>? PlaceRequested;

    public JsonFileType FileType { get; }

    public TextDocument Document { get; } = new();

    public IReadOnlyList<JsonGroup> Groups { get; }

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsOthersShown))]
    public partial JsonGroup SelectedGroup { get; set; }

    public bool IsOthersShown => ReferenceEquals(SelectedGroup, others);

    /// <summary>Things in the file that look wrong.</summary>
    public ObservableCollection<JsonIssue> Issues { get; } = [];

    public bool HasIssues => Issues.Count > 0 && Problem is null;

    /// <summary>The place the file came from, null for a new file.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(PlaceText))]
    public partial JsonSource? Source { get; private set; }

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasNoFile))]
    [NotifyCanExecuteChangedFor(nameof(SaveCommand), nameof(SaveAsCommand))]
    public partial bool HasFile { get; private set; }

    public bool HasNoFile => !HasFile;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(PlaceText))]
    public partial bool IsChanged { get; private set; }

    /// <summary>Also true for values that are typed only in part, although they are not in the text yet.</summary>
    public override bool HasUnsavedChanges => HasFile && (IsChanged || Groups.SelectMany(g => g.Rows).Any(r => r.IsInvalid));

    /// <summary>Title of the application in the file.</summary>
    [ObservableProperty]
    public partial string FileTitle { get; private set; } = "";

    public string PlaceText => (Source?.Place ?? T($"New {FileType.FileName}, not saved yet"))
        + (Source?.IsReadOnly == true ? $" ({T("read-only")})" : "") + (IsChanged && Source is not null ? $" ({T("changed")})" : "");

    /// <summary>Why the text cannot be read, or null.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasProblem), nameof(CanEditRows), nameof(HasIssues))]
    public partial JsonProblem? Problem { get; private set; }

    public bool HasProblem => Problem is not null;

    public bool CanEditRows => Problem is null;

    /// <summary>True when the text has comments, which are lost when it is saved.</summary>
    [ObservableProperty]
    public partial bool HasExtras { get; private set; }

    /// <summary>True for the plain text, false for the rows.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsRowsShown))]
    public partial bool IsTextShown { get; set; }

    public bool IsRowsShown => !IsTextShown;

    public bool IsParam => ReferenceEquals(FileType, JsonFileType.Param);

    /// <summary>Text of the page while nothing is open.</summary>
    public string StartText => IsParam ? T("Open a param.json, a backup folder or a PS5 package, or drop it here.") : T("Open the manifest.json of an app, or drop it here.");

    // --- Opening ---

    public override void UseFiles(IReadOnlyList<string> files) => _ = OpenPathAsync(files[0]);

    /// <summary>Opens a file, the file inside of a backup folder, or the param.json of a package.</summary>
    public async Task OpenPathAsync(string path)
    {
        if (Directory.Exists(path))
        {
            string wanted = IsParam ? Path.Combine(path, "sce_sys", FileType.FileName) : Path.Combine(path, FileType.FileName);
            if (File.Exists(wanted)) { await OpenAsync(new JsonFileSource(wanted)); return; }
            if (!await AppHost.Dialogs.ConfirmAsync(T($"Create {FileType.FileName}"), T($"{Path.GetFileName(path)} has no {FileType.FileName}."), T("Create")) || !await MayLeaveAsync()) return;
            Show(new JsonFileSource(wanted), [], FileType.Templates[0].Text());
            return;
        }
        if (IsParam && await Task.Run(() => FileInspector.Identify(path)) == FileKind.Ps5Package) await OpenAsync(new JsonPackageSource(path));
        else await OpenAsync(new JsonFileSource(path));
    }

    public async Task OpenAsync(JsonSource source)
    {
        if (IsBusy || !await MayLeaveAsync()) return;
        Result = null;
        try
        {
            byte[]? data = null;
            if (source is JsonConsoleSource) await RunJobAsync(T($"Reading {source.Name}"), async operation => { data = await source.ReadAsync(operation); return null; });
            else data = await Task.Run(() => source.ReadAsync(Operation.None));
            if (data is not null) Show(source, data, JsonFile.Decode(data, source.Name));
        }
        catch (Exception ex) { ShowError(ex); }
    }

    [RelayCommand]
    private async Task OpenFileAsync()
    {
        FileType[] types = IsParam ? [new("param.json", "*.json"), new(T("PS5 packages"), "*.pkg")] : [new("manifest.json", "*.json")];
        if (await AppHost.Files.OpenFileAsync(T($"Open {FileType.FileName}"), Info.Id, types) is { } path) await OpenPathAsync(path);
    }

    /// <summary>Opens a file by its path on the console, for example of an installed application.</summary>
    [RelayCommand]
    private async Task OpenConsoleAsync()
    {
        if (await ConsoleAddressPrompt.RequireAsync(ConsoleId.PS5) is not { } address) return;
        string key = $"{LastConsolePath}.{FileType.FileName}", example = IsParam ? "/data/homebrew/PPSA01234/sce_sys/param.json" : "/data/homebrew/App/manifest.json";
        string? path = await AppHost.Dialogs.AskTextAsync(T("Open from the console"), T("Full path of the file on the console."), AppHost.Settings.Values.GetValueOrDefault(key) ?? "", T("Open"), example,
            t => t.StartsWith('/') && t.EndsWith(".json", StringComparison.OrdinalIgnoreCase) ? null : T("Enter a path that starts with / and ends with .json."));
        if (path is null) return;
        AppHost.SettingsStore.Update(s => s.Values[key] = path);
        await OpenAsync(new JsonConsoleSource(address, path));
    }

    [RelayCommand]
    private async Task NewAsync(JsonTemplate template)
    {
        if (!await MayLeaveAsync()) return;
        Result = null;
        Show(null, [], template.Text());
    }

    /// <summary>Asks before changes are lost. False means that the user wants to stay.</summary>
    private async Task<bool> MayLeaveAsync()
    {
        if (!HasUnsavedChanges) return true;
        string? answer = await AppHost.Dialogs.ChooseAsync(T("Save the changes?"), T($"{Source?.Name ?? FileType.FileName} was changed."),
            new("cancel", T("Cancel")), new("discard", T("Discard"), IsDangerous: true), new("save", T("Save"), IsPrimary: true));
        if (answer == "save") { await SaveAsync(); return !HasUnsavedChanges; }
        return answer == "discard";
    }

    private void Show(JsonSource? source, byte[] data, string text)
    {
        isUpdating = true;
        Document.Text = text;
        Document.UndoStack.ClearAll();
        isUpdating = false;
        savedData = data;
        // New files count as changed only after the user edited them.
        savedText = text;
        file = null;
        Source = source;
        HasFile = true;
        ReadText();
        if (HasProblem) IsTextShown = true;
    }

    // --- Editing ---

    /// <summary>Changes the file for a row. The other rows are read again.</summary>
    /// <param name="row">The row the user is typing in, or null when all rows have to be read again.</param>
    internal bool Change(JsonRow? row, Action<JsonObject> edit)
    {
        if (file is null || HasProblem) return false;
        try { edit(file.Root); }
        catch (UserException ex)
        {
            AppHost.Toasts.Error(ex.Message);
            // The tree may be changed in parts, the text is still complete.
            ReadText();
            return false;
        }
        Replace(file.ToText(), row);
        ShowState(row);
        return true;
    }

    /// <summary>Replaces only the part of the text that differs. Typing in one row is one step for Undo.</summary>
    private void Replace(string text, JsonRow? row)
    {
        string old = Document.Text;
        if (old == text) return;
        int limit = Math.Min(old.Length, text.Length), start = 0, end = 0;
        while (start < limit && old[start] == text[start]) start++;
        while (end < limit - start && old[^(end + 1)] == text[^(end + 1)]) end++;
        isUpdating = true;
        if (row is not null && ReferenceEquals(Document.UndoStack.LastGroupDescriptor, row)) Document.UndoStack.StartContinuedUndoGroup(row);
        else Document.UndoStack.StartUndoGroup(row);
        Document.Replace(start, old.Length - start - end, text[start..^end]);
        Document.UndoStack.EndUndoGroup();
        isUpdating = false;
    }

    private void OnTextChanged(object? sender, EventArgs e)
    {
        if (isUpdating) return;
        IsChanged = Document.Text != savedText;
        isUnread = true;
        _ = ReadLaterAsync();
    }

    /// <summary>Waits until the user stops typing.</summary>
    private async Task ReadLaterAsync()
    {
        int edit = ++edits;
        await Task.Delay(300);
        if (edit == edits && isUnread) ReadText();
    }

    /// <summary>Reads the text again after it was typed, loaded or taken back.</summary>
    private void ReadText()
    {
        isUnread = false;
        if (!HasFile) return;
        var parsed = JsonFile.TryParse(Document.Text, out var problem);
        Problem = problem;
        if (parsed is null)
        {
            IsChanged = Document.Text != savedText;
            // While the user is typing the last valid state stays. A damaged file that was just opened has none.
            if (file is null) ShowEmpty();
            return;
        }
        file = parsed;
        ShowState(null);
    }

    private void ShowEmpty()
    {
        others.Rows.Clear();
        foreach (var group in Groups)
        {
            foreach (var row in group.Rows) row.Read([]);
            group.Update();
        }
        (HasExtras, FileTitle) = (false, "");
        Issues.Clear();
        OnPropertyChanged(nameof(HasIssues));
    }

    private void ShowState(JsonRow? row)
    {
        var root = file!.Root;
        foreach (var group in Groups)
        {
            if (ReferenceEquals(group, others)) UpdateOthers(root, row);
            else
                foreach (var each in group.Rows)
                    if (ReferenceEquals(each, row)) each.Validate(root);
                    else each.Read(root);
            group.Update();
        }
        HasExtras = file.HasExtras;
        IsChanged = Document.Text != savedText;
        FileTitle = TitleOf(root);
        Issues.Clear();
        foreach (var issue in FileType.Check(root)) Issues.Add(issue);
        OnPropertyChanged(nameof(HasIssues));
    }

    private void UpdateOthers(JsonObject root, JsonRow? row)
    {
        var unknown = FileType.FindUnknown(root);
        if (!unknown.Select(p => string.Join('\n', p)).SequenceEqual(others.Rows.Select(r => string.Join('\n', r.Path))))
        {
            others.Rows.Clear();
            foreach (string[] path in unknown) others.Rows.Add(new JsonRawRow(this, path));
        }
        foreach (var each in others.Rows)
            if (ReferenceEquals(each, row)) each.Validate(root);
            else each.Read(root);
    }

    private string TitleOf(JsonObject root)
    {
        string title = IsParam ? root.Text("localizedParameters", root.Text("localizedParameters", JsonRegions.DefaultLanguage), JsonRegions.TitleName) : root.Text("applicationName");
        return string.Join("  ", new[] { title.Trim(), root.Text("titleId").Trim() }.Where(t => t.Length > 0));
    }

    [RelayCommand(CanExecute = nameof(CanUndo))]
    private void Undo()
    {
        Document.UndoStack.Undo();
        ReadText();
    }

    [RelayCommand(CanExecute = nameof(CanRedo))]
    private void Redo()
    {
        Document.UndoStack.Redo();
        ReadText();
    }

    private bool CanUndo => Document.UndoStack.CanUndo;

    private bool CanRedo => Document.UndoStack.CanRedo;

    /// <summary>Adds a value that has no own row, for example of a newer firmware.</summary>
    [RelayCommand]
    private async Task AddValueAsync()
    {
        var name = new TextField(T("Key"))
        {
            IsRequired = true, IsCode = true, Placeholder = "newKey", Help = T("A dot separates groups: pubtools.toolVersion."),
            Validate = t => t.Split('.').Any(p => p.Length == 0) ? T("Enter a name such as newKey or group.newKey.") : null,
        };
        var value = new TextField(T("Value")) { IsRequired = true, IsCode = true, Placeholder = T("12, true or text"), Help = T("Lists and groups are written as JSON: [1, 2] or { \"a\": 1 }.") };
        if (!await AppHost.Dialogs.ShowAsync(new FieldDialog(name, value) { Title = T("Add value"), ConfirmLabel = T("Add") })) return;
        JsonNode? node;
        try { node = JsonNode.Parse(value.Value); }
        catch (JsonException) { node = value.Value; }
        Change(null, root => root.Put(name.Value.Split('.'), node));
    }

    [RelayCommand]
    private void ShowIssue(JsonIssue issue)
    {
        IsTextShown = false;
        SelectedGroup = Groups.FirstOrDefault(g => g.Rows.Any(r => r.KeyName == issue.Path)) ?? SelectedGroup;
    }

    /// <summary>Jumps to the error in the text.</summary>
    [RelayCommand]
    private void ShowProblem()
    {
        IsTextShown = true;
        if (Problem is { Line: > 0 } problem) PlaceRequested?.Invoke(problem.Line, problem.Column);
    }

    [RelayCommand]
    private void ShowRows() => IsTextShown = false;

    [RelayCommand]
    private void ShowPlainText() => IsTextShown = true;

    [RelayCommand]
    private static void OpenWiki() => SystemOpen.Url("https://www.psdevwiki.com/ps5/Param.json");

    // --- Saving ---

    [RelayCommand(CanExecute = nameof(HasFile))]
    private async Task SaveAsync()
    {
        if (Source is null or { IsReadOnly: true }) await SaveAsAsync();
        else await SaveToAsync(Source);
    }

    [RelayCommand(CanExecute = nameof(HasFile))]
    private async Task SaveAsAsync()
    {
        if (!await MaySaveAsync()) return;
        if (await AppHost.Files.SaveFileAsync(T($"Save {FileType.FileName}"), Info.Id, FileType.FileName, new FileType(FileType.FileName, "*.json")) is { } path)
            await WriteAsync(new JsonFileSource(path));
    }

    private async Task SaveToAsync(JsonSource target)
    {
        if (await MaySaveAsync()) await WriteAsync(target);
    }

    /// <summary>Texts with errors are not saved. Values that look wrong need a confirmation.</summary>
    private async Task<bool> MaySaveAsync()
    {
        if (IsBusy) return false;
        // Reading the text discards values that are typed only in part, and these have to be reported.
        if (isUnread) ReadText();
        if (Problem is { } problem)
        {
            ShowProblem();
            await AppHost.Dialogs.MessageAsync(T("The text has an error"), T($"{problem} The console would not be able to read the file."));
            return false;
        }
        if (Groups.SelectMany(g => g.Rows).FirstOrDefault(r => r.IsInvalid) is { } invalid)
        {
            ShowIssue(new JsonIssue(invalid.KeyName, ""));
            await AppHost.Dialogs.MessageAsync(T("A value is not complete"), T($"Correct \"{invalid.Label}\" first."));
            return false;
        }
        return !HasIssues || await AppHost.Dialogs.ConfirmAsync(T("Save with warnings"), T("These values look wrong. The console may ignore the file."), T("Save"),
            details: string.Join('\n', Issues.Select(i => i.Text)));
    }

    private async Task WriteAsync(JsonSource target)
    {
        // Comments are no valid JSON, so they are left out.
        if (HasExtras) { Replace(file!.ToText(), null); ReadText(); }
        string text = Document.Text;
        byte[] data = Encoding.UTF8.GetBytes(text);
        Result = null;
        try
        {
            bool isSaved = false;
            if (target is JsonConsoleSource)
                await RunJobAsync(T($"Saving {target.Name}"), async operation =>
                {
                    if (!await IsUntouchedAsync(target, operation)) return null;
                    await target.SaveAsync(data, operation);
                    isSaved = true;
                    return null;
                });
            else if (await IsUntouchedAsync(target, Operation.None))
            {
                await Task.Run(() => target.SaveAsync(data, Operation.None));
                isSaved = true;
            }
            if (!isSaved) return;
        }
        catch (Exception ex) { ShowError(ex); return; }

        (Source, savedText, savedData) = (target, text, data);
        IsChanged = Document.Text != savedText;
        AppHost.Toasts.Success(target is JsonConsoleSource ? T($"{target.Name} was saved on the console.") : T($"{target.Name} was saved."));
        Saved.Raise((target, data));
    }

    /// <summary>Asks when the file was changed by another program since it was opened, or created where a new one belongs.</summary>
    private async Task<bool> IsUntouchedAsync(JsonSource target, Operation operation)
    {
        if (target != Source) return true;
        byte[] present;
        try { present = await target.ReadAsync(operation); }
        // A deleted file is written again.
        catch (Exception ex) when (ex is UserException or FileNotFoundException or DirectoryNotFoundException) { return true; }
        return present.AsSpan().SequenceEqual(savedData)
            || await AppHost.Dialogs.ConfirmAsync(T("Replace the file?"), T($"{target.Name} was changed by another program after you opened it."), T("Replace"), dangerous: true);
    }
}
