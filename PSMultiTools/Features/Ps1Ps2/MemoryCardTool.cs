using System.Collections.ObjectModel;
using System.Globalization;
using Avalonia.Collections;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Formats;
using PSMultiTools.Core.MemoryCards;
using PSMultiTools.Services;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Ps1Ps2;

/// <summary>A file or folder in the list of the memory card.</summary>
public sealed record CardRow(CardEntry Entry)
{
    public string Name => Entry.Name;

    public override string ToString() => Name;

    public string Icon => Entry.IsFolder ? "Icon.Folder" : "Icon.File";

    public string Kind => Entry.IsFolder ? T("Folder") : T("File");

    public string SizeText => Entry.Size is { } size ? ByteSize.Format(size) : "";

    /// <summary>The card stores UTC.</summary>
    public string Modified => Entry.Modified?.ToString("g", CultureInfo.CurrentCulture) ?? "";
}

/// <summary>Reads and writes PS2 memory cards: real ones in the adaptor of the PS3 and image files.</summary>
public sealed partial class MemoryCardTool : ToolViewModel
{
    private const string DialogKey = "ps2.cards";
    private static readonly FileType Images = new(Mark("Memory card images"), "*.ps2", "*.vm2", "*.bin", "*.mc2", "*.mcd", "*.vmc");
    private static readonly FileType[] SaveTypes = [new("PCSX2", "*.ps2"), new("PS3", "*.vm2"), new(Mark("Open PS2 Loader"), "*.bin")];
    private IMemoryCard? card;
    private CardInfo? details;

    public MemoryCardTool() => Selection.CollectionChanged += (_, _) => { OnPropertyChanged(nameof(HasSelection)); OnPropertyChanged(nameof(SelectionText)); };

    // --- Card ---

    public bool HasCard => card is not null;

    /// <summary>True for a real card in the adaptor.</summary>
    public bool IsAdaptor => card is AdaptorCard;

    public string CardName => card?.Name ?? "";

    /// <summary>Size, free space and technical values of the card.</summary>
    [ObservableProperty]
    public partial IReadOnlyList<string> Facts { get; private set; } = [];

    /// <summary>True when a card was read that has no file system.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(CanBrowse), nameof(CanChange), nameof(IsEmptyFolder))]
    public partial bool IsUnformatted { get; private set; }

    // --- Folder ---

    public ObservableCollection<CardRow> Rows { get; } = [];

    public AvaloniaList<object> Selection { get; } = [];

    public bool HasSelection => Selection.Count > 0;

    public string SelectionText => Selection.Count == 0 ? Counts.Entries(Rows.Count) : T(Selection.Count, $"{Selection.Count} selected", $"{Selection.Count} selected");

    /// <summary>The open folder without "/" at the start.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(CanGoUp))]
    public partial string Folder { get; private set; } = "";

    /// <summary>Text of the path box.</summary>
    [ObservableProperty]
    public partial string PathText { get; set; } = "/";

    public bool CanGoUp => Folder.Length > 0;

    // --- State ---

    /// <summary>True while a folder or the values of the card are read.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(CanWork), nameof(CanBrowse), nameof(CanChange), nameof(IsEmptyFolder))]
    public partial bool IsReading { get; private set; }

    /// <summary>The adaptor can do only one thing at a time.</summary>
    public bool CanWork => IsIdle && !IsReading;

    public bool CanBrowse => HasCard && !IsUnformatted && CanWork;

    public bool CanChange => HasCard && CanWork;

    public bool IsEmptyFolder => HasCard && !IsUnformatted && !IsReading && Rows.Count == 0;

    [ObservableProperty]
    public partial bool NeedsDriver { get; private set; }

    [ObservableProperty]
    public partial bool NeedsAccessRule { get; private set; }

    /// <summary>True on FreeBSD, where only image files can be used.</summary>
    [ObservableProperty]
    public partial bool HasNoAdaptor { get; private set; }

    public string AccessRule => AdaptorDriver.UdevRule;

    public string AccessRuleText => T($"Linux allows only the administrator to use the adaptor. Create the file {AdaptorDriver.UdevFile} with this line, then plug in the adaptor again:");

