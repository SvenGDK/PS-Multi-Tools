using Avalonia.Media.Imaging;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Library;
using PSMultiTools.Core.Net;
using PSMultiTools.Core.Psx;
using PSMultiTools.Core.Psx.Drives;
using PSMultiTools.Core.Psx.Projects;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Psx;

/// <summary>A picture of the project on the page.</summary>
public sealed partial class PictureSlot(ProjectPicture picture, string label) : ObservableObject
{
    public ProjectPicture Picture => picture;

    public string Label => label;

    /// <summary>Covers are higher than wide, the other pictures wider than high.</summary>
    public double Width => picture == ProjectPicture.Cover ? 112 : 206;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasPreview))]
    public partial Bitmap? Preview { get; private set; }

    public bool HasPreview => Preview is not null;

    /// <summary>Shows a picture, or nothing for null.</summary>
    public void Show(byte[]? data) => Preview = data is null ? null : new Bitmap(new MemoryStream(PSMultiTools.Core.Imaging.Pictures.ToPng(data)));
}

/// <summary>
/// Creates and edits a project: the game or program, and the texts and pictures for the menu of the PSX. There is one page for each
/// kind of project.
/// </summary>
public sealed partial class ProjectTool : ToolViewModel
{
    private const string UninstallQuestion = "Do you want to uninstall this game?";
    private static readonly FileType Images = new(Mark("Disc images"), "*.iso", "*.cue", "*.bin", "*.img"), VcdFiles = new(Mark("VCD files"), "*.vcd"), Programs = new(Mark("PS2 programs"), "*.elf", "*.kelf"), Icons = new(Mark("PS2 icons"), "*.ico", "*.icn");
    internal static readonly FileType PictureFiles = new(Mark("Pictures"), "*.png", "*.jpg", "*.jpeg", "*.bmp", "*.webp", "*.gif", "*.dds");
    private readonly PsxProjectKind kind;
    private readonly FileField source;
    private readonly FileListField discs;
    private readonly TextField name = new(T("Project name")) { IsRequired = true, Placeholder = T("Name in the list of projects") };
    private readonly FolderField folder = new(T("Project folder")) { IsRequired = true, DialogKey = "psx.projects" };
    private readonly TextField title = new(T("Title")) { IsRequired = true };
    private readonly TextField id;
    private readonly TextField uninstall = new(T("Uninstall message")) { Placeholder = T("Optional") };
    private readonly FileField icon = new(T("Icon"), Icons) { DialogKey = "psx.icon", Help = T("A PS2 icon like those on memory cards, optional. Windows icons do not work.") };
    private readonly InfoField remaining = new(T("Room for these texts"));
    private readonly Dictionary<Field, string> suggested = [];
    private ProjectContent content = ProjectContent.Load(new PsxProject());
    private bool isLoading;
    private int identifyNumber;

    public ProjectTool(PsxProjectKind kind)
    {
        this.kind = kind;
        source = kind == PsxProjectKind.Homebrew ? new FileField(T("Program"), Programs) { IsRequired = true, DialogKey = "psx.program", Help = T("An ELF file, or a KELF file that is already wrapped for the console.") }
            : new FileField(T("Disc image"), Images) { IsRequired = true, DialogKey = "psx.image", Help = T("An ISO file, or a CUE sheet with one BIN file.") };
        discs = new FileListField(T("Discs"), VcdFiles) { IsRequired = true, MaxFiles = PsxProject.MaxDiscs, CanSort = true, DialogKey = "psx.vcd" };
        id = kind switch
        {
            PsxProjectKind.Homebrew => new TextField(T("Subtitle")) { Placeholder = T("Optional") },
            PsxProjectKind.Ps1Game => new TextField(T("Game ID")) { Placeholder = "SLUS-12345" },
            _ => new TextField(T("Game ID")) { IsRequired = true, Placeholder = "SLUS_123.45", Validate = text => PsxProject.ToStartFile(text).Length == 0 ? T("Enter the ID in the form SLUS_123.45.") : null },
        };
        Slots = kind == PsxProjectKind.Homebrew ? [new(ProjectPicture.Cover, T("Cover"))]
            : [new(ProjectPicture.Cover, T("Cover")), new(ProjectPicture.Background, T("Background")), new(ProjectPicture.Screenshot1, T("Screenshot 1")), new(ProjectPicture.Screenshot2, T("Screenshot 2"))];
        FileSections = [new FormSection(null, [kind == PsxProjectKind.Ps1Game ? discs : source, name, folder])];
        MenuSections = [new FormSection(T("Texts in the menu"), [title, id, uninstall, remaining, icon])];
        Regions = [new(T("Not set"), ""), new(T("Europe"), "E"), new(T("America"), "U"), new(T("Japan"), "J")];
        Region = Regions[0];
        Dma = DmaMode.Of(HdlOptions.DefaultDma);

        source.Changed += _ => OnSourceChanged();
        discs.Changed += OnDiscsChanged;
        foreach (var field in (TextField[])[title, id, uninstall]) field.Changed += _ => OnTextChanged();
        name.Changed += _ => OnTextChanged();
        folder.Changed += _ => HasChanges |= !isLoading;
        icon.Changed += _ => HasChanges |= !isLoading;
        PropertyChanged += (_, e) => HasChanges |= !isLoading && e.PropertyName is nameof(InfoTitle) or nameof(ReleaseDate) or nameof(Developer) or nameof(Publisher) or nameof(Genre) or nameof(Website) or nameof(Note) or nameof(Region) or nameof(ShowSubtitle) or nameof(ShowCopyright) or nameof(Dma);
        Show(new PsxProject { Kind = kind });
    }

