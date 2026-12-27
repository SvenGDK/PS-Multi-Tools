using System.Collections.ObjectModel;
using Avalonia.Media.Imaging;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Formats;
using PSMultiTools.Core.Library;
using PSMultiTools.Core.Packages;
using PSMultiTools.Services;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Packages;

/// <summary>A tab of the package page. Slow content is read when the tab is opened for the first time.</summary>
public abstract partial class InfoTab(PackageInfoTool page, PackageInfo package, string title) : ObservableObject
{
    private bool opened;

    public string Title => title;

    [ObservableProperty]
    public partial bool IsLoading { get; private set; }

    protected PackageInfoTool Page => page;

    protected PackageInfo Package => package;

    /// <summary>Loads the content once. Errors are shown on the page.</summary>
    internal async Task OpenAsync(CancellationToken token)
    {
        if (opened) return;
        opened = true;
        IsLoading = true;
        try { await LoadAsync(token); }
        catch (OperationCanceledException) { opened = false; }
        catch (ObjectDisposedException) { opened = false; }
        catch (Exception ex) { page.Report(ex); }
        finally { IsLoading = false; }
    }

    protected virtual Task LoadAsync(CancellationToken token) => Task.CompletedTask;
}

/// <summary>All values of the package.</summary>
public sealed partial class DetailsTab(PackageInfoTool page, PackageInfo package) : InfoTab(page, package, T("Details"))
{
    public IReadOnlyList<DetailRow> Rows => Package.Details;

    [RelayCommand]
    private static Task CopyAsync(DetailRow row) => PackageInfoTool.CopyAsync(row.Value, row.Label);
}

/// <summary>The files inside of the package.</summary>
public sealed partial class FilesTab : InfoTab
{
    private readonly List<PackageFile> selected = [];

    public FilesTab(PackageInfoTool page, PackageInfo package) : base(page, package, T("Files"))
    {
        Note = package.FilesProblem ?? "";
        Visible = package.Files;
    }

    /// <summary>What the list does not contain.</summary>
    public string Note { get; }

    public bool HasNote => Note.Length > 0;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(CountText))]
    public partial IReadOnlyList<PackageFile> Visible { get; private set; }

    [ObservableProperty]
    public partial string Filter { get; set; } = "";

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(CountText))]
    [NotifyCanExecuteChangedFor(nameof(SaveSelectedCommand))]
    public partial int SelectedCount { get; private set; }

    public string CountText => SelectedCount > 0 ? T($"{SelectedCount} selected, {ByteSize.Format(selected.Sum(f => f.Size))}") : ListOf([Counts.Files(Visible.Count(f => !f.IsFolder)), ByteSize.Format(Visible.Sum(f => f.Size))]);

    private bool HasSelection => SelectedCount > 0;

    /// <summary>Called by the view, which knows the selected rows.</summary>
    public void Select(IEnumerable<PackageFile> files)
    {
        selected.Clear();
        selected.AddRange(files);
        SelectedCount = selected.Count;
        OnPropertyChanged(nameof(CountText));
    }

    partial void OnFilterChanged(string value)
        => Visible = value.Trim() is { Length: > 0 } text ? [.. Package.Files.Where(f => Contains(f.Name, text))] : Package.Files;

    /// <summary>The selected files. A selected folder stands for everything in it.</summary>
    internal IReadOnlyList<PackageFile> Chosen()
    {
        var folders = selected.Where(f => f.IsFolder).Select(f => f.Name + "/").ToList();
        return [.. Package.Files.Where(f => selected.Contains(f) || folders.Exists(d => f.Name.StartsWith(d, StringComparison.Ordinal)))];
    }

    [RelayCommand(CanExecute = nameof(HasSelection))]
    private Task SaveSelectedAsync() => SaveAsync(Chosen());

    [RelayCommand]
    private Task SaveAllAsync() => SaveAsync(Visible);

    private async Task SaveAsync(IReadOnlyList<PackageFile> files)
    {
        var readable = files.Where(f => !f.IsEncrypted).ToList();
        if (readable.Count == 0)
        {
            await AppHost.Dialogs.MessageAsync(T("Files are encrypted"), T("The selected files are encrypted and cannot be saved in a readable form."));
            return;
        }
        if (await AppHost.Files.OpenFolderAsync(T("Save files to"), "pkg.info.files") is { } folder) await SaveIntoAsync(readable, files.Count - readable.Count, folder);
    }

    /// <summary>Saves readable files after a question about existing ones.</summary>
    internal async Task SaveIntoAsync(IReadOnlyList<PackageFile> readable, int left, string folder)
    {
        int existing;
        try { existing = await Task.Run(() => readable.Count(f => !f.IsFolder && File.Exists(FileNames.CombineInside(folder, f.Name)))); }
        catch (UserException ex) { Page.Report(ex); return; }
        if (existing > 0 && !await AppHost.Dialogs.ConfirmAsync(T("Replace files"), T(existing, $"{existing} of the files is already in {folder}. Replace it?", $"{existing} of the files are already in {folder}. Replace them?"), T("Replace"))) return;

        await Page.RunAsync(T("Save files"), operation =>
        {
            Package.SaveFiles(readable, folder, operation);
            int count = readable.Count(f => !f.IsFolder);
            string text = count == 1 ? T($"{Path.GetFileName(readable.First(f => !f.IsFolder).Name)} was saved.") : T(count, $"{count} file was saved.", $"{count} files were saved.");
            string output = count == 1 ? FileNames.CombineInside(folder, readable.First(f => !f.IsFolder).Name) : folder;
            return Task.FromResult<ToolResult?>(new ToolResult(Sentences(text, left > 0 ? T(left, $"{left} encrypted file was left out.", $"{left} encrypted files were left out.") : null)) { OutputPath = output });
        });
    }
}

