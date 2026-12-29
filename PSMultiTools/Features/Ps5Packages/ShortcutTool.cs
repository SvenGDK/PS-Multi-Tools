using System.Collections.ObjectModel;
using System.Globalization;
using Avalonia.Media.Imaging;
using Avalonia.Threading;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Imaging;
using PSMultiTools.Core.Packages;
using PSMultiTools.Dialogs;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps5Packages;

/// <summary>Creates small PS5 apps that open a web page, a homebrew app or a page of the system, with a preview of the home screen.</summary>
public sealed partial class ShortcutTool : ToolViewModel
{
    private enum Kind { Web, Homebrew, System, Other }

    private static readonly FileType Images = new(Mark("Pictures"), "*.png", "*.jpg", "*.jpeg", "*.webp", "*.bmp", "*.dds");
    private static readonly FileType Projects = new(Mark("Shortcut projects"), "*.ini");
    private readonly TextField title = new(T("Title")) { IsRequired = true, MaxLength = 127, Text = T("My app") };
    private readonly ChoiceField place = new(T("Show in"), [new(T("Games", "area of the PS5 home screen"), false), new(T("Media", "area of the PS5 home screen"), true)]) { AsButtons = true };
    private readonly ChoiceField kind = new(T("What it opens"),
        [new(T("Web page"), Kind.Web), new(T("Homebrew app (websrv)"), Kind.Homebrew), new(T("System page"), Kind.System), new(T("Other address"), Kind.Other)]);
    private readonly TextField web = new(T("Address"))
    {
        IsRequired = true, Placeholder = "https://example.org",
        Validate = t => Uri.TryCreate(t, UriKind.Absolute, out var u) && u.Scheme is "http" or "https" ? null : T("Enter an address that starts with http:// or https://."),
    };
    private readonly TextField homebrew = new(T("Program on the console"))
    {
        IsRequired = true, Placeholder = "/data/homebrew/App/app.elf",
        Validate = t => t.StartsWith('/') && t.Length > 1 && !t.EndsWith('/') ? null : T("Enter the full path on the console, for example /data/homebrew/App/app.elf."),
        Help = T("The websrv payload has to be running on the console."),
    };
    private readonly TextField arguments = new(T("Arguments")) { Placeholder = T("Empty: none") };
    private readonly ChoiceField page = new(T("Page"),
    [
        new(T("Debug settings"), "pssettings:play?function=debug_settings"), new(T("Package installer"), "pssettings:play?mode=settings&function=pkginstaller"),
        new(T("Storage", "page of the PS5 settings"), "pssettings:play?mode=settings&function=storage&storage=internal&userid="), new(T("Downloads"), "psdlmgmt:show?tab"),
    ]);
    private readonly TextField other = new(T("Address or action")) { IsRequired = true, Placeholder = "pssettings:play?function=debug_settings", Validate = Ps5Shortcut.CheckLink };
    private readonly FileField icon = new(T("Icon"), Images) { DialogKey = "ps5.pictures", Help = T("Saved as PNG with 512 x 512 pixels.") };
    private readonly FileField background = new(T("Background"), Images) { DialogKey = "ps5.pictures", Help = T("Best with 3840 x 2160 pixels.") };
    private readonly FileField music = new(T("Music"), new FileType(T("AT9 sounds"), "*.at9"))
    {
        DialogKey = "sound", Help = T("Plays on the home screen. The AT9 converter creates such files from WAV."),
    };
    private readonly TextField contentId = new(T("Content ID"))
    {
        IsRequired = true, IsCode = true, MaxLength = 36, Text = Ps5Shortcut.DefaultContentId, Validate = Ps5Shortcut.CheckContentId,
        Help = T("Every app on the console needs its own content ID. The nine characters after the hyphen are the title ID."),
    };
    private readonly TextField version = new(T("Version")) { IsRequired = true, MaxLength = 10, Text = "01.000.000", Validate = Ps5Shortcut.CheckVersion };
    private readonly TextField firmware = new(T("Required firmware"))
    {
        MaxLength = 18, Placeholder = T("Any"), Validate = t => Ps5Shortcut.ParseFirmware(t) is null ? T("Enter a firmware version such as 04.50.") : null,
    };
    private readonly CheckField cache = new(T("Keep data of the web page (HTTP cache)"));
    private readonly CheckField turbo = new(T("More power for the page (Twin Turbo)"));
    private readonly DispatcherTimer clock = new() { Interval = TimeSpan.FromSeconds(5) };
    private Ps5Shortcut project = new();
    private string savedValues = "";
    private int iconNumber;
    private int backgroundNumber;

