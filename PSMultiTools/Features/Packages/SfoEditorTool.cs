using System.Collections.ObjectModel;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Formats;
using PSMultiTools.Services;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Packages;

/// <summary>One line of the table with all parameters.</summary>
public sealed record SfoRow(string Key, string Value, string Label, string Kind, string Size);

/// <summary>Creates and edits PARAM.SFO files of PS3, PS4, PSP and PS Vita: a form with the known values and a table with everything.</summary>
public sealed partial class SfoEditorTool : ToolViewModel
{
    private const string DialogKey = "sfo.editor";
    private static readonly FileType SfoFiles = new("PARAM.SFO", "*.sfo");
    private bool isBuilding;

    /// <summary>The file with all changes.</summary>
    public SfoFile File { get; private set; } = new();

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsEmpty))]
    public partial bool HasFile { get; private set; }

    public bool IsEmpty => !HasFile;

    /// <summary>Path of the file on the disk, or null for a new one.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(FileText))]
    public partial string? FilePath { get; private set; }

    /// <summary>Name of a file that was never saved.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(FileText))]
    public partial string NewName { get; private set; } = "";

    public string FileText => FilePath ?? NewName;

    [ObservableProperty]
    public partial bool IsChanged { get; private set; }

    public override bool HasUnsavedChanges => HasFile && IsChanged;

    public IReadOnlyList<ConsoleInfo> Consoles { get; } = [.. SfoKeys.Consoles.Select(ConsoleInfo.Of)];

    /// <summary>Which parameters the form offers. Found out from the file, can be changed for unusual ones.</summary>
    [ObservableProperty]
    public partial ConsoleInfo? SelectedConsole { get; set; }

    public ObservableCollection<SfoSection> Sections { get; } = [];

    /// <summary>Titles in other languages.</summary>
    public ObservableCollection<SfoField> Languages { get; } = [];

    /// <summary>Languages the file does not have yet.</summary>
    [ObservableProperty]
    public partial IReadOnlyList<SfoChoice> MissingLanguages { get; private set; } = [];

    public ObservableCollection<SfoRow> Rows { get; } = [];

    [ObservableProperty]
    public partial SfoRow? SelectedRow { get; set; }

    /// <summary>The fields next to the table, null when nothing is selected.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasRowEditor))]
    public partial SfoRowEditor? RowEditor { get; private set; }

    public bool HasRowEditor => RowEditor is not null;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsForm), nameof(IsTable))]
    public partial int SelectedTab { get; set; }

    public bool IsForm => SelectedTab == 0;

    public bool IsTable => SelectedTab == 1;

    public IReadOnlyList<string> Tabs { get; } = [T("Form"), T("All parameters")];

    public IReadOnlyList<SfoPreset> Presets => SfoPresets.All;

    public override void UseFiles(IReadOnlyList<string> files) => _ = OpenAsync(files[0]);

    /// <summary>Opens a PARAM.SFO, or the one inside of a folder with a game.</summary>
    public async Task OpenAsync(string path)
    {
        if (!await MayLeaveAsync()) return;
        Result = null;
        try
        {
            string file = Directory.Exists(path) ? await Task.Run(() => FindInFolder(path)) : path;
            Show(await Task.Run(() => SfoFile.Load(file)), file, "");
        }
        catch (Exception ex) { ShowError(ex); }
    }

    /// <summary>Shows parameters that come from a package. Saving asks for a file name.</summary>
    public async Task ShowCopyAsync(SfoFile sfo, string name)
    {
        if (await MayLeaveAsync()) Show(sfo.Clone(), null, T($"Copy of {name}"));
    }

    /// <summary>Changes one parameter. Returns the reason when the value does not fit.</summary>
    internal string? Change(string key, Action<SfoFile> change)
    {
        try { change(File); }
        catch (UserException ex) { return ex.Message; }
        IsChanged = true;
        RefreshRow(key);
        // The meaning of the attributes depends on the category, and the content ID is compared with the title ID.
        if (key == "CATEGORY") RebuildFlags();
        if (key is "TITLE_ID") foreach (var field in Sections.SelectMany(s => s.Fields).Where(f => f.Key == "CONTENT_ID")) field.CheckAgain();
        return null;
    }

    internal void Remove(string key)
    {
        if (!File.Remove(key)) return;
        IsChanged = true;
        Build();
    }

    /// <summary>Takes over a change from the table.</summary>
    internal void TableChanged(string key)
    {
        IsChanged = true;
        Build();
        SelectedRow = Rows.FirstOrDefault(r => r.Key == key);
    }

    partial void OnSelectedConsoleChanged(ConsoleInfo? value)
    {
        if (!isBuilding && HasFile) BuildForm();
    }

    partial void OnSelectedRowChanged(SfoRow? value)
    {
        if (value is not null && File.Find(value.Key) is { } entry) RowEditor = new SfoRowEditor(this, entry);
        else if (RowEditor is { IsNew: false }) RowEditor = null;
    }

    private void Show(SfoFile sfo, string? path, string name)
    {
        (File, FilePath, NewName) = (sfo, path, name);
        isBuilding = true;
        SelectedConsole = ConsoleInfo.Of(sfo.Console ?? SelectedConsole?.Id ?? ConsoleId.PS4);
        isBuilding = false;
        HasFile = true;
        RowEditor = null;
        Build();
        IsChanged = path is null;
    }

    private void Build()
    {
        BuildForm();
        string? selected = SelectedRow?.Key;
        Rows.Clear();
        foreach (var entry in File.Entries) Rows.Add(ToRow(entry));
        SelectedRow = Rows.FirstOrDefault(r => r.Key == selected);
    }

    private void BuildForm()
    {
        var console = SelectedConsole!.Id;
        var known = SfoKeys.For(console).Where(k => k.Display != SfoDisplay.Data && (!k.IsRare || File.Find(k.Key) is not null)).ToList();
        Sections.Clear();
        Sections.Add(new SfoSection(T("General"), [.. known.Where(k => k.Display is not (SfoDisplay.Flags or SfoDisplay.LongText)).Select(CreateField)]));
        if (known.Where(k => k.Display == SfoDisplay.LongText).ToList() is { Count: > 0 } texts) Sections.Add(new SfoSection(T("Texts"), [.. texts.Select(CreateField)]));
        foreach (var flags in known.Where(k => k.Display == SfoDisplay.Flags)) Sections.Add(new SfoSection(flags.Label, [CreateField(flags)]));

        Languages.Clear();
        foreach (var entry in File.Entries.Where(e => !e.IsNumber && SfoKeys.LanguageOf(e.Key) is not null)) Languages.Add(new SfoTextField(this, SfoKeys.Find(entry.Key, console)!));
        MissingLanguages = [.. SfoKeys.TitleLanguages(console).Where(l => File.Find(l.Value) is null), .. console == ConsoleId.Vita ? SfoKeys.TitleLanguages(console, "STITLE").Where(l => File.Find(l.Value) is null).Select(l => l with { Label = T($"{l.Label}, short title") }) : []];
    }

    private void RebuildFlags()
    {
        for (int i = 0; i < Sections.Count; i++)
            if (Sections[i].Fields is [SfoFlagsField { Key: "ATTRIBUTE" } field]) Sections[i] = new SfoSection(field.Label, [CreateField(field.Info)]);
    }

    private SfoField CreateField(SfoKeyInfo info)
    {
        // A file can store a known key in another form. Then the table is the right place to edit it.
        bool fits = File.Find(info.Key) is not { } entry || entry.IsNumber == (info.Type == SfoType.Number);
        return info.Display switch
        {
            _ when !fits => new SfoTextField(this, info with { Type = SfoType.Text, Display = SfoDisplay.Text }),
            SfoDisplay.Choice => new SfoChoiceField(this, info),
            SfoDisplay.Number => new SfoNumberField(this, info),
            SfoDisplay.Version => new SfoVersionField(this, info),
            SfoDisplay.Flags => new SfoFlagsField(this, info, SfoKeys.FlagsOf(info.Key, SelectedConsole!.Id, File.Text("CATEGORY"))),
            _ => new SfoTextField(this, info),
        };
    }

    private void RefreshRow(string key)
    {
        if (File.Find(key) is not { } entry) return;
        int index = Rows.ToList().FindIndex(r => r.Key == key);
        bool selected = SelectedRow?.Key == key;
        if (index >= 0) Rows[index] = ToRow(entry);
        else Rows.Insert(File.Entries.ToList().IndexOf(entry), ToRow(entry));
        if (selected) SelectedRow = Rows.First(r => r.Key == key);
    }

    private SfoRow ToRow(SfoEntry entry)
    {
        string value = entry.IsNumber ? $"{entry.Number} (0x{entry.Number:X})" : entry.IsData ? Convert.ToHexString(entry.Data[..Math.Min(entry.Length, 40)]) : entry.Text.ReplaceLineEndings(" ");
        string kind = entry.IsNumber ? T("Number") : entry.IsData ? T("Data") : T("Text");
        return new SfoRow(entry.Key, value, SfoKeys.Find(entry.Key, SelectedConsole?.Id)?.Label ?? "", kind, $"{entry.Length} / {entry.MaxLength}");
    }

    private async Task<bool> MayLeaveAsync()
        => !HasFile || !IsChanged || await AppHost.Dialogs.ConfirmAsync(T("Unsaved changes"), FilePath is { } path ? T($"The changes to {Path.GetFileName(path)} are not saved.") : T("The changes to the new file are not saved."), T("Discard changes"), dangerous: true);

    private static string FindInFolder(string folder)
    {
        string[] places = ["PS3_GAME", "PSP_GAME", "sce_sys", ""];
        return places.Select(p => Path.Combine(folder, p)).Where(Directory.Exists).SelectMany(p => Directory.EnumerateFiles(p, "PARAM.SFO", FileNames.TopFiles)).FirstOrDefault()
            ?? throw new UserException(T($"{Path.GetFileName(folder)} contains no PARAM.SFO."));
    }

    [RelayCommand]
    private async Task NewAsync(SfoPreset preset)
    {
        if (!await MayLeaveAsync()) return;
        Result = null;
        Show(preset.Create(), null, T($"New file: {preset.Name}"));
    }

    [RelayCommand]
    private async Task ChooseFileAsync()
    {
        if (await AppHost.Files.OpenFileAsync(T("Open PARAM.SFO"), DialogKey, SfoFiles) is { } path) await OpenAsync(path);
    }

    [RelayCommand]
    private Task SaveAsync() => FilePath is { } path ? SaveToAsync(path) : SaveAsAsync();

    [RelayCommand]
    private async Task SaveAsAsync()
    {
        if (await AppHost.Files.SaveFileAsync(T("Save PARAM.SFO"), DialogKey, FilePath is { } path ? Path.GetFileName(path) : SelectedConsole?.Id is ConsoleId.PS4 or ConsoleId.Vita ? "param.sfo" : "PARAM.SFO", SfoFiles) is { } target) await SaveToAsync(target);
    }

    /// <summary>Writes the file. Refused while a field holds a value that does not fit.</summary>
    internal async Task SaveToAsync(string path)
    {
        // A value next to the table counts, also when "Apply" was not pressed. The reason for a refusal is shown there.
        if (IsTable && RowEditor is { IsDirty: true } row && !row.TryApply()) return;
        var wrong = Sections.SelectMany(s => s.Fields).Concat(Languages).Where(f => f.HasError).ToList();
        if (wrong.Count > 0)
        {
            await AppHost.Dialogs.MessageAsync(T("Check the marked fields"), T($"These values were not applied: {ListOf(wrong.Select(f => f.Label))}. Correct them, then save again."));
            return;
        }
        Result = null;
        try
        {
            byte[] data = File.ToBytes();
            await Task.Run(() => OutputFile.WriteAllBytes(path, data));
            (FilePath, IsChanged) = (path, false);
            AppHost.Toasts.Success(T($"{Path.GetFileName(path)} was saved."), new ToastAction(T("Open folder"), () => SystemOpen.Reveal(path)));
        }
        catch (Exception ex) { ShowError(ex); }
    }

    [RelayCommand]
    private void AddLanguage(SfoChoice language)
    {
        var info = SfoKeys.Find(language.Value, SelectedConsole!.Id)!;
        File.Set(language.Value, File.Text(language.Value.StartsWith("STITLE", StringComparison.Ordinal) ? "STITLE" : "TITLE"), info.MaxLength);
        TableChanged(language.Value);
    }

    [RelayCommand]
    private void AddParameter()
    {
        SelectedRow = null;
        SelectedTab = 1;
        RowEditor = new SfoRowEditor(this, null);
    }

    [RelayCommand]
    private void OpenDocumentation(string address) => SystemOpen.Url(address);
}