/// <summary>One line of the parameter table.</summary>
public sealed record ParameterRow(string Key, string Value, string Meaning, string Size)
{
    /// <summary>What a screen reader says for the line.</summary>
    public override string ToString() => $"{Key}: {Value}";
}

/// <summary>The PARAM.SFO of the package.</summary>
public sealed partial class ParametersTab : InfoTab
{
    private readonly SfoFile sfo;

    public ParametersTab(PackageInfoTool page, PackageInfo package) : base(page, package, "PARAM.SFO")
    {
        sfo = package.Sfo!;
        Rows = [.. sfo.Entries.Select(e =>
        {
            string value = e.IsNumber ? $"{e.Number} (0x{e.Number:X})" : e.IsData ? Convert.ToHexString(e.Data[..Math.Min(e.Length, 32)]) : e.Text.ReplaceLineEndings(" ");
            string meaning = SfoKeys.Describe(e, sfo);
            var known = SfoKeys.Find(e.Key, sfo.Console);
            return new ParameterRow(e.Key, value, Titled(known?.Label ?? "", meaning == e.Text ? "" : meaning), $"{e.Length} / {e.MaxLength}");
        })];
    }

    public IReadOnlyList<ParameterRow> Rows { get; }

    [ObservableProperty]
    public partial ParameterRow? Selected { get; set; }

    /// <summary>The editor changes the file itself when it is on the disk, otherwise a copy.</summary>
    public string EditLabel => Package.CanSaveFiles ? T("Edit a copy") : T("Edit");

    [RelayCommand]
    private Task CopyAsync() => PackageInfoTool.CopyAsync(string.Join(Environment.NewLine, (Selected is { } row ? [row] : Rows).Select(r => $"{r.Key} = {(sfo.Find(r.Key) is { IsData: false } e ? e.Text : r.Value)}")), Selected?.Key ?? T("All parameters"));

    [RelayCommand]
    private async Task SaveAsync()
    {
        if (await AppHost.Files.SaveFileAsync(T("Save PARAM.SFO"), "sfo.editor", "PARAM.SFO", new FileType("PARAM.SFO", "*.sfo")) is not { } path) return;
        try
        {
            await Task.Run(() => sfo.Save(path));
            AppHost.Toasts.Success(T("PARAM.SFO was saved."), new ToastAction(T("Open folder"), () => SystemOpen.Reveal(path)));
        }
        catch (Exception ex) { Page.Report(ex); }
    }

    [RelayCommand]
    private void Edit() => AppHost.Navigator.OpenTool("sfo.editor", tool =>
    {
        if (Package.CanSaveFiles) _ = ((SfoEditorTool)tool).ShowCopyAsync(sfo, Package.Title);
        else tool.UseFiles([Package.Path]);
    });
}

/// <summary>The param.json of a PS5 package.</summary>
public sealed partial class JsonTab(PackageInfoTool page, PackageInfo package) : InfoTab(page, package, "param.json")
{
    public string Text => Package.Json!;

    [RelayCommand]
    private Task CopyAsync() => PackageInfoTool.CopyAsync(Text, "param.json");