    public override void OnShown() => _ = CheckDriverAsync();

    /// <summary>An image is opened. Other files are added to the open folder of the card.</summary>
    public override void UseFiles(IReadOnlyList<string> files)
    {
        if (files is [var single] && FileInspector.Identify(single) == FileKind.MemoryCard) _ = OpenAsync(() => ImageCard.Open(single));
        else if (CanBrowse) _ = AddPathsAsync(files);
        else ShowError(new UserException(T("Open a memory card first. Then dropped files are added to it.")));
    }

    protected override void OnPropertyChanged(System.ComponentModel.PropertyChangedEventArgs e)
    {
        base.OnPropertyChanged(e);
        if (e.PropertyName != nameof(IsBusy)) return;
        foreach (string name in new[] { nameof(CanWork), nameof(CanBrowse), nameof(CanChange) }) OnPropertyChanged(name);
    }

    // --- Open ---

    [RelayCommand]
    private Task ReadCardAsync() => OpenAsync(() => new AdaptorCard());

    [RelayCommand]
    private async Task OpenImageAsync()
    {
        if (await AppHost.Files.OpenFileAsync(T("Open memory card image"), DialogKey, Images) is { } path) await OpenAsync(() => ImageCard.Open(path));
    }

    [RelayCommand]
    private async Task NewImageAsync()
    {
        if (await AppHost.Dialogs.ShowAsync(new NewCardDialog()) is not { } wanted) return;
        var type = SaveTypes.First(t => t.Matches(wanted.Extension));
        if (await AppHost.Files.SaveFileAsync(T("Save new memory card to"), DialogKey, T("Memory card") + wanted.Extension, type) is not { } path) return;
        await OpenAsync(() => ImageCard.Create(path, wanted.Megabytes, wanted.WithEcc));
    }

    /// <summary>Opens a card and shows its root folder. After an error no old values stay on the page.</summary>
    private async Task OpenAsync(Func<IMemoryCard> open)
    {
        if (!CanWork) return;
        Result = null;
        ShowCard(null, null);
        IMemoryCard? opened = null;
        CardInfo? info = null;
        IReadOnlyList<CardEntry> entries = [];
        bool isRead = await ReadAsync(async operation =>
        {
            opened = open();
            info = await opened.ReadInfoAsync(operation);
            if (info.Free is not null) entries = await opened.ListAsync("", operation);
        });
        if (!isRead) return;
        ShowCard(opened, info);
        ShowFolder("", entries);
    }

    // --- Browse ---

    [RelayCommand]
    private async Task OpenRowAsync(CardRow? row)
    {
        if (row is { Entry.IsFolder: true }) await OpenFolderAsync(row.Entry.Path);
    }

    [RelayCommand]
    private Task GoUpAsync() => OpenFolderAsync(CardPath.Parent(Folder));

    [RelayCommand]
    private Task GoToPathAsync() => OpenFolderAsync(PathText == "/" + Folder ? Folder : CardPath.Clean(PathText.Trim()));

    [RelayCommand]
    private async Task RefreshAsync()
    {
        if (card is null) return;
        Result = null;
        await ReloadAsync();
    }

    private async Task OpenFolderAsync(string folder)
    {
        if (!CanBrowse) return;
        Result = null;
        IReadOnlyList<CardEntry> entries = [];
        if (await ReadAsync(async operation => entries = await card!.ListAsync(folder, operation))) ShowFolder(folder, entries);
        else PathText = "/" + Folder;
    }

    /// <summary>Reads the free space and the open folder again. A folder that is gone leads to the root.</summary>
    private async Task ReloadAsync()
    {
        var current = card!;
        string folder = Folder;
        CardInfo? info = null;
        IReadOnlyList<CardEntry> entries = [];
        bool isRead = await ReadAsync(async operation =>
        {
            info = await current.ReadInfoAsync(operation);
            if (info.Free is null) return;
            try { entries = await current.ListAsync(folder, operation); }
            catch (UserException) when (folder.Length > 0) { entries = await current.ListAsync(folder = "", operation); }
        });
        // Without an answer the card may be gone. Old values would be wrong then.
        if (!isRead) { ShowCard(null, null); return; }
        ShowCard(current, info);
        ShowFolder(folder, entries);
    }

