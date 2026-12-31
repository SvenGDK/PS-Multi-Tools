using System.Collections.ObjectModel;
using System.Text;
using Avalonia.Media.Imaging;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Formats;
using PSMultiTools.Core.Imaging;
using PSMultiTools.Core.Net;
using PSMultiTools.Features.Shared;
using PSMultiTools.Services;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Ps5Packages;

/// <summary>A resource file in the list of the page.</summary>
/// <param name="Name">Path below the opened folder.</param>
public sealed record ResourceFile(string Path, string Name)
{
    public override string ToString() => Name;
}

/// <summary>An entry as it is shown in the list.</summary>
public sealed record ResourceItem(RcoEntry Entry)
{
    public string Name => Entry.Name;
    public string Detail => ListOf([Entry.Folder, ByteSize.Format(Entry.Size)]);
    public string Icon => Entry.Kind switch { RcoKind.Picture => "Icon.FileImage", RcoKind.Sound => "Icon.FileMusic", RcoKind.Text => "Icon.FileText", _ => "Icon.File" };
    public override string ToString() => Name;
}

/// <summary>A button that shows only entries of one kind.</summary>
public sealed partial class ResourceFilter(string label, RcoKind? kind) : ObservableObject
{
    public string Label => label;
    public RcoKind? Kind => kind;

    [ObservableProperty]
    public partial bool IsSelected { get; set; } = kind is null;
}

/// <summary>Shows and extracts pictures, sounds and texts in resource files (*.rco) of PS Vita, PS4 and PS5.</summary>
public sealed partial class ResourceTool : ToolViewModel
{
    private const string OutputFolder = "Converted";
    private const string ConsoleFolder = "/system_ex/vsh_asset";
    private const int MaxPreviewText = 200_000;
    private static readonly FileType Resources = new(Mark("Resource files"), "*.rco");
    private string root = "";
    private RcoFile? file;
    private int previews;

    public override bool FillsWindow => true;

    public ObservableCollection<ResourceFile> Files { get; } = [];

    public IReadOnlyList<ResourceFilter> Filters { get; } = [new(T("All"), null), new(T("Pictures"), RcoKind.Picture), new(T("Sounds"), RcoKind.Sound), new(T("Texts"), RcoKind.Text),
        new(T("Other files"), RcoKind.Other)];

    public bool HasFiles => Files.Count > 0;
    public bool HasSeveral => Files.Count > 1;

    public string ExtractAllLabel => T($"Extract all ({Files.Count})");

