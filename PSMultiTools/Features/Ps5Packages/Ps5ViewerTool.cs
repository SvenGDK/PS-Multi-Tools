using System.Collections.ObjectModel;
using System.Globalization;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Packages;
using PSMultiTools.Services;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Ps5Packages;

/// <summary>One of the views of a package: a table or a text.</summary>
public sealed record ViewerTab(string Title, IReadOnlyList<TextColumn> Columns, IReadOnlyList<TextRow> Rows, string Text = "")
{
    /// <summary>Files of this view can be saved.</summary>
    public bool HasFiles => Rows.Count > 0 && Rows[0].Source is not null;

    public string Label => Rows.Count > 0 ? string.Create(CultureInfo.CurrentCulture, $"{Title} ({Rows.Count:N0})") : Title;
}

/// <summary>Shows title, pictures, param.json, tables and files of PS5 packages and saves single parts.</summary>
public sealed partial class Ps5ViewerTool : ToolViewModel
{
    private static string FilesTitle => T("Files");
    private static readonly FileType Packages = new(Mark("PS5 packages"), "*.pkg");
    private CancellationTokenSource? loading;
    private string path = "";
    private string? configuration;
    private string? param;
    private byte[]? icon;
    private byte[]? background;

    public override bool FillsWindow => true;

    public AppInfoField Details { get; } = new();