    // --- Change ---

    [RelayCommand]
    private async Task AddFilesAsync() => await AddPathsAsync(await AppHost.Files.OpenFilesAsync(T("Add files to the memory card"), DialogKey + ".files"));

    [RelayCommand]
    private async Task AddFolderAsync()
    {
        if (await AppHost.Files.OpenFolderAsync(T("Add a folder to the memory card"), DialogKey + ".files") is { } folder) await AddPathsAsync([folder]);
    }

    private async Task AddPathsAsync(IReadOnlyList<string> paths)
    {
        if (paths.Count == 0 || !CanBrowse) return;
        Result = null;
        var names = paths.Select(p => Path.GetFileName(Path.TrimEndingDirectorySeparator(p))).ToList();
        try
        {
            foreach (string name in names) if (CardPath.Problem(name) is { } problem) throw new UserException(T($"{name} cannot be stored on a memory card. {problem}"));
            long needed = CardTransfer.SpaceFor(paths);
            if (details?.Free is { } free && needed > free) throw new UserException(T($"The files need {ByteSize.Format(needed)}, but the memory card only has {ByteSize.Format(free)} free."));
        }
        catch (Exception ex) { ShowError(ex); return; }

        var existing = Rows.Select(r => r.Name).Where(n => names.Contains(n, StringComparer.OrdinalIgnoreCase)).ToList();
        if (existing.Count > 0 && !await ConfirmReplaceAsync(T("Replace files on the memory card?"), existing, null)) return;

        string folder = Folder;
        await ChangeAsync(T("Adding files"), async operation =>
        {
            int count = await CardTransfer.AddAsync(card!, paths, folder, operation);
            return new ToolResult(T(count, $"{count} file was added to the memory card.", $"{count} files were added to the memory card."));
        });
    }

    [RelayCommand]
    private async Task ExtractAsync()
    {
        var entries = SelectedEntries();
        if (entries.Count == 0) entries = [.. Rows.Select(r => r.Entry)];
        if (entries.Count == 0 || !CanBrowse) return;
        if (await AppHost.Files.OpenFolderAsync(T("Extract to"), DialogKey + ".extracted") is not { } folder) return;
        var existing = entries.Select(e => e.Name).Where(n => Path.Exists(Path.Combine(folder, FileNames.Clean(n)))).ToList();
        if (existing.Count > 0 && !await ConfirmReplaceAsync(T("Replace files?"), existing, folder)) return;
        string output = entries is [var single] ? Path.Combine(folder, FileNames.Clean(single.Name)) : folder;
        await RunJobAsync(T("Extracting files"), async operation =>
        {
            int count = await CardTransfer.ExtractAsync(card!, entries, folder, operation);
            return new ToolResult(T(count, $"{count} file was extracted.", $"{count} files were extracted.")) { OutputPath = output };
        });
    }

    /// <param name="folder">Folder on this computer, null for the open folder of the memory card.</param>
    private static Task<bool> ConfirmReplaceAsync(string title, List<string> names, string? folder)
    {
        string text = (names, folder) switch
        {
            ([var name], null) => T($"{name} is already in this folder."),
            ([var name], _) => T($"{name} is already in {folder}."),
            (_, null) => T(names.Count, $"{names.Count} of these names is already in this folder.", $"{names.Count} of these names are already in this folder."),
            _ => T(names.Count, $"{names.Count} of these names is already in {folder}.", $"{names.Count} of these names are already in {folder}."),
        };
        return AppHost.Dialogs.ConfirmAsync(title, Sentences(text, T("Files with the same name are replaced.")), T("Replace"));
    }

    [RelayCommand]
    private async Task CreateFolderAsync()
    {
        if (!CanBrowse) return;
        string? Check(string name) => CardPath.Problem(name) ?? (Rows.Any(r => r.Name.Equals(name, StringComparison.OrdinalIgnoreCase)) ? T("This name already exists.") : null);
        if (await AppHost.Dialogs.AskTextAsync(T("New folder"), T("Name of the folder. Saved games use names such as BASLUS-20062."), confirm: T("Create folder"), validate: Check) is not { } folder) return;
        await ChangeAsync(T("Creating the folder"), async operation =>
        {
            await card!.CreateFolderAsync(CardPath.Join(Folder, folder), operation);
            return new ToolResult(T($"The folder {folder} was created."));
        });
    }

