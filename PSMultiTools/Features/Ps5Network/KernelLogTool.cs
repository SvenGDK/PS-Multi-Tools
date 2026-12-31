using System.Collections.ObjectModel;
using System.Globalization;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using Avalonia;
using Avalonia.Media;
using Avalonia.Threading;
using AvaloniaEdit.Document;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Ps5;
using PSMultiTools.Features.Shared;
using PSMultiTools.Services;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Ps5Network;

/// <summary>A word that is drawn in an own color.</summary>
public sealed partial class LogRule(string word, Color color) : ObservableObject
{
    public string Word => word;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(Brush))]
    public partial Color Color { get; set; } = color;

    public IBrush Brush => new SolidColorBrush(Color);
}

internal sealed record SavedRule(string Word, string Color);

[JsonSerializable(typeof(List<SavedRule>))]
internal sealed partial class LogJson : JsonSerializerContext;

/// <summary>Live view of the kernel log of a PS5 with colored words, filters and saving.</summary>
public sealed partial class KernelLogTool : ToolViewModel
{
    private const string RulesKey = "ps5.log.rules", SizeKey = "ps5.log.size", BackKey = "ps5.log.back", TextKey = "ps5.log.text", PriorityKey = "ps5.log.priority";
    private const int MaxLines = 100_000;
    private static readonly Color[] Palette = [.. new[] { "#F07672", "#E3A740", "#45BF87", "#5FD3C0", "#7AB0FF", "#B69CFF", "#F08BA6", "#D4D04A" }.Select(Color.Parse)];

    private readonly Lock gate = new();
    private readonly List<string> arrived = [];
    private readonly List<string> lines = [];
    private CancellationTokenSource? connection;

    public KernelLogTool()
    {
        var values = AppHost.Settings.Values;
        FontSize = int.TryParse(values.GetValueOrDefault(SizeKey), NumberStyles.None, CultureInfo.InvariantCulture, out int size) && FontSizes.Contains(size) ? size : 12;
        BackColor = Color.TryParse(values.GetValueOrDefault(BackKey), out var back) ? back : null;
        TextColor = Color.TryParse(values.GetValueOrDefault(TextKey), out var text) ? text : null;
        HidePriority = values.GetValueOrDefault(PriorityKey) != "show";
        Document.UndoStack.SizeLimit = 0;
        LoadRules();
    }

    /// <summary>The words that version 16 offered.</summary>
    public static IReadOnlyList<string> KnownWords { get; } =
    [
        "[Amm]", "[AppMgr]", "[AppMgr Trace]", "[AutoMounterWrapper]", "[AvControl]", "[AppDb]", "[BAPM]", "[CRSUI]",
        "[DRIVEAUTH]", "[ERROR]", "[INF]", "[Info]", "[KERNEL]", "[libSceSaveData]", "[MediaEventListener]", "[NoticeScreenSkip]",
        "[NotificationDb]", "[NotifyGameDiscInserted]", "[NpPush]", "[PFAuthClient]", "[PFS]", "[PGraphics]", "[PlayGoCore]", "[PSM]",
        "[PSM/N video_csharp]", "[PPR PFS]", "[ProfileCacheManager]", "[PsvrUpdater]", "[PUBSUB]", "[ResArbitrator]", "[SceCdlgApp]", "[SceHidConfigService]",
        "[SceLncService]", "[SceLncUtil]", "[ScePatchChecker]", "[sceProcessStarter]", "[ScePs4AppCategory]", "[ScePsmUtil]", "[SceRnpsAppMgr]", "[SceShellCore]",
        "[SceShellUI]", "[SceSystemStateMgr]", "[SceWorkaroundCtl]", "[Syscore App]", "[Syscore Umd]", "[TTS Arbitrator]",
    ];

    public static IReadOnlyList<int> FontSizes { get; } = [6, 7, 8, 9, 10, 11, 12, 14, 16, 18, 20];

    public ConsoleAddressField Address { get; } = ConsoleAddressField.Service(ConsoleId.PS5, T("Log port"), "ps5.log.port", KernelLogReader.EtaHenPort);

    /// <summary>The visible lines.</summary>
    public TextDocument Document { get; } = new();

    public ObservableCollection<LogRule> Rules { get; } = [];