    public ObservableCollection<ViewerTab> Tabs { get; } = [];

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsStart))]
    public partial bool IsOpen { get; private set; }

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsStart))]
    public partial bool IsLoading { get; private set; }

    public bool IsStart => !IsOpen && !IsLoading;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(Columns), nameof(Text), nameof(HasTable), nameof(HasText), nameof(CanSaveRows), nameof(NeedsPasscode))]
    public partial ViewerTab? SelectedTab { get; set; }

    public IReadOnlyList<TextColumn> Columns => SelectedTab?.Columns ?? [];
    public string Text => SelectedTab?.Text ?? "";

    [ObservableProperty]
    public partial IReadOnlyList<TextRow> Rows { get; private set; } = [];

    /// <summary>Rows that are marked in the table, set by the view.</summary>
    public IReadOnlyList<TextRow> SelectedRows { get; set => SetProperty(ref field, value, nameof(SelectedRows)); } = [];

    [ObservableProperty]
    public partial string Search { get; set; } = "";

    [ObservableProperty]
    public partial string Passcode { get; set; } = Ps5Project.DefaultPasscode;

    /// <summary>Why the files of the app are not listed.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(NeedsPasscode))]
    public partial string FilesProblem { get; private set; } = "";

    /// <summary>A package for debug mode with an own passcode.</summary>
    public bool NeedsPasscode => SelectedTab?.Title == FilesTitle && FilesProblem.Length > 0;

    public bool HasTable => SelectedTab is { Text.Length: 0 };
    public bool HasText => SelectedTab is { Text.Length: > 0 };
    public bool CanSaveRows => SelectedTab?.HasFiles == true;
    public bool HasConfiguration => configuration is not null;
    public bool HasParam => param is not null;
    public bool HasIcon => icon is not null;
    public bool HasBackground => background is not null;

    public override void UseFiles(IReadOnlyList<string> files) => _ = LoadAsync(files[0]);

    partial void OnSelectedTabChanged(ViewerTab? value) => ShowRows();

    partial void OnSearchChanged(string value) => ShowRows();

    [RelayCommand]
    private async Task OpenAsync()
    {
        if (await AppHost.Files.OpenFileAsync(T("PS5 package"), "ps5.pkg", Packages) is { } file) await LoadAsync(file);
    }

    [RelayCommand]
    private void Extract() => AppHost.Navigator.OpenTool("ps5.pkg.extractor", [path]);

    [RelayCommand]
    private Task SaveConfigurationAsync() => SaveAsync("package-configuration.xml", configuration is null ? null : System.Text.Encoding.UTF8.GetBytes(configuration));

    [RelayCommand]
    private Task SaveParamAsync() => SaveAsync("param.json", param is null ? null : System.Text.Encoding.UTF8.GetBytes(param));

    [RelayCommand]
    private Task SaveIconAsync() => SaveAsync("icon0.png", icon);

    [RelayCommand]
    private Task SaveBackgroundAsync() => SaveAsync("pic0.png", background);

    /// <summary>Opens the image again with the entered passcode.</summary>
    [RelayCommand]
    private async Task UnlockAsync()
    {
        if (Ps5Project.CheckPasscode(Passcode.Trim()) is { } problem) { FilesProblem = problem; return; }
        await ListFilesAsync(path, loading?.Token ?? default);
        SelectedTab = Tabs.FirstOrDefault(t => t.Title == FilesTitle);
    }

    /// <summary>Saves the marked rows: one file with a name of the user, several into a folder.</summary>
    [RelayCommand]
    private async Task SaveRowsAsync()
    {
        int count = SelectedRows.Count(r => r.Source is not null);
        if (count == 0) { AppHost.Toasts.Info(T("Select the files in the list first.")); return; }
        string? target = count == 1
            ? await AppHost.Files.SaveFileAsync(T("Save file"), "ps5.pkg.save", NameOf(SelectedRows.First(r => r.Source is not null))[^1], FileType.Any)
            : await AppHost.Files.OpenFolderAsync(T(count, $"Folder for {count} file", $"Folder for {count} files"), "ps5.pkg.save");
        if (target is not null) await SaveRowsAsync(target);

        static string[] NameOf(TextRow row) => (row.Source is Ps5Entry entry ? entry.Name : ((Ps5ImageFile)row.Source!).Path).Split('/');
    }

    /// <param name="target">A file for one row, a folder for several.</param>
    internal Task SaveRowsAsync(string target)
    {
        var entries = SelectedRows.Select(r => r.Source).OfType<Ps5Entry>().ToList();
        var files = SelectedRows.Select(r => r.Source).OfType<Ps5ImageFile>().ToList();
        int count = entries.Count + files.Count;
        string name = entries.Count > 0 ? entries[0].Name : files[0].Path, package = path, passcode = Passcode.Trim();
        return RunJobAsync(count == 1 ? T($"Saving {name}") : T(count, $"Saving {count} file", $"Saving {count} files"), operation =>
        {
            if (entries.Count > 0)
            {
                using var source = Ps5Package.Open(package);
                foreach (var entry in entries)
                {
                    operation.ThrowIfCancelled();
                    byte[]? decrypted = entry.IsEncrypted ? source.Decrypt(entry, passcode) : null;
                    using var output = new OutputFile(count == 1 ? target : FileNames.CombineInside(target, entry.Name), entry.Size);
                    if (decrypted is null) source.Copy(entry, output.Stream, operation);
                    else output.Stream.Write(decrypted);
                    output.Commit();
                    if (entry.IsEncrypted && decrypted is null) operation.Log(T($"{entry.Name} is encrypted. It is saved as it is."));
                }
            }
            else
            {
                using var image = Ps5Image.Open(package, passcode, operation);
                if (count == 1) image.ExtractFile(files[0], target, operation);
                else image.Extract(target, files, operation);
            }
            return Task.FromResult<ToolResult?>(new ToolResult(count == 1 ? T($"{Path.GetFileName(target)} was saved.") : T(count, $"{count} file was saved.", $"{count} files were saved.")) { OutputPath = target });
        });
    }

    private async Task SaveAsync(string name, byte[]? data)
    {
        if (data is null) return;
        string extension = Path.GetExtension(name);
        if (await AppHost.Files.SaveFileAsync(T("Save file"), "ps5.pkg.save", name,
            new FileType(T($"{extension[1..].ToUpperInvariant()} files"), "*" + extension)) is not { } target) return;
        try
        {
            await Task.Run(() => OutputFile.WriteAllBytes(target, data));
            AppHost.Toasts.Success(T($"{Path.GetFileName(target)} was saved."));
        }
        catch (Exception ex) { ShowError(ex); }
    }

    private async Task LoadAsync(string file)
    {
        loading?.Cancel();
        var stop = loading = new CancellationTokenSource();
        (Result, IsOpen, IsLoading, path, FilesProblem, Search) = (null, false, true, file, "", "");
        Tabs.Clear();
        (configuration, param, icon, background) = (null, null, null, null);
        try
        {
            var details = Details.ShowPackageAsync(file);
            var (tables, entries, isDebug, problem) = await Task.Run(() =>
            {
                using var package = Ps5Package.Open(file);
                configuration = Ps5PackageTables.ReadConfiguration(package);
                (param, icon, background) = (package.ParamJson, package.ReadFile("icon0.png") ?? package.ReadIcon(), package.ReadFile("pic0.png") ?? package.ReadBackground());
                IReadOnlyList<Ps5PackageTable> found;
                string? damage = null;
                try { found = Ps5PackageTables.Read(package, configuration); }
                catch (UserException ex) { (found, damage) = (Ps5PackageTables.Read(package, null), ex.Message); }
                return (found, package.Entries, package.Type == Ps5PackageType.Debug, damage);
            }, stop.Token);
            await details;
            if (stop.IsCancellationRequested) return;
            foreach (var table in tables)
            {
                bool isEntries = table == tables[0];
                Tabs.Add(new ViewerTab(T(table.Title), [.. table.Columns.Select((_, i) => ColumnOf(table, i))],
                    [.. table.Rows.Select((r, i) => new TextRow(r, isEntries ? entries[i] : null))]));
            }
            if (param is not null) Tabs.Insert(1, new ViewerTab("param.json", [], [], param));
            foreach (string name in (string[])[nameof(HasConfiguration), nameof(HasParam), nameof(HasIcon), nameof(HasBackground)]) OnPropertyChanged(name);
            SelectedTab = Tabs[0];
            IsOpen = true;
            if (problem is not null) Result = new ToolResult(problem) { IsWarning = true };
            IsLoading = false;
            if (isDebug) await ListFilesAsync(file, stop.Token);
        }
        catch (OperationCanceledException) { /* Another package was opened. */ }
        catch (Exception ex) { if (!stop.IsCancellationRequested) { Details.Clear(); ShowError(ex); } }
        finally { if (loading == stop) IsLoading = false; }
    }

    /// <summary>Lists the files of the app. This needs the passcode of the creator.</summary>
    private async Task ListFilesAsync(string file, CancellationToken token)
    {
        string passcode = Passcode.Trim();
        ViewerTab tab;
        try
        {
            var files = await Task.Run(() => { using var image = Ps5Image.Open(file, passcode, Operation.None); return image.Files; }, token);
            tab = new ViewerTab(FilesTitle, [new(T("Size"), 120, IsRight: true), new(T("Name"))],
                [.. files.Select(f => new TextRow([f.Size.ToString("N0", CultureInfo.CurrentCulture), f.Path], f))]);
            FilesProblem = "";
        }
        catch (Exception ex) when (ex is UserException or IOException)
        {
            tab = new ViewerTab(FilesTitle, [], []);
            FilesProblem = UserException.Describe(ex);
        }
        if (token.IsCancellationRequested) return;
        if (Tabs.FirstOrDefault(t => t.Title == FilesTitle) is { } old) Tabs.Remove(old);
        Tabs.Insert(1, tab);
    }

    private void ShowRows()
    {
        string text = Search.Trim();
        SelectedRows = [];
        Rows = SelectedTab is not { } tab ? [] : text.Length == 0 ? tab.Rows : [.. tab.Rows.Where(r => r.Cells.Any(c => Contains(c, text)))];
    }

    /// <summary>Names use the remaining space, all other columns are as wide as their longest text.</summary>
    private static TextColumn ColumnOf(Ps5PackageTable table, int index)
    {
        string title = table.Columns[index];
        if (title is "Name" or "Value") return new TextColumn(T(title));
        double width = Math.Max(T(title).Length * 8, table.Rows.Select(r => r[index].Length).DefaultIfEmpty().Max() * 7.6) + 26;
        return new TextColumn(T(title), Math.Clamp(width, 56, 260), IsRight: title is "Size" or "Unpacked",
            IsCode: title is "Offset" or "Language" or "Mode" or "Flag" or "Locus" or "Disps");
    }
}