    [ObservableProperty]
    public partial ResourceFile? SelectedFile { get; set; }

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsEmpty))]
    public partial IReadOnlyList<ResourceItem> Items { get; private set; } = [];

    /// <summary>True when the filter hides everything.</summary>
    public bool IsEmpty => file is not null && Items.Count == 0;

    [ObservableProperty]
    public partial string Search { get; set; } = "";

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasItem), nameof(ItemName))]
    public partial ResourceItem? SelectedItem { get; set; }

    public bool HasItem => SelectedItem is not null;
    public string ItemName => SelectedItem?.Name ?? "";

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasPicture))]
    public partial Bitmap? Picture { get; private set; }

    public bool HasPicture => Picture is not null;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasPreviewText))]
    public partial string PreviewText { get; private set; } = "";

    public bool HasPreviewText => PreviewText.Length > 0;

    /// <summary>Size of the picture or why there is no preview.</summary>
    [ObservableProperty]
    public partial string PreviewNote { get; private set; } = "";

    [ObservableProperty]
    public partial bool CanPlay { get; private set; }

    [ObservableProperty]
    public partial bool TexturesAsPng { get; set; } = true;

    [ObservableProperty]
    public partial bool TextAsXml { get; set; } = true;

    public override void UseFiles(IReadOnlyList<string> files) => _ = OpenAsync(files);

    public override void OnHidden()
    {
        base.OnHidden();
        if (AppHost.Sound.Current?.StartsWith("rco:", StringComparison.Ordinal) == true) AppHost.Sound.Stop();
    }

    partial void OnSelectedFileChanged(ResourceFile? value) => _ = LoadAsync(value);

    partial void OnSearchChanged(string value) => ShowItems();

    partial void OnSelectedItemChanged(ResourceItem? value) => _ = PreviewAsync(value);

    [RelayCommand]
    private void Filter(ResourceFilter filter)
    {
        foreach (var other in Filters) other.IsSelected = other == filter;
        ShowItems();
    }

    [RelayCommand]
    private async Task OpenFilesAsync()
    {
        var files = await AppHost.Files.OpenFilesAsync(T("Resource files"), "rco", Resources);
        if (files.Count > 0) await OpenAsync(files);
    }

    [RelayCommand]
    private async Task OpenFolderAsync()
    {
        if (await AppHost.Files.OpenFolderAsync(T("Folder with resource files"), "rco") is { } folder) await OpenAsync([folder]);
    }

    /// <summary>Downloads the resource files of the PS5 home screen over FTP.</summary>
    [RelayCommand]
    private async Task DownloadAsync()
    {
        if (await ConsoleAddressPrompt.RequireAsync(ConsoleId.PS5) is not { } address) return;
        if (await AppHost.Files.OpenFolderAsync(T("Folder for the resource files of the PS5"), "rco") is not { } folder) return;
        var result = await RunJobAsync(T("Downloading resource files"), async operation =>
        {
            operation.Begin(T("Connecting to the PS5"));
            await using var console = await ConsoleFtp.ConnectAsync(address, operation.Token);
            var files = (await console.ListAsync(ConsoleFolder, operation.Token)).Where(e => !e.IsFolder && FileNames.HasExtension(e.Name, ".rco")).ToList();
            if (files.Count == 0) throw new UserException(T($"There are no resource files in {ConsoleFolder} on the console."));
            long total = Math.Max(1, files.Sum(f => f.Size)), done = 0;
            foreach (var file in files)
            {
                operation.Log(ListOf([file.Name, ByteSize.Format(file.Size)]));
                await console.DownloadFileAsync(file.Path, FileNames.CombineInside(folder, file.Name),
                    operation.Part((double)done / total, Math.Min(1, (double)(done + file.Size) / total)));
                done += file.Size;
            }
            return new ToolResult(T(files.Count, $"{files.Count} resource file was downloaded.", $"{files.Count} resource files were downloaded.")) { OutputPath = folder };
        });
        if (result is not null) await OpenAsync([folder]);
    }

    [RelayCommand]
    private Task ExtractAsync() => SelectedFile is { } current ? ExtractAsync([current]) : Task.CompletedTask;

    [RelayCommand]
    private Task ExtractAllAsync() => ExtractAsync([.. Files]);

    [RelayCommand]
    private async Task SaveItemAsync()
    {
        if (SelectedItem is not { } item || file is not { } current) return;
        string extension = Path.GetExtension(item.Name);
        if (await AppHost.Files.SaveFileAsync(T("Save file"), "rco.save", item.Name,
            new FileType(T($"{extension.TrimStart('.').ToUpperInvariant()} files"), "*" + extension)) is not { } path) return;
        try
        {
            await Task.Run(() => OutputFile.WriteAllBytes(path, current.Read(item.Entry)));
            AppHost.Toasts.Success(T($"{Path.GetFileName(path)} was saved."));
        }
        catch (Exception ex) { ShowError(ex); }
    }

    [RelayCommand]
    private async Task PlayAsync()
    {
        if (SelectedItem is not { } item || file is not { } current) return;
        string key = $"rco:{current.Path}/{item.Entry.Path}";
        if (AppHost.Sound.Current == key) AppHost.Sound.Stop();
        else await AppHost.Sound.PlayAsync(current.Read(item.Entry), Path.GetExtension(item.Name), key);
    }

    private async Task OpenAsync(IReadOnlyList<string> paths)
    {
        if (IsBusy) return;
        Result = null;
        try
        {
            string first = paths[0];
            string folder = Directory.Exists(first) ? Path.GetFullPath(first) : Path.GetDirectoryName(Path.GetFullPath(first))!;
            var found = await Task.Run(() => paths.SelectMany(p => Directory.Exists(p) ? FolderTree.Paths(p, "*.rco") : [p]).Distinct()
                .Order(StringComparer.OrdinalIgnoreCase).ToList());
            if (found.Count == 0) throw new UserException(T("There are no resource files (*.rco) in this folder."));
            root = folder;
            SelectedFile = null;
            Files.Clear();
            foreach (string path in found)
            {
                string name = Path.GetRelativePath(folder, path);
                Files.Add(new ResourceFile(path, name.StartsWith("..", StringComparison.Ordinal) ? Path.GetFileName(path) : name));
            }
            OnPropertyChanged(nameof(HasFiles));
            OnPropertyChanged(nameof(ExtractAllLabel));
            OnPropertyChanged(nameof(HasSeveral));
            SelectedFile = Files[0];
        }
        catch (Exception ex) { ShowError(ex); }
    }

    private async Task LoadAsync(ResourceFile? value)
    {
        file = null;
        SelectedItem = null;
        Items = [];
        if (value is null) return;
        Result = null;
        try
        {
            var opened = await Task.Run(() => RcoFile.Open(value.Path));
            if (SelectedFile != value) return;
            file = opened;
            if (DamageText([.. opened.Damaged]) is { } damage) Result = new ToolResult(damage) { IsWarning = true };
            ShowItems();
            SelectedItem = Items.FirstOrDefault();
        }
        catch (Exception ex) { if (SelectedFile == value) ShowError(ex); }
    }

    private void ShowItems()
    {
        if (file is null) return;
        var kind = Filters.First(f => f.IsSelected).Kind;
        string text = Search.Trim();
        var before = SelectedItem;
        Items = [.. file.Entries.Where(e => (kind is null || e.Kind == kind) && (text.Length == 0 || Contains(e.Path, text))).Select(e => new ResourceItem(e))];
        SelectedItem = Items.FirstOrDefault(i => i == before) ?? Items.FirstOrDefault();
    }

    private async Task PreviewAsync(ResourceItem? item)
    {
        int number = ++previews;
        (Picture, PreviewText, PreviewNote, CanPlay) = (null, "", "", false);
        if (item is null || file is not { } current) return;
        try
        {
            string extension = Path.GetExtension(item.Name);
            var (picture, text, note) = await Task.Run(() => CreatePreview(current.Read(item.Entry), extension));
            if (number != previews) return;
            (Picture, PreviewText, PreviewNote, CanPlay) = (picture, text, note, extension is ".wav" or ".at9");
        }
        catch (Exception ex) when (ex is UserException or IOException or ArgumentException)
        {
            if (number == previews) PreviewNote = T($"No preview. {UserException.Describe(ex)}");
        }
    }

    private static (Bitmap? Picture, string Text, string Note) CreatePreview(byte[] data, string extension)
    {
        switch (extension)
        {
            case ".png" or ".jpg" or ".dds":
                byte[] png = extension == ".dds" ? DdsImage.ToPng(data) : data;
                var (width, height) = Pictures.SizeOf(png);
                using (var stream = new MemoryStream(png)) return (width > 1024 ? Bitmap.DecodeToWidth(stream, 1024) : new Bitmap(stream), "", $"{width} x {height}");
            case ".cxml":
                return (null, Cut(RcoDocument.Parse(data).ToXml()), "");
            case ".json" or ".xml" or ".svg":
                return (null, Cut(Encoding.UTF8.GetString(data).TrimStart('\uFEFF')), "");
            case ".vag":
                return (null, "", T("Sounds in this format can be saved, but not played here."));
            case ".wav" or ".at9":
                return (null, "", T("Sound"));
            default:
                return (null, "", T("There is no preview for this kind of file."));
        }

        static string Cut(string text) => text.Length <= MaxPreviewText ? text : text[..MaxPreviewText] + "\n...";
    }

    private async Task ExtractAsync(IReadOnlyList<ResourceFile> files)
    {
        string output = Path.Combine(root, OutputFolder);
        string TargetOf(ResourceFile f) => Path.Combine([output, .. Path.ChangeExtension(f.Name, null).Split(Path.DirectorySeparatorChar)]);
        if (files.Any(f => Directory.Exists(TargetOf(f))) && !await AppHost.Dialogs.ConfirmAsync(T("Extract again?"),
            T($"There are already extracted files in {output}. Files with the same name will be replaced."), T("Extract"))) return;
        var options = new RcoOptions(TexturesAsPng, TextAsXml);
        await RunJobAsync(T("Extracting resource files"), operation =>
        {
            int count = 0, failed = 0;
            var damaged = new List<string>();
            foreach (var (index, item) in files.Index())
            {
                try
                {
                    var opened = RcoFile.Open(item.Path);
                    int written = opened.Extract(TargetOf(item), opened.Entries.ToList(), options, operation.Part((double)index / files.Count, (index + 1d) / files.Count));
                    operation.Log(Titled(item.Name, Counts.Files(written)));
                    count += written;
                    damaged.AddRange(opened.Damaged.Select(p => files.Count == 1 ? p : $"{Path.ChangeExtension(item.Name, null)}/{p}"));
                }
                catch (UserException ex)
                {
                    operation.Log(ex.Message);
                    failed++;
                }
            }
            string text = T(count, $"{count} file was extracted.", $"{count} files were extracted.");
            text = Sentences(text, DamageText(damaged));
            if (failed > 0) text = Sentences(text, T(failed, $"{failed} resource file could not be read. See the log.", $"{failed} resource files could not be read. See the log."));
            return Task.FromResult<ToolResult?>(new ToolResult(text) { OutputPath = output, IsWarning = (failed > 0 || damaged.Count > 0) && failed < files.Count, IsError = failed == files.Count });
        });
    }

    /// <summary>Names the files that are damaged, or null.</summary>
    private static string? DamageText(List<string> names)
        => names.Count == 0 ? null : T(names.Count, $"{names.Count} part could not be read: {FirstOf(names)}.", $"{names.Count} parts could not be read: {FirstOf(names)}.");
}