    public bool HasRules => Rules.Count > 0;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(ConnectLabel), nameof(IsDisconnected), nameof(IsEmpty))]
    public partial bool IsConnected { get; private set; }

    /// <summary>True while there is nothing to show, so the page can tell what to do.</summary>
    public bool IsEmpty => !IsConnected && lines.Count == 0;

    public bool IsDisconnected => !IsConnected;

    public string ConnectLabel => IsConnected ? T("Disconnect") : T("Connect");

    [ObservableProperty]
    public partial string State { get; private set; } = T("Not connected");

    /// <summary>False keeps the position while new lines arrive.</summary>
    [ObservableProperty]
    public partial bool Follow { get; set; } = true;

    /// <summary>Only lines with one of these words are shown. Several words are separated by commas.</summary>
    [ObservableProperty]
    public partial string ShowOnly { get; set; } = "";

    [ObservableProperty]
    public partial string Hide { get; set; } = "";

    [ObservableProperty]
    public partial bool HidePriority { get; set; } = true;

    [ObservableProperty]
    public partial int FontSize { get; set; }

    /// <summary>Null: the colors of the theme.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasOwnColors), nameof(PickedBackColor))]
    public partial Color? BackColor { get; private set; }

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasOwnColors), nameof(PickedTextColor))]
    public partial Color? TextColor { get; private set; }

    public bool HasOwnColors => BackColor is not null || TextColor is not null;

    public Color PickedBackColor { get => BackColor ?? ThemeColor("Bg.Sunken"); set { if (value == PickedBackColor) return; BackColor = value; Store(BackKey, value.ToString()); } }

    public Color PickedTextColor { get => TextColor ?? ThemeColor("Fg.Dim"); set { if (value == PickedTextColor) return; TextColor = value; Store(TextKey, value.ToString()); } }

    [ObservableProperty]
    public partial string NewWord { get; set; } = "";

    [ObservableProperty]
    public partial Color NewColor { get; set; } = Palette[0];

    public string CountText => Document.LineCount - 1 is var shown && shown == lines.Count ? T(lines.Count, $"{lines.Count} line", $"{lines.Count} lines") : T(lines.Count, $"{shown} of {lines.Count} line", $"{shown} of {lines.Count} lines");

    /// <summary>Raised on the window thread after lines were added, so the view can follow.</summary>
    public event Action? Appended;

    /// <summary>Raised when words or colors changed.</summary>
    public event Action? AppearanceChanged;

    public override void OnShown()
    {
        Address.Refresh();
        // The theme can have changed since the last visit.
        OnPropertyChanged(nameof(PickedBackColor));
        OnPropertyChanged(nameof(PickedTextColor));
    }

    /// <summary>Connects when no connection is open, for example after a payload was sent.</summary>
    public void Connect()
    {
        if (IsConnected) return;
        // The page is not shown yet, and the address can have changed since the last visit.
        Address.Refresh();
        ToggleCommand.Execute(null);
    }

    [RelayCommand(AllowConcurrentExecutions = true)]
    private async Task ToggleAsync()
    {
        if (connection is { } open) { await open.CancelAsync(); return; }
        if (!Address.IsComplete()) return;
        string host = Address.Host.Trim();
        int port = Address.PortNumber;
        var current = connection = new CancellationTokenSource();
        IsConnected = true;
        State = T($"Connecting to {host}:{port}");
        Result = null;
        _ = ShowLinesAsync(current.Token);
        try
        {
            void OnConnected() => Dispatcher.UIThread.Post(() => State = T($"Connected to {host}:{port}"));
            void OnLines(IReadOnlyList<string> fresh) { lock (gate) arrived.AddRange(fresh); }
            await Task.Run(() => KernelLogReader.ReadAsync(host, port, OnConnected, OnLines, current.Token));
            State = T("The console closed the connection");
        }
        catch (OperationCanceledException) { State = T("Disconnected"); }
        catch (Exception ex)
        {
            State = T("Not connected");
            ShowError(ex);
        }
        finally
        {
            connection = null;
            await current.CancelAsync();
            current.Dispose();
            Flush();
            IsConnected = false;
        }
    }

    [RelayCommand]
    private void ClearLines()
    {
        lock (gate) arrived.Clear();
        lines.Clear();
        Document.Text = "";
        OnPropertyChanged(nameof(CountText));
        OnPropertyChanged(nameof(IsEmpty));
    }

    [RelayCommand]
    private async Task SaveAsync()
    {
        if (lines.Count == 0) { AppHost.Toasts.Info(T("There are no lines to save.")); return; }
        string name = $"PS5 log {DateTime.Now.ToString("yyyy-MM-dd HH-mm", CultureInfo.InvariantCulture)}.txt";
        if (await AppHost.Files.SaveFileAsync(T("Save the log"), "ps5.log", name, new FileType(T("Text files"), "*.txt"), new FileType(T("Log files"), "*.log")) is not { } path) return;
        string text = Document.Text;
        try
        {
            await Task.Run(() => OutputFile.WriteAllText(path, text.ReplaceLineEndings()));
            AppHost.Toasts.Success(T("The visible lines were saved."), new ToastAction(T("Open folder"), () => SystemOpen.Reveal(path)));
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { AppHost.Toasts.Error(T($"The log could not be saved. {UserException.Describe(ex)}")); }
    }

    [RelayCommand]
    private async Task CopyAllAsync()
    {
        if (Document.TextLength > 0 && await SystemClipboard.SetTextAsync(Document.Text)) AppHost.Toasts.Info(T("The visible lines were copied."));
    }

    [RelayCommand]
    private void AddRule()
    {
        string word = NewWord.Trim();
        if (word.Length == 0) return;
        if (Rules.FirstOrDefault(r => r.Word == word) is { } known) known.Color = NewColor;
        else Rules.Add(new LogRule(word, NewColor));
        NewWord = "";
        NewColor = Palette[Rules.Count % Palette.Length];
        SaveRules();
    }

    [RelayCommand]
    private void RemoveRule(LogRule rule)
    {
        Rules.Remove(rule);
        SaveRules();
    }

    [RelayCommand]
    private void ClearRules()
    {
        Rules.Clear();
        NewColor = Palette[0];
        SaveRules();
    }

    [RelayCommand]
    private void ResetColors()
    {
        (BackColor, TextColor) = (null, null);
        Store(BackKey, null);
        Store(TextKey, null);
        AppearanceChanged?.Invoke();
    }

    partial void OnShowOnlyChanged(string value) => Rebuild();

    partial void OnHideChanged(string value) => Rebuild();

    partial void OnHidePriorityChanged(bool value)
    {
        Store(PriorityKey, value ? null : "show");
        Rebuild();
    }

    partial void OnFontSizeChanged(int value)
    {
        Store(SizeKey, value.ToString(CultureInfo.InvariantCulture));
        AppearanceChanged?.Invoke();
    }

    partial void OnBackColorChanged(Color? value) => AppearanceChanged?.Invoke();

    partial void OnTextColorChanged(Color? value) => AppearanceChanged?.Invoke();

    /// <summary>Takes over new lines a few times in a second, so a fast log does not slow down the window.</summary>
    private async Task ShowLinesAsync(CancellationToken token)
    {
        using var timer = new PeriodicTimer(TimeSpan.FromMilliseconds(120));
        try { while (await timer.WaitForNextTickAsync(token)) Flush(); }
        catch (OperationCanceledException) { /* Disconnected. */ }
    }

    /// <summary>Takes over the lines that arrived since the last call.</summary>
    internal void Flush()
    {
        List<string> fresh;
        lock (gate)
        {
            if (arrived.Count == 0) return;
            fresh = [.. arrived];
            arrived.Clear();
        }
        lines.AddRange(fresh);
        if (lines.Count > MaxLines)
        {
            lines.RemoveRange(0, lines.Count - (MaxLines / 2));
            Rebuild();
        }
        else Append(fresh);
        OnPropertyChanged(nameof(CountText));
        OnPropertyChanged(nameof(IsEmpty));
        Appended?.Invoke();
    }

    /// <summary>For tests and for the first connection: adds lines as if the console had sent them.</summary>
    internal void Receive(params string[] text)
    {
        lock (gate) arrived.AddRange(text);
        Flush();
    }

    private void Append(IEnumerable<string> fresh)
    {
        string[] wanted = Words(ShowOnly), unwanted = Words(Hide);
        var text = new StringBuilder();
        foreach (string line in fresh)
        {
            // The filters look at the text on the page.
            string shown = HidePriority ? KernelLogReader.WithoutPriority(line) : line;
            if ((wanted.Length > 0 && !Contains(shown, wanted)) || Contains(shown, unwanted)) continue;
            text.Append(shown).Append('\n');
        }
        if (text.Length == 0) return;
        Document.Insert(Document.TextLength, text.ToString());
    }

    private void Rebuild()
    {
        Document.BeginUpdate();
        Document.Text = "";
        Append(lines);
        Document.EndUpdate();
        OnPropertyChanged(nameof(CountText));
        Appended?.Invoke();
    }

    /// <summary>Arabic, Persian, Chinese and Japanese keyboards have their own commas.</summary>
    private static string[] Words(string text) => text.Split([',', '،', '、', '，'], StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);

    private static bool Contains(string line, string[] words) => Array.Exists(words, w => line.Contains(w, StringComparison.OrdinalIgnoreCase));

    private void LoadRules()
    {
        if (AppHost.Settings.Values.GetValueOrDefault(RulesKey) is not { Length: > 0 } text) return;
        try
        {
            foreach (var saved in JsonSerializer.Deserialize(text, LogJson.Default.ListSavedRule) ?? [])
                if (Color.TryParse(saved.Color, out var color)) Rules.Add(new LogRule(saved.Word, color));
            NewColor = Palette[Rules.Count % Palette.Length];
        }
        catch (JsonException ex) { AppLog.Error("The words of the kernel log could not be read", ex); }
    }

    private void SaveRules()
    {
        Store(RulesKey, JsonSerializer.Serialize([.. Rules.Select(r => new SavedRule(r.Word, r.Color.ToString()))], LogJson.Default.ListSavedRule));
        OnPropertyChanged(nameof(HasRules));
        AppearanceChanged?.Invoke();
    }

    private static Color ThemeColor(string key)
        => Application.Current is { } app && app.TryGetResource(key, app.ActualThemeVariant, out object? found) && found is ISolidColorBrush brush ? brush.Color : Colors.Gray;

    private static void Store(string key, string? value)
    {
        if (AppHost.Settings.Values.GetValueOrDefault(key) == value) return;
        AppHost.SettingsStore.Update(s => { if (value is null) s.Values.Remove(key); else s.Values[key] = value; });
    }
}