    public override bool HasUnsavedChanges => HasChanges;

    public bool IsGame => kind != PsxProjectKind.Homebrew;

    public bool IsPs2 => kind == PsxProjectKind.Ps2Game;

    public IReadOnlyList<FormSection> FileSections { get; }

    public IReadOnlyList<FormSection> MenuSections { get; }

    public IReadOnlyList<PictureSlot> Slots { get; }

    public IReadOnlyList<RegionChoice> Regions { get; }

    /// <summary>File of the project, or a hint for a new one.</summary>
    [ObservableProperty]
    public partial string State { get; private set; } = "";

    [ObservableProperty]
    public partial bool HasChanges { get; private set; }

    [ObservableProperty]
    public partial bool IsSaved { get; private set; }

    // --- Information page ---

    [ObservableProperty]
    public partial string InfoTitle { get; set; } = "";

    [ObservableProperty]
    public partial string ReleaseDate { get; set; } = "";

    [ObservableProperty]
    public partial string Developer { get; set; } = "";

    [ObservableProperty]
    public partial string Publisher { get; set; } = "";

    [ObservableProperty]
    public partial string Genre { get; set; } = "";

    [ObservableProperty]
    public partial string Website { get; set; } = "";

    [ObservableProperty]
    public partial string Note { get; set; } = "";

    [ObservableProperty]
    public partial RegionChoice Region { get; set; }

    [ObservableProperty]
    public partial bool ShowSubtitle { get; set; }

    [ObservableProperty]
    public partial bool ShowCopyright { get; set; }

    // --- Options of PS2 games ---

    [ObservableProperty]
    public partial IReadOnlyList<GameMode> Modes { get; private set; } = [];

    public IReadOnlyList<DmaMode> DmaModes => DmaMode.All;

    [ObservableProperty]
    public partial DmaMode Dma { get; set; }

    // --- Opening ---

    /// <summary>Starts with an empty project.</summary>
    public void StartNew() => _ = ReplaceAsync(() => Show(new PsxProject { Kind = kind }));

    /// <summary>Opens a saved project. It is read again, because its file may have changed.</summary>
    public void Open(PsxProject project) => _ = ReplaceAsync(() => Show(File.Exists(project.File) ? PsxProject.Load(project.File) : project));

    /// <summary>Creates a project from a backup, for example from a library. The data of the game is loaded at once.</summary>
    /// <param name="backup">ISO or CUE for PS2 games, VCD for PS1 games.</param>
    /// <param name="knownTitle">Title, or null to take it from the list of games or the file name.</param>
    /// <param name="knownId">Title ID in any form, or null to read it from the disc.</param>
    public void Import(string backup, string? knownTitle = null, string? knownId = null) => Import([backup], knownTitle, knownId);

    private void Import(IReadOnlyList<string> backups, string? knownTitle, string? knownId) => _ = ReplaceAsync(async () =>
    {
        Show(new PsxProject { Kind = kind });
        if (knownTitle is { Length: > 0 }) { Suggest(title, knownTitle); Suggest(name, knownTitle); }
        if (knownId is { Length: > 0 }) Suggest(id, kind == PsxProjectKind.Ps2Game ? PsxProject.ToStartFile(knownId) : PsxProject.ToTitleId(knownId));
        if (kind == PsxProjectKind.Ps1Game) discs.Add(backups);
        else source.TryDrop(backups[0]);
        await IdentifyAsync(backups[0]);
        if (IsGame && PsxProject.ToTitleId(id.Value).Length > 0) await LoadDataAsync();
    });

