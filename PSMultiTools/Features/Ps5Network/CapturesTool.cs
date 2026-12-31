using System.Collections.ObjectModel;
using System.Globalization;
using Avalonia.Media.Imaging;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Catalog;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Net;
using PSMultiTools.Features.Packages;
using PSMultiTools.Features.Shared;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps5Network;

/// <summary>A screenshot or video in the grid. Its small picture is loaded when the grid shows it for the first time.</summary>
public sealed class CaptureItem(Capture capture, string game, Action<CaptureItem> askForPicture) : ObservableObject
{
    private Bitmap? picture;
    private bool wasAsked;

    public Capture Capture => capture;

    public string Game => game;

    public string Details => ListOf([capture.Taken.ToString("g", CultureInfo.CurrentCulture), ByteSize.Format(capture.Size)]);

    public string Name => capture.Name;

    public string Icon => capture.IsVideo ? "Icon.Film" : "Icon.Image";

    public bool IsVideo => capture.IsVideo;

    public bool IsHdr => capture.IsHdr;

    public bool HasPicture => picture is not null;

    public Bitmap? Picture
    {
        get
        {
            if (!wasAsked) { wasAsked = true; askForPicture(this); }
            return picture;
        }
    }

    public void Show(Bitmap bitmap)
    {
        picture = bitmap;
        OnPropertyChanged(nameof(Picture));
        OnPropertyChanged(nameof(HasPicture));
    }
}

/// <summary>Copies the screenshots and videos of a PS4 or PS5 to this computer.</summary>
public sealed partial class CapturesTool : ToolViewModel
{
    private const string ConsoleKey = "captures.console", ConvertKey = "captures.convert";

    [Text]
    private const string All = "All", Screenshots = "Screenshots", Videos = "Videos";
    private readonly FolderField target = new(T("Save to")) { DialogKey = "captures.target" };
    private IReadOnlyList<CaptureItem> items = [];
    private IReadOnlyDictionary<string, string> names = new Dictionary<string, string>();
    private PreviewQueue? previews;

    public CapturesTool()
    {
        var console = AppHost.Settings.Values.GetValueOrDefault(ConsoleKey) == nameof(ConsoleId.PS4) ? ConsoleId.PS4 : ConsoleId.PS5;
        ConsoleChoice = new ChoiceField(T("Console"), [new Choice("PS4", ConsoleId.PS4), new Choice("PS5", ConsoleId.PS5)], console == ConsoleId.PS4 ? 0 : 1) { AsButtons = true };
        Address = ConsoleAddressField.Ftp(console);
        Address.Consoles = ConsoleChoice;
        Converts = new CheckField(T("Save HDR screenshots as JPG"), AppHost.Settings.Values.GetValueOrDefault(ConvertKey) != "false") { Help = T("The PS5 saves HDR screenshots as JPEG XR files, which most programs cannot open.") };
        GameChoice = new ChoiceField(T("Game"), [new Choice(T("All games"), null)]);
        ConsoleChoice.Changed += _ => UseConsole(ConsoleChoice.ValueAs<ConsoleId>());
        GameChoice.Changed += _ => ShowItems();
        Converts.Changed += _ => AppHost.SettingsStore.Update(s => s.Values[ConvertKey] = Converts.IsChecked ? "true" : "false");
    }

    public ChoiceField ConsoleChoice { get; }

    public ConsoleAddressField Address { get; }

    public CheckField Converts { get; }

    public FolderField Target => target;

    public static string DefaultTarget => Path.Combine(AppHost.Settings.EffectiveDownloadFolder, "Captures");

    /// <summary>All, screenshots or videos.</summary>
    public ObservableCollection<FilterOption> Kinds { get; } = [];

    public ChoiceField GameChoice { get; }