    [RelayCommand]
    private async Task SaveAsync()
    {
        if (await AppHost.Files.SaveFileAsync(T("Save param.json"), "pkg.info.files", "param.json", new FileType(T("JSON files"), "*.json")) is not { } path) return;
        try
        {
            await Task.Run(() => OutputFile.WriteAllText(path, Text));
            AppHost.Toasts.Success(T("param.json was saved."), new ToastAction(T("Open folder"), () => SystemOpen.Reveal(path)));
        }
        catch (Exception ex) { Page.Report(ex); }
    }
}

/// <summary>A picture in the list.</summary>
public sealed partial class PictureItem(string name, long size) : ObservableObject
{
    public string Name => name;

    [ObservableProperty]
    public partial Bitmap? Picture { get; set; }

    [ObservableProperty]
    public partial string Details { get; set; } = ByteSize.Format(size);
}

/// <summary>All pictures of the package.</summary>
public sealed partial class PicturesTab : InfoTab
{
    public PicturesTab(PackageInfoTool page, PackageInfo package) : base(page, package, T("Pictures")) => Items = [.. package.Pictures().Select(f => new PictureItem(f.Name, f.Size))];

    public IReadOnlyList<PictureItem> Items { get; }

    protected override async Task LoadAsync(CancellationToken token)
    {
        foreach (var item in Items)
        {
            var (picture, details) = await Task.Run<(Bitmap?, string)>(() =>
            {
                if (Package.ReadFile(item.Name) is not { } data) return (null, item.Details);
                if (PictureLoader.Create(data, 480) is not { } bitmap) return (null, T("Not readable"));
                var (width, height) = Core.Imaging.Pictures.SizeOf(data);
                return (bitmap, ListOf([T($"{width} x {height} pixels"), ByteSize.Format(data.Length)]));
            }, token);
            token.ThrowIfCancellationRequested();
            (item.Picture, item.Details) = (picture, details);
        }
    }

    [RelayCommand]
    private async Task SaveAsync(PictureItem item)
    {
        if (await Task.Run(() => Package.ReadFile(item.Name)) is { } data) await Page.SavePictureAsync(data, Path.GetFileName(item.Name));
    }

    [RelayCommand]
    private async Task SaveAllAsync()
    {
        if (await AppHost.Files.OpenFolderAsync(T("Save pictures to"), "pkg.info.pictures") is not { } parent) return;
        string folder = FileNames.MakeUnique(Path.Combine(parent, FileNames.Clean(T($"{(Package.TitleId.Length > 0 ? Package.TitleId : Package.Title)} pictures"))));
        await Page.RunAsync(T("Save pictures", "name of a running job"), operation =>
        {
            int done = 0, failed = 0;
            foreach (var item in Items)
            {
                operation.Report(done++, Items.Count, item.Name);
                if (Package.ReadFile(item.Name) is not { } data) { failed++; continue; }
                try { OutputFile.WriteAllBytes(Path.ChangeExtension(FileNames.CombineInside(folder, item.Name), ".png"), Core.Imaging.Pictures.ToPng(data)); }
                catch (UserException ex) { failed++; operation.Log(Titled(item.Name, ex.Message)); }
            }
            int saved = Items.Count - failed;
            return Task.FromResult<ToolResult?>(new ToolResult(Sentences(T(saved, $"{saved} picture was saved.", $"{saved} pictures were saved."), failed > 0 ? T(failed, $"{failed} picture could not be read.", $"{failed} pictures could not be read.") : null)) { OutputPath = folder, IsWarning = failed > 0 });
        });
    }
}

/// <summary>Heading of a trophy set in the list.</summary>
public sealed class TrophySetHeader(TrophySet set)
{
    public string Title => set.Title.Length > 0 ? set.Title : T("Trophies");

    public string Subtitle => ListOf([set.Id, set.Version.Length > 0 ? T($"version {set.Version}") : "", T(set.Trophies.Count, $"{set.Trophies.Count} trophy", $"{set.Trophies.Count} trophies")]);

    public string Problem => set.Problem ?? "";

    public bool HasProblem => set.Problem is not null;

    public bool HasGrades => set.Problem is null;

    public int Platinum => set.Count(TrophyGrade.Platinum);

    public int Gold => set.Count(TrophyGrade.Gold);

    public int Silver => set.Count(TrophyGrade.Silver);

    public int Bronze => set.Count(TrophyGrade.Bronze);

    public Bitmap? Picture { get; } = PictureLoader.Create(set.Icon, 200);
}