    public override void UseFiles(IReadOnlyList<string> files)
    {
        string first = files[0];
        if (FileNames.HasExtension(first, PsxProject.FileExtension)) { _ = OpenFileAsync(first); return; }
        if (icon.TryDrop(first)) return;
        if (PictureFiles.Matches(first) && File.Exists(first)) { _ = SetPictureAsync(Slots[0], first); return; }
        if (kind == PsxProjectKind.Ps1Game)
        {
            var vcds = files.Where(VcdFiles.Matches).ToList();
            if (vcds.Count == 0) { Result = NeedsVcd(first); return; }
            // More discs join a project that has no saved state yet.
            if (discs.Files.Count > 0 && content.Project.File.Length == 0 && HasChanges) { discs.Add(vcds); return; }
            Import(vcds, null, null);
        }
        else if ((IsPs2 ? Images : Programs).Matches(first)) Import(first);
        else Result = new ToolResult(T($"{Path.GetFileName(first)} cannot be used here.")) { IsError = true };
    }

    // --- Commands ---

    [RelayCommand]
    private void New() => StartNew();

    [RelayCommand]
    private Task SaveAsync() => SaveAsync(prepare: false);

    [RelayCommand]
    private Task SaveAndPrepareAsync() => SaveAsync(prepare: true);

    /// <summary>Loads texts and pictures from psxdatacenter.com. The cover can also come from the collection of the author.</summary>
    [RelayCommand]
    private async Task LoadDataAsync()
    {
        string gameId = PsxProject.ToTitleId(id.Value), knownTitle = title.Value;
        if (gameId.Length == 0) { Result = new ToolResult(T("Enter the game ID first, for example SLUS-12345. It is also read from the disc image.")) { IsError = true }; return; }
        GameFacts? facts = null;
        var pictures = new Dictionary<ProjectPicture, byte[]>();
        var result = await RunJobAsync(T("Load data of the game"), async operation =>
        {
            operation.Begin(T("Asking psxdatacenter.com"));
            facts = await PsxDatacenter.LoadAsync(gameId, knownTitle, IsPs2, operation.Token).ConfigureAwait(false);
            (ProjectPicture Picture, string Url)[] addresses = [(ProjectPicture.Cover, facts?.CoverUrl ?? ""), (ProjectPicture.Background, facts?.BackgroundUrl ?? ""),
                (ProjectPicture.Screenshot1, facts?.ScreenshotUrls.ElementAtOrDefault(0) ?? ""), (ProjectPicture.Screenshot2, facts?.ScreenshotUrls.ElementAtOrDefault(1) ?? "")];
            operation.Begin(T("Loading the pictures"));
            foreach (var (picture, url) in addresses)
                if (url.Length > 0 && await LoadPictureAsync(url, operation).ConfigureAwait(false) is { } data) pictures[picture] = data;
            if (!pictures.ContainsKey(ProjectPicture.Cover) && await LoadPictureAsync(GameTitles.CoverUrl(gameId, IsPs2), operation).ConfigureAwait(false) is { } cover) pictures[ProjectPicture.Cover] = cover;
            return facts is null
                ? new ToolResult(pictures.Count > 0 ? T($"psxdatacenter.com does not know {gameId}. Only a cover was found.") : T($"No data was found for {gameId}. Check the ID, or enter texts and pictures yourself.")) { IsWarning = true }
                : new ToolResult(T(pictures.Count, $"The texts and {pictures.Count} picture were loaded. Check them and save the project.", $"The texts and {pictures.Count} pictures were loaded. Check them and save the project."));
        });
        if (result is null) return;
        if (facts is not null) Apply(facts);
        foreach (var slot in Slots)
            if (pictures.TryGetValue(slot.Picture, out byte[]? data)) SetPicture(slot, data);
        if (facts is null && Region.Code.Length == 0) SelectRegion(PsxProject.RegionOf(gameId));
    }

    [RelayCommand]
    private async Task ChoosePictureAsync(PictureSlot slot)
    {
        if (await AppHost.Files.OpenFileAsync(slot.Label, "psx.pictures", PictureFiles) is { } file) await SetPictureAsync(slot, file);
    }

    [RelayCommand]
    private void RemovePicture(PictureSlot slot) => SetPicture(slot, null);

