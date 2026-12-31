using System.Collections.ObjectModel;
using Avalonia.Media.Imaging;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Imaging;
using PSMultiTools.Core.Net;
using PSMultiTools.Core.Ps5;
using PSMultiTools.Features.Shared;
using PSMultiTools.Services;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Ps5Network;

/// <summary>A homebrew in the list.</summary>
public sealed partial class HomebrewEntry(HomebrewItem item) : ObservableObject
{
    public HomebrewItem Item => item;
    public string Path => item.Path;

    [ObservableProperty]
    public partial string Name { get; set; } = item.FolderName;

    public override string ToString() => Name;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasIcon))]
    public partial Bitmap? Icon { get; set; }

    public bool HasIcon => Icon is not null;

    internal HomebrewScript? Script { get; set; }

    /// <summary>True when name and icon are loaded or about to be.</summary>
    internal bool IsRead { get; set; }
}

/// <summary>A value of the script. It can only be edited when the script contains it as text.</summary>
public sealed partial class ScriptValue(string label, string? help = null, bool isCode = false) : ObservableObject
{
    private bool isComplete;

    public string Label => label;

    /// <summary>Explanation, null when none is needed. The one for paths only fits those in the folder of the homebrew.</summary>
    public string? Help => Homebrew.IsOwnPlace(Text.Trim(), isComplete) ? null : help;

    public bool IsCode => isCode;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(Help))]
    public partial string Text { get; set; } = "";

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(Placeholder))]
    public partial bool IsKnown { get; private set; }

    public string Placeholder => IsKnown ? "" : T("Not in this script");

    /// <param name="isComplete">True for a path that has nothing in front of it in the script.</param>
    internal void Load(string? value, bool isComplete = false)
    {
        this.isComplete = isComplete;
        (IsKnown, Text) = (value is not null, value ?? "");
        // Another script can have the same text.
        OnPropertyChanged(nameof(Help));
    }

    /// <summary>The text for the script, null when the script has no such value.</summary>
    internal string? Value => IsKnown ? Text.Trim() : null;
}

/// <summary>Manages the homebrew of the payload websrv: list, settings, icons, ROMs and media files.</summary>
public sealed partial class WebsrvTool : ToolViewModel
{
    private ConsoleFtp? ftp;
    private CancellationTokenSource? loading;

    public WebsrvTool() => Values = [NameValue, DescriptionValue, PayloadValue, ArgumentsValue, EnvironmentValue, RomValue, MediaValue];