/// <summary>One trophy in the list. The picture is decoded when the row becomes visible.</summary>
public sealed class TrophyRow(Trophy trophy)
{
    private readonly Lazy<Bitmap?> picture = new(() => PictureLoader.Create(trophy.Picture, 96));

    public string Name => trophy.Name.Length > 0 ? trophy.Name : T($"Trophy {trophy.Id}");

    public string Detail => trophy.Detail;

    public bool HasDetail => trophy.Detail.Length > 0;

    public bool IsHidden => trophy.IsHidden;

    public string Grade => trophy.Grade switch
    {
        TrophyGrade.Platinum => T("Platinum", "trophy"),
        TrophyGrade.Gold => T("Gold", "trophy"),
        TrophyGrade.Silver => T("Silver", "trophy"),
        TrophyGrade.Bronze => T("Bronze", "trophy"),
        _ => "",
    };

    public bool HasGrade => trophy.Grade != TrophyGrade.Unknown;

    public Bitmap? Picture => picture.Value;
}

/// <summary>The trophies of the game.</summary>
public sealed partial class TrophiesTab(PackageInfoTool page, PackageInfo package) : InfoTab(page, package, T("Trophies"))
{
    [ObservableProperty]
    public partial IReadOnlyList<object> Rows { get; private set; } = [];

    /// <summary>Shown when the files cannot be read, for example because they are encrypted.</summary>
    [ObservableProperty]
    public partial bool IsUnreadable { get; private set; }

    protected override async Task LoadAsync(CancellationToken token)
    {
        Rows = await Task.Run(() => (IReadOnlyList<object>)[.. Package.ReadTrophies().SelectMany(s => s.Trophies.Select(t => (object)new TrophyRow(t)).Prepend(new TrophySetHeader(s)))], token);
        IsUnreadable = Rows.Count == 0;
    }
}

/// <summary>The texts about each version.</summary>
public sealed class ChangesTab(PackageInfoTool page, PackageInfo package, IReadOnlyList<VersionNote> notes) : InfoTab(page, package, T("Changes"))
{
    public IReadOnlyList<VersionNote> Notes => notes;
}

/// <summary>Checksums of the file, and a comparison with a known one.</summary>
public sealed partial class ChecksumsTab(PackageInfoTool page, PackageInfo package) : InfoTab(page, package, T("Checksums"))
{
    public ObservableCollection<DetailRow> Rows { get; } = [];

    public bool HasRows => Rows.Count > 0;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasComparison), nameof(IsMatch), nameof(ComparisonText))]
    public partial string Expected { get; set; } = "";

    public bool HasComparison => HasRows && Expected.Trim().Length > 0;

    public bool IsMatch => Rows.Any(r => r.Value.Equals(Expected.Trim().Replace(" ", ""), StringComparison.OrdinalIgnoreCase));

    public string ComparisonText => IsMatch ? T("The checksum matches.") : T("The checksum does not match.");

    [RelayCommand]
    private async Task CalculateAsync()
    {
        FileChecksums? sums = null;
        bool? intact = null;
        var result = await Page.RunAsync(T("Calculate checksums"), operation =>
        {
            operation.Begin(T("Reading the file"));
            double share = Package.CanVerify ? 0.5 : 1;
            sums = FileChecksums.Of(Package.Path, operation.Part(0, share));
            intact = Package.Verify(operation.Part(share, 1));
            return Task.FromResult<ToolResult?>(intact switch
            {
                true => new ToolResult(T("The package is intact. Its own checksum matches.")),
                false => new ToolResult(T("The package is damaged or was changed. Its own checksum does not match.")) { IsWarning = true },
                _ => new ToolResult(T("The checksums were calculated.")),
            });
        });
        if (result is null || sums is null) return;
        Rows.Clear();
        foreach (var (label, value) in new[] { ("CRC-32", sums.Crc32Text), ("MD5", sums.Md5), ("SHA-1", sums.Sha1), ("SHA-256", sums.Sha256) }) Rows.Add(new DetailRow(label, value));
        if (intact is { } ok) Rows.Add(new DetailRow(T("Checksum in the package"), ok ? T("Matches") : T("Does not match")));
        OnPropertyChanged(nameof(HasRows));
        OnPropertyChanged(nameof(HasComparison));
        OnPropertyChanged(nameof(IsMatch));
        OnPropertyChanged(nameof(ComparisonText));
    }

    [RelayCommand]
    private static Task CopyAsync(DetailRow row) => PackageInfoTool.CopyAsync(row.Value, row.Label);
}