    /// <summary>What the filters let through.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasNoHits), nameof(CopyLabel))]
    public partial IReadOnlyList<CaptureItem> Visible { get; private set; } = [];

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasNoItems), nameof(HasNoHits), nameof(HasHdr), nameof(EmptyText))]
    public partial bool HasItems { get; private set; }

    public bool HasNoItems => !HasItems;

    public bool HasNoHits => HasItems && Visible.Count == 0;

    public bool HasHdr => items.Any(i => i.IsHdr);

    /// <summary>True after a list was loaded, even when it is empty.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(EmptyText))]
    public partial bool WasLoaded { get; private set; }

    public string EmptyText => WasLoaded ? T("This console has no screenshots and no videos.")
        : T("Start an FTP server on the console, for example GoldHEN, etaHEN or the ftpsrv payload. The files on the console stay as they are.");

    /// <summary>The chosen tiles. The view keeps this list up to date.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(CopyLabel))]
    public partial IReadOnlyList<CaptureItem> Selected { get; set; } = [];

    /// <summary>Without a choice the button copies everything that the filters show.</summary>
    public string CopyLabel
    {
        get
        {
            var chosen = Chosen;
            string size = ByteSize.Format(chosen.Sum(i => i.Capture.Size));
            return T(chosen.Count, $"Copy {chosen.Count} file ({size})", $"Copy {chosen.Count} files ({size})");
        }
    }

    private IReadOnlyList<CaptureItem> Chosen => Selected.Count > 0 ? Selected : Visible;

    public override void OnShown() => Address.Refresh();

    [RelayCommand]
    private async Task LoadAsync()
    {
        if (!Address.IsComplete()) return;
        var address = Address.Address;
        IReadOnlyList<Capture>? captures = null;
        await RunJobAsync(T("Reading the file list"), async operation =>
        {
            await using var ftp = await ConsoleFtp.ConnectToAnyAsync(address, operation.Token);
            var found = await ConsoleCaptures.ListAsync(ftp, operation);
            operation.Begin(T("Reading the names of the games"));
            names = await ConsoleCaptures.NamesAsync(ftp, found.Select(c => c.TitleId), operation);
            captures = found;
            return null;
        });
        if (captures is null) return;
        previews?.Stop();
        previews = new PreviewQueue(address);
        items = [.. captures.Select(c => new CaptureItem(c, GameOf(c), previews.Add))];
        ShowFilters();
        (WasLoaded, HasItems) = (true, items.Count > 0);
        ShowItems();
        OnPropertyChanged(nameof(HasHdr));
    }

    [RelayCommand]
    private void SelectKind(FilterOption option)
    {
        foreach (var kind in Kinds) kind.IsSelected = ReferenceEquals(kind, option);
        ShowItems();
    }

    [RelayCommand]
    private async Task CopyAsync()
    {
        var chosen = Chosen;
        target.Error = target.Check();
        if (chosen.Count == 0 || target.HasError || !Address.IsComplete()) return;
        string folder = target.IsEmpty ? DefaultTarget : target.Value;
        bool converts = Converts.IsChecked;
        await RunJobAsync(T("Copying screenshots and videos"), async operation =>
        {
            await using var ftp = await ConsoleFtp.ConnectToAnyAsync(Address.Address, operation.Token);
            var copy = await ConsoleCaptures.CopyAsync(ftp, [.. chosen.Select(i => i.Capture)], GameOf, folder, converts, operation);
            return Describe(copy, folder);
        });
    }

    private static ToolResult Describe(CaptureCopy copy, string folder)
    {
        string size = ByteSize.Format(copy.Files.Sum(ByteSize.OfFile));
        var texts = new List<string>();
        if (copy.Files.Count > 0) texts.Add(T(copy.Files.Count, $"{copy.Files.Count} file was copied ({size}).", $"{copy.Files.Count} files were copied ({size})."));
        if (copy.Existing > 0) texts.Add(T(copy.Existing, $"{copy.Existing} file was in the folder already.", $"{copy.Existing} files were in the folder already."));
        if (copy.Failures is { Count: > 0 } failures)
        {
            string failed = FirstOf([.. failures.Select(f => RemotePath.NameOf(f.Path))]);
            texts.Add(T(failures.Count, $"{failures.Count} file could not be copied: {failed}. The log shows the reason.", $"{failures.Count} files could not be copied: {failed}. The log shows the reasons."));
        }
        // With a single game the button "Open folder" leads directly to its files.
        string?[] folders = [.. copy.Files.Select(Path.GetDirectoryName).Distinct()];
        return new ToolResult(Sentences([.. texts])) { IsWarning = copy.Failures.Count > 0, OutputPath = folders is [{ } single] ? single : Directory.Exists(folder) ? folder : null };
    }

    /// <summary>Name of the game, its ID when the console has no name, or "Other" for pictures of the menus.</summary>
    private string GameOf(Capture capture) => capture.TitleId.Length == 0 ? T("Other") : names.GetValueOrDefault(capture.TitleId, capture.TitleId);

    private void UseConsole(ConsoleId console)
    {
        AppHost.SettingsStore.Update(s => s.Values[ConsoleKey] = console.ToString());
        Address.Console = console;
        Address.Refresh();
        previews?.Stop();
        items = [];
        (WasLoaded, HasItems) = (false, false);
        ShowItems();
    }

    private void ShowFilters()
    {
        Kinds.Clear();
        int videos = items.Count(i => i.IsVideo);
        Kinds.Add(new FilterOption(All, items.Count) { IsSelected = true });
        if (videos > 0 && videos < items.Count)
        {
            Kinds.Add(new FilterOption(Screenshots, items.Count - videos));
            Kinds.Add(new FilterOption(Videos, videos));
        }
        GameChoice.Reset([new Choice(T("All games"), null), .. items.GroupBy(i => i.Game).OrderBy(g => g.Key, StringComparer.CurrentCultureIgnoreCase).Select(g => new Choice($"{g.Key} ({g.Count()})", g.Key))]);
    }

    private void ShowItems()
    {
        string kind = Kinds.FirstOrDefault(k => k.IsSelected)?.Name ?? All;
        string? game = GameChoice.Selected?.Value as string;
        Selected = [];
        Visible = [.. items.Where(i => (kind == All || i.IsVideo == (kind == Videos)) && (game is null || i.Game == game))];
    }

    /// <summary>Loads the small pictures over a connection of its own. The tile that was asked for last comes first, because the user looks at it right now.</summary>
    private sealed class PreviewQueue(ConsoleAddress address)
    {
        private const int PictureWidth = 480;
        private readonly Stack<CaptureItem> waiting = [];
        private readonly CancellationTokenSource source = new();
        private bool isRunning;

        public void Add(CaptureItem item)
        {
            waiting.Push(item);
            if (!isRunning) _ = RunAsync(source.Token);
        }

        public void Stop()
        {
            source.Cancel();
            waiting.Clear();
        }

        private async Task RunAsync(CancellationToken token)
        {
            isRunning = true;
            try
            {
                await using var ftp = await ConsoleFtp.ConnectToAnyAsync(address, token);
                while (waiting.TryPop(out var item))
                {
                    var picture = await Task.Run(async () => PictureLoader.Create(await ConsoleCaptures.PreviewAsync(ftp, item.Capture, token), PictureWidth), token);
                    token.ThrowIfCancellationRequested();
                    if (picture is not null) item.Show(picture);
                }
            }
            catch (OperationCanceledException) { }
            catch (Exception ex)
            {
                // The tiles keep their icons. Copying works without the small pictures.
                AppLog.Info($"The small pictures of the captures cannot be loaded: {ex.Message}");
                waiting.Clear();
            }
            finally { isRunning = false; }
        }
    }
}