    public ConsoleAddressField Address { get; } = ConsoleAddressField.HostOnly(ConsoleId.PS5);

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(ConnectLabel), nameof(IsDisconnected))]
    public partial bool IsConnected { get; private set; }

    public bool IsDisconnected => !IsConnected;

    public string ConnectLabel => IsConnected ? T("Read again") : T("Connect");

    [ObservableProperty]
    public partial string State { get; private set; } = "";

    public ObservableCollection<HomebrewEntry> Entries { get; } = [];

    [ObservableProperty]
    public partial bool IsEmpty { get; private set; }

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasSelection), nameof(HasScript), nameof(IsWithoutScript))]
    public partial HomebrewEntry? Selected { get; set; }

    public bool HasSelection => Selected is not null;

    public bool HasScript => Selected?.Script is not null;

    /// <summary>True for a folder that only has an eboot.elf.</summary>
    public bool IsWithoutScript => Selected is { Item.HasScript: false };

    [ObservableProperty]
    public partial bool IsLoading { get; private set; }

    public IReadOnlyList<ScriptValue> Values { get; }

    private ScriptValue NameValue { get; } = new(T("Name"));
    private ScriptValue DescriptionValue { get; } = new(T("Description"));
    private ScriptValue PayloadValue { get; } = new(T("Program"), T("Path inside the homebrew folder."), isCode: true);
    private ScriptValue ArgumentsValue { get; } = new(T("Arguments"), T("JavaScript strings with commas between them, for example '-fullscreen', '-joy'."), isCode: true);
    private ScriptValue EnvironmentValue { get; } = new(T("Environment variables"), T("JavaScript object, for example {HOME: '/data'}."), isCode: true);
    private ScriptValue RomValue { get; } = new(T("ROM folder"), T("Path inside the homebrew folder."), isCode: true);
    private ScriptValue MediaValue { get; } = new(T("Media folder"), T("Path inside the homebrew folder."), isCode: true);

    /// <summary>0: settings, 1: ROMs, 2: media.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsSettingsPage), nameof(IsRomPage), nameof(IsMediaPage), nameof(IsFilePage))]
    public partial int Page { get; set; }

    public bool IsSettingsPage => Page == 0;
    public bool IsRomPage => Page == 1;
    public bool IsMediaPage => Page == 2;
    public bool IsFilePage => Page > 0;

    [ObservableProperty]
    public partial bool HasRoms { get; private set; }

    [ObservableProperty]
    public partial bool HasMedia { get; private set; }

    /// <summary>ROM or media files of the selected homebrew.</summary>
    public ObservableCollection<FtpEntry> Files { get; } = [];

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasFile))]
    public partial FtpEntry? SelectedFile { get; set; }

    public bool HasFile => SelectedFile is not null;

    [ObservableProperty]
    public partial Bitmap? FilePicture { get; private set; }

    [ObservableProperty]
    public partial bool HasNoFiles { get; private set; }

    public override void OnShown()
    {
        if (!IsConnected) Address.Refresh();
    }

    [RelayCommand]
    private async Task ConnectAsync()
    {
        if (!Address.IsComplete()) return;
        string? before = Selected?.Path;
        await CloseAsync();
        await QuickAsync(async token =>
        {
            State = T("Connecting");
            var console = ftp = await ConsoleFtp.ConnectToAnyAsync(Address.Address, token);
            State = T($"Connected to {console.Host}:{console.Port}");
            IsConnected = true;
            var items = await Homebrew.ListAsync(console, token);
            Entries.Clear();
            foreach (var item in items) Entries.Add(new HomebrewEntry(item));
            IsEmpty = Entries.Count == 0;
            Selected = Entries.FirstOrDefault(e => e.Path == before) ?? Entries.FirstOrDefault();
            foreach (var entry in Entries.ToList())
            {
                try { await ReadAsync(console, entry, token); }
                catch (UserException ex)
                {
                    // One unreadable file does not matter, a lost connection does.
                    if (!await console.IsAliveAsync(token)) throw;
                    AppLog.Error($"{entry.Path} could not be read", ex);
                }
            }
        });
        if (!IsConnected) State = "";
    }

    [RelayCommand]
    private Task OpenStartPageAsync() => OpenPageAsync("/");

    [RelayCommand]
    private Task OpenFileBrowserAsync() => OpenPageAsync("/fs/");

    [RelayCommand]
    private async Task AddFolderAsync()
    {
        if (ftp is not { } console || await AppHost.Files.OpenFolderAsync(T("Choose a homebrew folder"), "ps5.homebrew") is not { } folder) return;
        await InstallAsync(console, folder);
    }

    public override void UseFiles(IReadOnlyList<string> files)
    {
        if (ftp is not { } console) { AppHost.Toasts.Info(T("Connect to the PS5 first.")); return; }
        if (Directory.Exists(files[0])) _ = InstallAsync(console, files[0]);
        else if (IsFilePage) _ = UploadAsync(files);
    }

    [RelayCommand]
    private async Task RemoveHomebrewAsync()
    {
        if (ftp is not { } console || Selected is not { } entry) return;
        if (!await AppHost.Dialogs.ConfirmAsync(T("Delete the homebrew"), T($"{entry.Path} will be deleted from the PS5 with all its files, including ROMs and saved games."), T("Delete"), dangerous: true)) return;
        var result = await RunJobAsync(T($"Delete {entry.Name}"), async operation =>
        {
            await console.DeleteFolderAsync(entry.Path, operation);
            return new ToolResult(T($"{entry.Name} was deleted."));
        });
        if (result is null) return;
        Entries.Remove(entry);
        IsEmpty = Entries.Count == 0;
        Selected = Entries.FirstOrDefault();
    }

    [RelayCommand]
    private async Task SaveAsync()
    {
        if (ftp is not { } console || Selected is not { Script: { } current } entry) return;
        byte[] before = current.ToBytes();
        var script = HomebrewScript.Parse(before);
        try
        {
            script.Name = NameValue.Value;
            script.Description = DescriptionValue.Value;
            script.Payload = PayloadValue.Value;
            script.Arguments = ArgumentsValue.Value;
            script.Environment = EnvironmentValue.Value;
            script.RomFolder = RomValue.Value;
            script.MediaFolder = MediaValue.Value;
        }
        catch (UserException ex) { Result = new ToolResult(ex.Message) { IsError = true }; return; }
        if (script.ToBytes().AsSpan().SequenceEqual(before)) { AppHost.Toasts.Info(T("Nothing has changed.")); return; }
        await QuickAsync(async token =>
        {
            await console.WriteAsync(entry.Item.ScriptPath, script.ToBytes(), token);
            entry.Script = script;
            entry.Name = script.Name is { Length: > 0 } name ? name : entry.Item.FolderName;
            ShowScript(entry);
            AppHost.Toasts.Success(T($"{entry.Name}: homebrew.js was saved."));
        });
    }

    [RelayCommand]
    private async Task ReplaceIconAsync()
    {
        if (ftp is not { } console || Selected is not { } entry || await ChoosePictureAsync(T("Choose an icon")) is not { } picture) return;
        await QuickAsync(async token =>
        {
            byte[] png = await Task.Run(() => Pictures.ToPng(picture), token);
            await console.WriteAsync(entry.Item.IconPath, png, token);
            entry.Icon = ToBitmap(png);
            AppHost.Toasts.Success(T($"The icon of {entry.Name} was replaced."));
        });
    }

    [RelayCommand]
    private async Task AddFilesAsync()
    {
        if (ftp is null || !IsFilePage) return;
        var files = await AppHost.Files.OpenFilesAsync(IsRomPage ? T("Choose ROM files") : T("Choose media files"), IsRomPage ? "ps5.roms" : "ps5.media");
        if (files.Count > 0) await UploadAsync(files);
    }

    [RelayCommand]
    private async Task RemoveFileAsync()
    {
        if (ftp is not { } console || SelectedFile is not { } file) return;
        if (!await AppHost.Dialogs.ConfirmAsync(T("Delete the file"), IsRomPage ? T($"{file.Path} will be deleted from the PS5 together with its picture.") : T($"{file.Path} will be deleted from the PS5."), T("Delete"), dangerous: true)) return;
        await QuickAsync(async token =>
        {
            if (IsRomPage) await Homebrew.DeleteRomAsync(console, file.Path, token);
            else await console.DeleteFileAsync(file.Path, token);
            Files.Remove(file);
            HasNoFiles = Files.Count == 0;
        });
    }

    [RelayCommand]
    private async Task ReplaceFilePictureAsync()
    {
        if (ftp is not { } console || SelectedFile is not { } file || Selected is not { } entry || await ChoosePictureAsync(T("Choose a picture for the ROM")) is not { } picture) return;
        string extension = entry.Script?.PictureExtension ?? ".jpg";
        await QuickAsync(async token =>
        {
            byte[] data = await Task.Run(() => extension == ".png" ? Pictures.ToPng(picture) : ToJpeg(picture), token);
            await console.WriteAsync(Homebrew.PicturePath(file.Path, extension), data, token);
            FilePicture = ToBitmap(data);
        });
    }

    partial void OnSelectedChanged(HomebrewEntry? value)
    {
        Page = 0;
        if (value is null) return;
        ShowScript(value);
        if (!value.IsRead && ftp is { } console) _ = QuickAsync(token => ReadAsync(console, value, token), join: true);
    }

    partial void OnPageChanged(int value)
    {
        Files.Clear();
        SelectedFile = null;
        HasNoFiles = false;
        if (value > 0) _ = LoadFilesAsync();
    }

    partial void OnSelectedFileChanged(FtpEntry? value)
    {
        FilePicture = null;
        if (value is null || !IsRomPage || ftp is not { } console) return;
        string extension = Selected?.Script?.PictureExtension ?? ".jpg";
        _ = QuickAsync(async token =>
        {
            byte[]? data = await Homebrew.ReadPictureAsync(console, value.Path, extension, token);
            if (ReferenceEquals(SelectedFile, value)) FilePicture = data is null ? null : ToBitmap(data);
        }, join: true);
    }

    private string? ContentFolder => Selected is { Script: { } script } entry && (IsRomPage ? RomValue.Value : MediaValue.Value) is { Length: > 0 } value
        ? Homebrew.ContentFolder(entry.Item, value, IsRomPage ? script.IsRomFolderComplete : script.IsMediaFolderComplete) : null;

    private Task LoadFilesAsync() => QuickAsync(async token =>
    {
        if (ftp is not { } console || ContentFolder is not { } folder) return;
        int page = Page;
        var files = await Homebrew.ListContentAsync(console, folder, withoutPictures: page == 1, new Operation(null, null, token));
        if (page != Page) return;
        Files.Clear();
        foreach (var file in files) Files.Add(file);
        HasNoFiles = files.Count == 0;
    }, join: true);

    private async Task InstallAsync(ConsoleFtp console, string folder)
    {
        if (Homebrew.CheckFolder(folder) is { } problem) { Result = new ToolResult(problem) { IsError = true }; return; }
        string name = Path.GetFileName(Path.TrimEndingDirectorySeparator(folder));
        bool exists = Entries.Any(e => e.Path == $"{Homebrew.MainFolder}/{name}");
        if (exists && !await AppHost.Dialogs.ConfirmAsync(T("Update the homebrew"), T($"{name} is already on the PS5. Its files are replaced. Other files in the folder are kept."), T("Update", "button"))) return;
        HomebrewItem? item = null;
        var result = await RunJobAsync(T($"Install {name}"), async operation =>
        {
            item = await Homebrew.InstallAsync(console, folder, operation);
            return new ToolResult(exists ? T($"{name} was updated.") : T($"{name} was installed."));
        });
        if (result is null || item is null) return;
        if (Entries.FirstOrDefault(e => e.Path == item.Path) is { } old) Entries.Remove(old);
        var entry = new HomebrewEntry(item);
        Entries.Insert(0, entry);
        IsEmpty = false;
        Selected = entry;
    }

    private async Task UploadAsync(IReadOnlyList<string> files)
    {
        if (ftp is not { } console || ContentFolder is not { } folder) return;
        var existing = files.Select(f => RemotePath.Combine(folder, Path.GetFileName(f))).Where(p => Files.Any(f => f.Path == p)).ToList();
        string names = FirstOf([.. existing.Select(RemotePath.NameOf)], 6);
        if (existing.Count > 0 && !await AppHost.Dialogs.ConfirmAsync(T("Replace files"), T($"Already on the console: {names}. Files with the same name are replaced."), T("Replace"))) return;
        var result = await RunJobAsync(T("Upload files", "name of a running job"), async operation =>
        {
            for (int i = 0; i < files.Count; i++)
                await console.UploadFileAsync(files[i], RemotePath.Combine(folder, Path.GetFileName(files[i])), operation.Part((double)i / files.Count, (i + 1.0) / files.Count));
            return new ToolResult(files.Count == 1 ? T($"{Path.GetFileName(files[0])} was uploaded to the console.") : T(files.Count, $"{files.Count} file was uploaded to the console.", $"{files.Count} files were uploaded to the console."));
        });
        if (result is not null) await LoadFilesAsync();
    }

    /// <summary>Loads name, values and icon of a homebrew.</summary>
    private async Task ReadAsync(ConsoleFtp console, HomebrewEntry entry, CancellationToken token)
    {
        if (entry.IsRead) return;
        entry.IsRead = true;
        try
        {
            if (entry.Item.HasScript && await console.ReadAsync(entry.Item.ScriptPath, token, 4 << 20) is { } data)
            {
                entry.Script = HomebrewScript.Parse(data);
                if (entry.Script.Name is { Length: > 0 } name) entry.Name = name;
                if (ReferenceEquals(entry, Selected)) ShowScript(entry);
            }
            if (await console.ReadAsync(entry.Item.IconPath, token, 16 << 20) is { } icon) entry.Icon = ToBitmap(icon);
        }
        catch { entry.IsRead = false; throw; }
    }

    private void ShowScript(HomebrewEntry entry)
    {
        var script = entry.Script;
        NameValue.Load(script?.Name);
        DescriptionValue.Load(script?.Description);
        PayloadValue.Load(script?.Payload, script?.IsPayloadComplete == true);
        ArgumentsValue.Load(script?.Arguments);
        EnvironmentValue.Load(script?.Environment);
        RomValue.Load(script?.RomFolder, script?.IsRomFolderComplete == true);
        MediaValue.Load(script?.MediaFolder, script?.IsMediaFolderComplete == true);
        HasRoms = !string.IsNullOrEmpty(script?.RomFolder);
        HasMedia = !string.IsNullOrEmpty(script?.MediaFolder);
        OnPropertyChanged(nameof(HasScript));
    }

    private async Task OpenPageAsync(string path)
    {
        if (!Address.IsComplete()) return;
        if (await WebsrvPages.OpenAsync(Address.Host.Trim(), path) is { } problem) Result = new ToolResult(problem) { IsError = true };
    }

    private static async Task<byte[]?> ChoosePictureAsync(string title)
        => await AppHost.Files.OpenFileAsync(title, "pictures", new FileType(T("Pictures"), "*.png", "*.jpg", "*.jpeg", "*.webp", "*.bmp")) is { } file ? await File.ReadAllBytesAsync(file) : null;

    private static Bitmap? ToBitmap(byte[] data)
    {
        try { return new Bitmap(new MemoryStream(data)); }
        catch (Exception ex) when (ex is ArgumentException or InvalidOperationException or IOException) { return null; }
    }

    private static byte[] ToJpeg(byte[] picture)
    {
        if (picture is [0xFF, 0xD8, ..]) return picture;
        using var bitmap = SkiaSharp.SKBitmap.Decode(Pictures.ToPng(picture));
        using var data = bitmap.Encode(SkiaSharp.SKEncodedImageFormat.Jpeg, 92);
        return data.ToArray();
    }

    /// <summary>
    /// A short action without an entry in the activity list. A new action ends the one before it, unless it belongs to it.
    /// Must be called on the window thread and continues there.
    /// </summary>
    private async Task QuickAsync(Func<CancellationToken, Task> work, bool join = false)
    {
        if (!join) loading?.Cancel();
        var current = join && loading is { IsCancellationRequested: false } running ? running : loading = new CancellationTokenSource();
        IsLoading = true;
        if (!join) Result = null;
        try { await work(current.Token); }
        catch (OperationCanceledException) { /* Replaced by a newer action. */ }
        catch (Exception ex) { ShowError(ex); }
        finally { IsLoading = false; }
    }

    private async Task CloseAsync()
    {
        loading?.Cancel();
        var old = ftp;
        (ftp, IsConnected) = (null, false);
        Entries.Clear();
        Selected = null;
        if (old is not null) await old.DisposeAsync();
    }
}