    [RelayCommand]
    private async Task DeleteAsync()
    {
        var entries = SelectedEntries();
        if (entries.Count == 0 || !CanBrowse) return;
        string text = entries switch
        {
            [{ IsFolder: true } folder] => T($"The folder {folder.Name} and all files inside will be deleted from the memory card."),
            [var file] => T($"{file.Name} will be deleted from the memory card."),
            _ => T(entries.Count, $"{entries.Count} entry will be deleted from the memory card. Folders are deleted with everything in them.", $"{entries.Count} entries will be deleted from the memory card. Folders are deleted with everything in them."),
        };
        string? names = entries.Count > 1 ? string.Join('\n', entries.Select(e => e.Name)) : null;
        if (!await AppHost.Dialogs.ConfirmAsync(T("Delete from the memory card?"), Sentences(text, T("This cannot be undone.")), T("Delete"), dangerous: true, details: names)) return;
        await ChangeAsync(T("Deleting"), async operation =>
        {
            for (int i = 0; i < entries.Count; i++)
            {
                operation.Report(i, entries.Count, T($"Deleting {entries[i].Name}"));
                await card!.DeleteAsync(entries[i], operation);
            }
            return new ToolResult(entries is [var single] ? T($"{single.Name} was deleted.") : T(entries.Count, $"{entries.Count} entry was deleted.", $"{entries.Count} entries were deleted."));
        });
    }

    [RelayCommand]
    private async Task FormatAsync()
    {
        if (!CanChange) return;
        string text = Sentences(T($"Everything on the memory card ({CardName}) will be deleted, including all saved games."), T("This cannot be undone."));
        if (!await AppHost.Dialogs.ConfirmAsync(T("Format the memory card?"), text, T("Format card"), dangerous: true)) return;
        Folder = "";
        await ChangeAsync(T("Formatting the memory card"), async operation =>
        {
            await card!.FormatAsync(operation);
            return new ToolResult(T("The memory card was formatted."));
        });
    }

    [RelayCommand]
    private async Task SaveImageAsync()
    {
        if (!CanChange) return;
        if (await AppHost.Files.SaveFileAsync(T("Save memory card as image"), DialogKey, IsAdaptor ? T("Memory card") + ".ps2" : CardName, SaveTypes) is not { } path) return;
        await RunJobAsync(T("Saving the memory card"), async operation =>
        {
            await card!.SaveImageAsync(path, operation);
            return new ToolResult(T($"{Path.GetFileName(path)} was saved.")) { OutputPath = path };
        });
    }

    [RelayCommand]
    private async Task InstallFreeMcBootAsync()
    {
        if (card is not AdaptorCard adaptor || !CanChange) return;
        string text = T("The installation is for all models and regions of the PS2 and can be updated later. It takes 4 to 5 minutes. Do not disconnect the adaptor and do not remove the card during this time.");
        if (!await AppHost.Dialogs.ConfirmAsync(T("Install FreeMcBoot 1.94?"), text, T("Install"))) return;
        await ChangeAsync(T("Installing FreeMcBoot"), async operation =>
        {
            await FreeMcBoot.InstallAsync(adaptor, operation);
            return new ToolResult(T("FreeMcBoot was installed. Put the card into slot 1 of the PS2."));
        });
    }

    // --- PS1 cards ---

    /// <summary>PS1 cards have another protocol, so they are saved by an own program and cannot be browsed.</summary>
    [RelayCommand]
    private async Task SavePs1CardAsync()
    {
        if (!CanWork) return;
        if (await AppHost.Files.SaveFileAsync(T("Save PS1 memory card as image"), DialogKey, T("PS1 memory card") + ".mcd", new FileType(T("PS1 memory card"), "*.mcd")) is not { } path) return;
        await RunJobAsync(T("Saving the PS1 memory card"), async operation =>
        {
            await Ps1Card.SaveImageAsync(path, operation);
            return new ToolResult(T($"{Path.GetFileName(path)} was saved. DuckStation and ePSXe can open it.")) { OutputPath = path };
        });
    }