    /// <summary>Uses a picture file, also from drag and drop.</summary>
    public async Task SetPictureAsync(PictureSlot slot, string file)
    {
        try { SetPicture(slot, await File.ReadAllBytesAsync(file)); }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or UserException) { ShowError(ex); }
    }

    // --- Project and fields ---

    private async Task SaveAsync(bool prepare)
    {
        if (IsBusy) return;
        bool isValid = true;
        foreach (var field in FileSections.Concat(MenuSections).SelectMany(s => s.Fields)) isValid &= (field.Error = field.Check()) is null;
        if (!isValid) { Result = new ToolResult(T("Some values are missing. The fields show which ones.")) { IsError = true }; return; }

        var project = content.Project;
        var store = PsxProjects.Store;
        try
        {
            string target = Path.GetFullPath(folder.Value);
            if (store.Load().Projects.FirstOrDefault(p => p.File != project.File && p.Folder.Length > 0 && Path.GetFullPath(p.Folder).Equals(target, StringComparison.OrdinalIgnoreCase)) is { } other)
            {
                folder.Error = T($"The project {other.Name} already uses this folder.");
                return;
            }
            Collect(project, target);
            if (content.FindProblem() is { } problem) { Result = new ToolResult(problem) { IsError = true }; return; }
            if (project.File.Length == 0) { Folders.Create(store.Folder); project.File = store.FileFor(project.Name); }
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or ArgumentException or NotSupportedException) { ShowError(ex); return; }

        var saved = await RunJobAsync(T("Save the project"), operation =>
        {
            content.Save(operation);
            return Task.FromResult<ToolResult?>(new ToolResult(T($"{project.Name} was saved.")) { OutputPath = project.Folder });
        });
        if (saved is null) { UpdateState(); return; }
        HasChanges = false;
        UpdateState();
        // The discs now lie in the project folder. The list keeps the original files.
        if (prepare && !await PsxProjects.PrepareAsync(project)) return;
        if (!prepare) PsxProjects.NotifyChanged();
        Result = ProjectPreparer.IsPrepared(project)
            ? new ToolResult(prepare ? T($"{project.Name} was saved and prepared.") : T($"{project.Name} was saved.")) { OutputPath = project.Folder, Actions = [new ResultAction(T("Install"), () => PsxProjects.OpenInstaller(project))] }
            : saved with { Actions = [new ResultAction(T("Prepare"), () => _ = PsxProjects.PrepareAsync(project))] };
    }

    /// <summary>Puts the values of the page into the project.</summary>
    private void Collect(PsxProject project, string target)
    {
        string main = kind == PsxProjectKind.Ps1Game ? discs.Files[0] : source.Value;
        // Another program has to be wrapped again. Games start with the same file as before.
        if (kind == PsxProjectKind.Homebrew && !main.Equals(project.Source, StringComparison.Ordinal)) project.IsPrepared = false;
        (project.Name, project.Folder, project.Source) = (name.Value, target, main);
        project.Id = kind switch { PsxProjectKind.Ps2Game => PsxProject.ToStartFile(id.Value), PsxProjectKind.Ps1Game when PsxProject.ToTitleId(id.Value) is { Length: > 0 } known => known, _ => id.Value };
        project.MoreDiscs.Clear();
        if (kind == PsxProjectKind.Ps1Game) project.MoreDiscs.AddRange(discs.Files.Skip(1));
        project.Flags = GameMode.FlagsOf(Modes);
        project.Dma = Dma.Value;
        content.IconSource = icon.Value;
        (content.Icon.Title, content.Icon.Subtitle, content.Icon.UninstallMessage) = (title.Value, project.Id, uninstall.Value);
        var info = content.Info;
        info.Title = InfoTitle.Trim() is { Length: > 0 } own ? own : title.Value;
        info.TitleId = IsGame && project.TitleId.Length > 0 ? project.TitleId : id.Value;
        (info.ReleaseDate, info.Developer, info.Publisher, info.Genre, info.Website, info.Note) = (ReleaseDate.Trim(), Developer.Trim(), Publisher.Trim(), Genre.Trim(), Website.Trim(), Note.Trim());
        (info.Area, info.ShowSubtitle, info.ShowCopyright) = (Region.Code, ShowSubtitle, ShowCopyright);
    }

    /// <summary>Shows a project on the page.</summary>
    private void Show(PsxProject project)
    {
        isLoading = true;
        try
        {
            Result = null;
            suggested.Clear();
            content = ProjectContent.Load(project);
            bool isNew = project.File.Length == 0;
            source.Path = kind == PsxProjectKind.Ps1Game ? "" : project.Source;
            discs.Files.Clear();
            if (kind == PsxProjectKind.Ps1Game) foreach (string disc in project.Discs) discs.Files.Add(disc);
            (name.Text, folder.Path) = (project.Name, project.Folder);
            title.Text = content.Icon.Title;
            id.Text = content.Icon.Subtitle.Length > 0 ? content.Icon.Subtitle : project.Id;
            uninstall.Text = isNew && IsGame ? UninstallQuestion : content.Icon.UninstallMessage;
            icon.Path = content.IconSource;
            var info = content.Info;
            InfoTitle = info.Title == content.Icon.Title ? "" : info.Title;
            (ReleaseDate, Developer, Publisher, Genre, Website, Note) = (info.ReleaseDate, info.Developer, info.Publisher, info.Genre, info.Website, info.Note);
            (ShowSubtitle, ShowCopyright) = (info.ShowSubtitle, info.ShowCopyright);
            Region = Regions[0];
            SelectRegion(info.Area);
            Modes = GameMode.Create(project.Flags);
            foreach (var mode in Modes) mode.PropertyChanged += (_, _) => HasChanges = true;
            Dma = DmaMode.Of(project.Dma);
            foreach (var slot in Slots) ShowPicture(slot);
            foreach (var field in FileSections.Concat(MenuSections).SelectMany(s => s.Fields)) field.Error = null;
            UpdateDiscHelp();
        }
        finally { isLoading = false; }
        OnTextChanged();
        HasChanges = false;
        UpdateState();
    }

    private void UpdateState()
    {
        IsSaved = content.Project.File.Length > 0;
        State = IsSaved ? T($"Project file: {content.Project.File}") : T("New project, not saved yet");
    }

    /// <summary>Runs an action that replaces the shown project, after a question when there are changes.</summary>
    private async Task ReplaceAsync(Func<Task> show)
    {
        if (IsBusy) { AppHost.Toasts.Info(T("The page is still busy. Wait until the job is finished.")); return; }
        if (HasChanges && !await AppHost.Dialogs.ConfirmAsync(T("Unsaved changes"), name.Value.Length > 0 ? T($"The changes to {name.Value} are not saved.") : T("The changes to the project are not saved."), T("Discard changes"), dangerous: true)) return;
        try { await show(); }
        catch (Exception ex) when (ex is UserException or IOException or UnauthorizedAccessException) { ShowError(ex); }
    }

    private Task ReplaceAsync(Action show) => ReplaceAsync(() => { show(); return Task.CompletedTask; });

    private async Task OpenFileAsync(string file)
    {
        try
        {
            var project = await Task.Run(() => PsxProject.Load(file));
            if (project.Kind == kind) Open(project);
            else PsxProjects.Edit(project);
        }
        catch (Exception ex) when (ex is UserException or IOException or UnauthorizedAccessException) { ShowError(ex); }
    }

    // --- Automatic values ---

    private void OnSourceChanged()
    {
        if (isLoading) return;
        HasChanges = true;
        if (File.Exists(source.Value)) _ = IdentifyAsync(source.Value);
    }

    private void OnDiscsChanged()
    {
        if (isLoading) return;
        HasChanges = true;
        UpdateDiscHelp();
        if (discs.Files.Count > 0) _ = IdentifyAsync(discs.Files[0]);
    }

    private void UpdateDiscHelp() => discs.Help = discs.Files.Count == 0 ? T("One VCD file for each disc, up to 4. Convert BIN and CUE files to VCD first.")
        : T($"DISCS.TXT gets this order: {ListOf(discs.Files.Select((_, i) => PsxProject.DiscName(i)))}. The files are copied into the project.");

    /// <summary>Reads the ID from the disc and suggests all values that depend on it. Values the user has typed stay.</summary>
    private async Task IdentifyAsync(string file)
    {
        int number = ++identifyNumber;
        string gameId = "", found = "";
        if (IsGame)
        {
            try
            {
                (gameId, found) = await Task.Run(() =>
                {
                    var image = GameImage.Open(file);
                    return (image.TitleId, Ps1Ps2Titles.Find(IsPs2 ? ConsoleId.PS2 : ConsoleId.PS1, image.TitleId) ?? "");
                });
            }
            catch (Exception ex) when (ex is UserException or IOException or UnauthorizedAccessException) { if (number == identifyNumber) (kind == PsxProjectKind.Ps1Game ? (Field)discs : source).Error = UserException.Describe(ex); }
            if (number != identifyNumber) return;
        }
        if (gameId.Length > 0)
        {
            string text = IsPs2 ? PsxProject.ToStartFile(gameId) : gameId;
            if (PsxProject.ToTitleId(id.Value) is { Length: > 0 } old && old != gameId && !IsSuggested(id)
                && await AppHost.Dialogs.ConfirmAsync(T("Different game"), T($"The disc has the ID {gameId}, but the project has {old}. Use the ID and the title of the disc?"), T("Use the disc"), T("Keep the project"))) (id.Text, title.Text) = (text, "");
            Suggest(id, text);
        }
        if (found.Length == 0) found = GameTitles.FromFileName(file);
        Suggest(title, found);
        Suggest(name, title.Value);
        if (Region.Code.Length == 0) SelectRegion(PsxProject.RegionOf(gameId));
    }

    private bool IsSuggested(TextField field) => field.Value.Length == 0 || suggested.GetValueOrDefault(field) == field.Value;

    /// <summary>Fills in a value when the field is empty or still has an earlier suggestion.</summary>
    private void Suggest(TextField field, string value)
    {
        if (value.Length == 0 || !IsSuggested(field)) return;
        suggested[field] = value;
        field.Text = value;
    }

    /// <summary>Title and name decide about the folder, and the texts share the room in icon.sys.</summary>
    private void OnTextChanged()
    {
        if (isLoading) return;
        HasChanges = true;
        if (content.Project.File.Length == 0 && (folder.IsEmpty || suggested.GetValueOrDefault(folder) == folder.Value) && name.Value.Length > 0)
        {
            string value = PsxProjects.Store.FolderFor(name.Value, IsGame ? PsxProject.ToTitleId(id.Value) : "");
            suggested[folder] = value;
            folder.Path = value;
        }
        (content.Icon.Title, content.Icon.Subtitle, content.Icon.UninstallMessage) = (title.Value, id.Value, uninstall.Value);
        int left = content.Icon.Remaining;
        remaining.Text = left >= 0 ? T(left, $"{left} byte left", $"{left} bytes left")
            : T(-left, $"{-left} byte too long. Shorten the texts. The console has room for {IconSys.MaxSize} bytes.", $"{-left} bytes too long. Shorten the texts. The console has room for {IconSys.MaxSize} bytes.");
    }

    private void Apply(GameFacts facts)
    {
        Suggest(title, facts.Title);
        Suggest(name, facts.Title);
        SelectRegion(facts.Area);
        (Genre, Developer, Publisher, ReleaseDate) = (facts.Genre, facts.Developer, facts.Publisher, facts.ReleaseDate);
        if (facts.Website.Length > 0) Website = facts.Website;
    }

    private void SelectRegion(string code) => Region = Regions.FirstOrDefault(r => r.Code == code) ?? Region;

    // --- Pictures ---

    private void SetPicture(PictureSlot slot, byte[]? data)
    {
        content.SetPicture(slot.Picture, data);
        HasChanges = true;
        ShowPicture(slot);
    }

    private void ShowPicture(PictureSlot slot)
    {
        try { slot.Show(content.Picture(slot.Picture)); }
        catch (UserException ex) { AppLog.Error($"{slot.Label} cannot be shown", ex); slot.Show(null); }
    }

    /// <summary>Loads a picture and makes sure that it is one. Sites answer with a page when a picture is missing.</summary>
    private static async Task<byte[]?> LoadPictureAsync(string url, Operation operation)
    {
        try
        {
            if (await Http.GetBytesAsync(url, operation.Token).ConfigureAwait(false) is not { } data) return null;
            Core.Imaging.Pictures.SizeOf(data);
            return data;
        }
        catch (Exception ex) when (ex is UserException or HttpRequestException) { operation.Log(Titled(url, UserException.Describe(ex))); return null; }
    }

    private static ToolResult NeedsVcd(string file)
    {
        const string Converter = "ps1.pops";
        bool canConvert = AppHost.Tools.Find(Converter) is not null && FileNames.HasExtension(file, ".cue", ".bin");
        return new ToolResult(T($"{Path.GetFileName(file)} cannot be used directly. PS1 games need the VCD format of POPS."))
        {
            IsWarning = true,
            Actions = canConvert ? [new ResultAction(T("Convert to VCD"), () => AppHost.Navigator.OpenTool(Converter, [file]))] : [],
        };
    }
}

/// <summary>Region of the information page.</summary>
public sealed record RegionChoice(string Name, string Code)
{
    public override string ToString() => Name;
}