    public ShortcutTool()
    {
        Sections =
        [
            new FormSection(null, [title, place, kind, web, homebrew, arguments, page, other]),
            new FormSection(T("Pictures and music"), [icon, background, music]),
            new FormSection(T("Details"), [contentId, version, firmware, cache, turbo]),
        ];
        title.Changed += text => ShownTitle = text.Trim().Length > 0 ? text.Trim() : T("No title");
        place.Changed += choice => IsMedia = choice?.Value is true;
        kind.Changed += _ => ShowKind();
        icon.Changed += path => _ = ShowIconAsync(path);
        background.Changed += path => _ = ShowBackgroundAsync(path);
        clock.Tick += (_, _) => ShowTime();
        ShownTitle = title.Text;
        ShowKind();
        ShowTime();
        savedValues = Values;
    }

    public override bool FillsWindow => true;

    public override bool HasUnsavedChanges => Values != savedValues;

    public ObservableCollection<FormSection> Sections { get; }

    [ObservableProperty]
    public partial string ProjectName { get; private set; } = T("New project");

    // The preview.
    [ObservableProperty]
    public partial string ShownTitle { get; private set; } = "";

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(ButtonText), nameof(GamesOpacity), nameof(MediaOpacity))]
    public partial bool IsMedia { get; private set; }

    public string ButtonText => IsMedia ? T("Launch") : T("Play Game");
    public double GamesOpacity => IsMedia ? 0.55 : 1;
    public double MediaOpacity => IsMedia ? 1 : 0.55;

    [ObservableProperty]
    public partial string Time { get; private set; } = "";

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasIcon))]
    public partial Bitmap? IconPicture { get; private set; }

    public bool HasIcon => IconPicture is not null;

    [ObservableProperty]
    public partial Bitmap? BackgroundPicture { get; private set; }

    public override void OnShown()
    {
        base.OnShown();
        ShowTime();
        clock.Start();
    }

    public override void OnHidden()
    {
        base.OnHidden();
        clock.Stop();
    }

    public override void UseFiles(IReadOnlyList<string> files)
    {
        foreach (string file in files)
        {
            if (Projects.Matches(file)) _ = OpenAsync(file);
            else if (music.TryDrop(file)) continue;
            else icon.TryDrop(file);
        }
    }

    [RelayCommand]
    private async Task CreateAsync()
    {
        if (await MayDiscardAsync()) Show(new Ps5Shortcut { Title = T("My app") });
    }

    [RelayCommand]
    private async Task OpenAsync()
    {
        if (await AppHost.Files.OpenFileAsync(T("Open project"), "ps5.shortcut", Projects) is { } file) await OpenAsync(file);
    }

    [RelayCommand]
    private Task SaveAsync() => SaveAsync(project.Folder);

    [RelayCommand]
    private Task SaveAsAsync() => SaveAsync(null);

    [RelayCommand]
    private Task PickIconAsync() => icon.BrowseCommand.ExecuteAsync(null);

    [RelayCommand]
    private Task PickBackgroundAsync() => background.BrowseCommand.ExecuteAsync(null);

    /// <summary>Builds the package. The project does not have to be saved for it.</summary>
    [RelayCommand]
    private async Task BuildAsync()
    {
        if (!Check()) return;
        if (await AppHost.Files.SaveFileAsync(T("Save the package as"), "ps5.built", $"{title.Value}.pkg", new FileType(T("PS5 packages"), "*.pkg")) is { } target)
            await BuildAsync(target);
    }

    internal Task BuildAsync(string target)
    {
        Collect();
        string folder = Path.Combine(AppPaths.CacheFolder("Packages"), Guid.NewGuid().ToString("N"));
        return RunJobAsync(T("Building the package"), operation =>
        {
            try
            {
                project.Export(folder);
                var result = PackageBuild.Run(Ps5Shortcut.ToProject(folder), target, compress: true, operation);
                return Task.FromResult<ToolResult?>(new ToolResult(T($"The package was built ({ByteSize.Format(result.Size)}). The console needs kstuff to install it."))
                {
                    OutputPath = target, Actions = [new ResultAction(T("Show package"), () => AppHost.Navigator.OpenTool("ps5.pkg.viewer", [target])), new ResultAction(T("Send to console"), () => AppHost.Navigator.OpenTool("ps5.pkg-sender", [target]))],
                });
            }
            finally { if (Directory.Exists(folder)) Directory.Delete(folder, recursive: true); }
        });
    }

    /// <summary>All values of the form as one text, to see whether something has changed.</summary>
    private string Values => string.Join('\n', title.Value, IsMedia, kind.Selected?.Label, web.Value, homebrew.Value, arguments.Value, page.Selected?.Label, other.Value,
        contentId.Value, version.Value, firmware.Value, cache.IsChecked, turbo.IsChecked, icon.Value, background.Value, music.Value);

    private async Task<bool> MayDiscardAsync()
    {
        if (!HasUnsavedChanges) return true;
        string? choice = await AppHost.Dialogs.ChooseAsync(T("Save the changes?"), T("The project has changes that are not saved."),
            new DialogChoice("cancel", T("Cancel")), new DialogChoice("discard", T("Discard")), new DialogChoice("save", T("Save"), IsPrimary: true));
        if (choice != "save") return choice == "discard";
        await SaveAsync(project.Folder);
        return !HasUnsavedChanges;
    }

    private async Task OpenAsync(string file)
    {
        if (!await MayDiscardAsync()) return;
        try { Show(await Task.Run(() => Ps5Shortcut.Load(file))); }
        catch (Exception ex) { ShowError(ex); }
    }

    internal async Task SaveAsync(string? folder)
    {
        if (!Check()) return;
        if (folder is null)
        {
            if (await AppHost.Files.OpenFolderAsync(T("Folder for the project"), "ps5.shortcut") is not { } chosen) return;
            // A folder with something else in it gets a sub folder for the project.
            folder = Directory.EnumerateFileSystemEntries(chosen).Any() && Ps5Shortcut.FindIn(chosen) is null ? Path.Combine(chosen, FileNames.Clean(title.Value)) : chosen;
            if (Directory.Exists(folder) && Directory.EnumerateFileSystemEntries(folder).Any()
                && !await AppHost.Dialogs.ConfirmAsync(T("Replace the project?"), T($"{folder} already contains a project. Its files will be replaced."), T("Replace"))) return;
        }
        Collect();
        try
        {
            await Task.Run(() => project.Save(folder));
            ShowPaths();
            savedValues = Values;
            AppHost.Toasts.Success(T("The project was saved."), new ToastAction(T("Open folder"), () => SystemOpen.Folder(folder)));
        }
        catch (Exception ex) { ShowError(ex); }
    }

    /// <summary>Checks all visible fields and shows their errors.</summary>
    private bool Check()
    {
        bool valid = true;
        foreach (var field in Sections.SelectMany(s => s.Fields))
        {
            field.Error = field.IsVisible ? field.Check() : null;
            valid &= field.Error is null;
        }
        Result = valid ? null : new ToolResult(T("Some values are missing or wrong. They are marked in the form.")) { IsError = true };
        return valid;
    }

    private string Link => kind.ValueAs<Kind>() switch
    {
        Kind.Web => web.Value,
        Kind.Homebrew => Ps5Shortcut.HomebrewLink(homebrew.Value, arguments.Value),
        Kind.System => page.ValueAs<string>(),
        _ => other.Value,
    };

    /// <summary>Takes the values of the form into the project.</summary>
    private void Collect()
    {
        (project.Title, project.Link, project.IsMedia) = (title.Value, Link, IsMedia);
        (project.ContentId, project.Version, project.RequiredFirmware) = (contentId.Value, version.Value, Ps5Shortcut.ParseFirmware(firmware.Value)!);
        (project.UsesHttpCache, project.IsTwinTurbo) = (cache.IsChecked, turbo.IsChecked);
        (project.Icon, project.Background, project.Music) = (icon.IsEmpty ? null : icon.Value, background.IsEmpty ? null : background.Value, music.IsEmpty ? null : music.Value);
    }

    private void Show(Ps5Shortcut opened)
    {
        project = opened;
        Result = null;
        title.Text = opened.Title;
        place.Select(opened.IsMedia);
        ShowLink(opened.Link);
        (contentId.Text, version.Text) = (opened.ContentId, opened.Version);
        firmware.Text = Ps5ParamInfo.FirmwareText(opened.RequiredFirmware) is { Length: 5 } text ? text : opened.RequiredFirmware.Trim('0', 'x').Length == 0 ? ""
            : opened.RequiredFirmware;
        (cache.IsChecked, turbo.IsChecked) = (opened.UsesHttpCache, opened.IsTwinTurbo);
        ShowPaths();
        savedValues = Values;
    }

    private void ShowPaths()
    {
        (icon.Path, background.Path, music.Path) = (project.Icon ?? "", project.Background ?? "", project.Music ?? "");
        ProjectName = project.IniPath is { } ini ? Path.GetFileNameWithoutExtension(ini) : T("New project");
    }

    /// <summary>Selects the kind that fits to an address.</summary>
    private void ShowLink(string link)
    {
        (web.Text, homebrew.Text, arguments.Text, other.Text) = ("", "", "", link);
        if (page.Choices.Any(c => Equals(c.Value, link)))
        {
            page.Select(link);
            kind.Select(Kind.System);
        }
        else if (Ps5Shortcut.ParseHomebrewLink(link) is var (path, values))
        {
            (homebrew.Text, arguments.Text) = (path, values);
            kind.Select(Kind.Homebrew);
        }
        else if (link.Length == 0 || link.StartsWith("http", StringComparison.OrdinalIgnoreCase))
        {
            web.Text = link;
            kind.Select(Kind.Web);
        }
        else kind.Select(Kind.Other);
    }

    private void ShowKind()
    {
        var chosen = kind.ValueAs<Kind>();
        web.IsVisible = chosen == Kind.Web;
        homebrew.IsVisible = arguments.IsVisible = chosen == Kind.Homebrew;
        page.IsVisible = chosen == Kind.System;
        other.IsVisible = chosen == Kind.Other;
    }

    private void ShowTime() => Time = DateTime.Now.ToString("HH:mm", CultureInfo.InvariantCulture);

    private async Task ShowIconAsync(string path)
    {
        int number = ++iconNumber;
        var (picture, error) = await LoadAsync(path, 256, 256);
        if (number == iconNumber) (IconPicture, icon.Error) = (picture, error);
    }

    private async Task ShowBackgroundAsync(string path)
    {
        int number = ++backgroundNumber;
        var (picture, error) = await LoadAsync(path, 1280, 720);
        if (number == backgroundNumber) (BackgroundPicture, background.Error) = (picture, error);
    }

    private static async Task<(Bitmap? Picture, string? Error)> LoadAsync(string path, int width, int height)
    {
        if (!File.Exists(path)) return (null, null);
        try
        {
            return (await Task.Run(() =>
            {
                using var stream = new MemoryStream(Pictures.ToPng(File.ReadAllBytes(path), width, height, PictureMode.Fill));
                return new Bitmap(stream);
            }), null);
        }
        catch (Exception ex) when (ex is UserException or IOException or UnauthorizedAccessException) { return (null, UserException.Describe(ex)); }
    }
}