    // --- Driver ---

    private async Task CheckDriverAsync()
    {
        var setup = await Task.Run(AdaptorDriver.Check);
        (NeedsDriver, NeedsAccessRule, HasNoAdaptor) = (setup == AdaptorSetup.DriverMissing, setup == AdaptorSetup.AccessRuleMissing, setup == AdaptorSetup.NotAvailable);
    }

    [RelayCommand]
    private async Task InstallDriverAsync()
    {
        Result = null;
        try
        {
            if (!await AdaptorDriver.InstallAsync(CancellationToken.None)) return;
            await CheckDriverAsync();
            Result = new ToolResult(NeedsDriver ? T("The driver is still missing. Connect the adaptor and install the driver again.") : T("The driver is installed.")) { IsWarning = NeedsDriver };
        }
        catch (Exception ex) { ShowError(ex); }
    }

    [RelayCommand]
    private async Task CopyAccessRuleAsync()
    {
        if (await SystemClipboard.SetTextAsync(AccessRule)) AppHost.Toasts.Success(T("Copied to the clipboard."));
    }

    // --- Helpers ---

    private List<CardEntry> SelectedEntries() => [.. Selection.OfType<CardRow>().Select(r => r.Entry)];

    /// <summary>Runs a job that changes the card and shows the folder again, also after an error.</summary>
    private async Task ChangeAsync(string title, Func<Operation, Task<ToolResult?>> job)
    {
        await RunJobAsync(title, job);
        var result = Result;
        await ReloadAsync();
        // Reading the folder must not hide what happened before.
        if (HasCard || result is { IsError: true }) Result = result;
    }

    /// <summary>Reads something from the card without an entry on the activity page.</summary>
    /// <returns>False after an error, which is shown on the page.</returns>
    private async Task<bool> ReadAsync(Func<Operation, Task> work)
    {
        IsReading = true;
        try
        {
            await Task.Run(() => work(Operation.None));
            return true;
        }
        catch (Exception ex) { ShowError(ex); return false; }
        finally { IsReading = false; }
    }

    private void ShowCard(IMemoryCard? opened, CardInfo? info)
    {
        (card, details) = (opened, info);
        IsUnformatted = info is { Free: null };
        Facts = info is null ? [] : [.. FactsOf(info, opened is AdaptorCard)];
        if (opened is null) ShowFolder("", []);
        foreach (string name in new[] { nameof(HasCard), nameof(IsAdaptor), nameof(CardName), nameof(CanBrowse), nameof(CanChange), nameof(IsEmptyFolder) }) OnPropertyChanged(name);
    }

    private static IEnumerable<string> FactsOf(CardInfo info, bool isAdaptor)
    {
        yield return T($"Size: {ByteSize.Format(info.Size)}");
        yield return info.Free is { } free ? T($"Free: {ByteSize.Format(free)}") : T("Not formatted");
        yield return T($"Page: {Counts.Bytes(info.PageSize)}");
        yield return T($"Block: {T(info.PagesPerBlock, $"{info.PagesPerBlock} page", $"{info.PagesPerBlock} pages")}");
        yield return T($"ECC: {(info.HasEcc ? T("yes") : T("no"))}");
        if (!isAdaptor) yield break;
        yield return T($"Bad block management: {(info.HasBadBlockManagement ? T("yes") : T("no"))}");
        if (info.EraseByte is { } erased) yield return T($"Erase byte: 0x{erased:X2}");
    }

    private void ShowFolder(string folder, IReadOnlyList<CardEntry> entries)
    {
        Selection.Clear();
        Rows.Clear();
        foreach (var entry in entries.OrderByDescending(e => e.IsFolder).ThenBy(e => e.Name, StringComparer.OrdinalIgnoreCase)) Rows.Add(new CardRow(entry));
        Folder = CardPath.Clean(folder);
        PathText = "/" + Folder;
        OnPropertyChanged(nameof(SelectionText));
        OnPropertyChanged(nameof(IsEmptyFolder));
    }
}
