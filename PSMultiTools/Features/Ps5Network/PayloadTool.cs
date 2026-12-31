using System.Collections.ObjectModel;
using System.Net.Sockets;
using System.Text.Json;
using System.Text.Json.Serialization;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Net;
using PSMultiTools.Core.Ps5;
using PSMultiTools.Features.Shared;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps5Network;

/// <summary>What happened with a line of the payload list.</summary>
public enum PayloadState
{
    Waiting,
    Sending,
    Sent,
    Failed,
}

/// <summary>One line of the list: a file, the wait before it and its port.</summary>
public sealed partial class PayloadItem : ObservableObject
{
    public PayloadItem(string path) => Path = path;

    public string Path { get; }

    public string Name => System.IO.Path.GetFileName(Path);

    public string Folder => System.IO.Path.GetDirectoryName(Path) ?? "";

    /// <summary>Seconds to wait before the file is sent, counted from the end of the previous one.</summary>
    [ObservableProperty]
    public partial decimal? Delay { get; set; } = 0;

    /// <summary>Empty: the payload port of the console.</summary>
    [ObservableProperty]
    public partial decimal? Port { get; set; }

    /// <summary>Sends the size in front of the file, as the mast1c0re loader expects it.</summary>
    [ObservableProperty]
    public partial bool UseHeader { get; set; }

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasHint))]
    public partial string? Hint { get; set; }

    public bool HasHint => Hint is not null;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(StateIcon), nameof(IsSent), nameof(IsFailed))]
    public partial PayloadState State { get; set; }

    public bool IsSent => State == PayloadState.Sent;

    public bool IsFailed => State == PayloadState.Failed;

    public string StateIcon => State switch { PayloadState.Sent => "Icon.CircleCheck", PayloadState.Failed => "Icon.CircleExclamationPoint", PayloadState.Sending => "Icon.Send", _ => "Icon.FileCode" };

    partial void OnPortChanged(decimal? value)
    {
        if (value == PayloadFiles.Mast1corePort) UseHeader = true;
    }
}

/// <summary>How the list is kept in the settings.</summary>
internal sealed record SavedPayload(string Path, int Delay, int Port, bool Header);

[JsonSerializable(typeof(List<SavedPayload>))]
internal sealed partial class PayloadJson : JsonSerializerContext;

/// <summary>Sends payloads one after the other to a PS4 or PS5, and PS2 games to the mast1c0re loader.</summary>
public sealed partial class PayloadTool : ToolViewModel
{
    private const string ListKey = "payload.list", ConsoleKey = "payload.console";
    private static readonly FileType Payloads = new(Mark("Payloads"), "*.elf", "*.bin", "*.jar", "*.js", "*.lua");
    private CancellationTokenSource? search;

    public PayloadTool()
    {
        var console = AppHost.Settings.Values.GetValueOrDefault(ConsoleKey) == nameof(ConsoleId.PS4) ? ConsoleId.PS4 : ConsoleId.PS5;
        ConsoleChoice = new ChoiceField(T("Console"), [new Choice("PS4", ConsoleId.PS4), new Choice("PS5", ConsoleId.PS5)], console == ConsoleId.PS4 ? 0 : 1) { AsButtons = true };
        Address = ConsoleAddressField.Payload(console);
        Address.Consoles = ConsoleChoice;
        ConsoleChoice.Changed += c =>
        {
            if (c?.Value is not ConsoleId id) return;
            Address.Console = id;
            AppHost.SettingsStore.Update(s => s.Values[ConsoleKey] = id.ToString());
            OnPropertyChanged(nameof(PortHint));
            foreach (var item in Items) _ = CheckAsync(item);
        };
        Address.PropertyChanged += (_, e) => { if (e.PropertyName == nameof(ConsoleAddressField.Port)) OnPropertyChanged(nameof(PortHint)); };
        var note = new NoteField(T("The console needs the network game loader first: send its ELF file on the Payloads page. Then send the game, and at the end the config file if the game needs one. Both go to port 9045."));
        GameSections = [new FormSection(T("PS2 game for mast1c0re"), [note, Game, Config])];
        Items.CollectionChanged += (_, _) => { OnPropertyChanged(nameof(HasItems)); Save(); };
        Load();
    }

    /// <summary>0: payloads, 1: PS2 game.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsGamePage))]
    public partial int Page { get; set; }

    public bool IsGamePage => Page == 1;

    public ChoiceField ConsoleChoice { get; }

    public ConsoleAddressField Address { get; }

    public ObservableCollection<PayloadItem> Items { get; } = [];

    public bool HasItems => Items.Count > 0;

    /// <summary>Shown in the empty port boxes of the list.</summary>
    public string PortHint => Address.Port;

    /// <summary>Payloads in the download folder, newest first.</summary>
    public ObservableCollection<string> Found { get; } = [];

    [ObservableProperty]
    public partial bool HasFound { get; private set; }

    public IReadOnlyList<FormSection> GameSections { get; }

    public FileField Game { get; } = new(T("PS2 game"), new FileType(T("Disc images"), "*.iso")) { DialogKey = "ps2.iso" };

    public FileField Config { get; } = new(T("Config file"), new FileType(T("PS2 config files"), "*.conf")) { DialogKey = "ps2.conf", Help = T("Optional. It is sent after the game.") };

    [ObservableProperty]
    public partial bool OpenWebsrv { get; set; }

    [ObservableProperty]
    public partial bool OpenLog { get; set; }

    [ObservableProperty]
    public partial bool OpenSelf { get; set; }

    public bool CanOpenSelf => AppHost.Tools.Find("ps5.self") is not null;

    /// <summary>Port of the game loader. Only tests use another one.</summary>
    internal int GamePort { get; set; } = PayloadFiles.Mast1corePort;

    public override void OnShown()
    {
        Address.Refresh();
        _ = SearchAsync();
    }

    public override void OnHidden()
    {
        search?.Cancel();
        Save();
    }

    public override void UseFiles(IReadOnlyList<string> files)
    {
        foreach (string file in files.Where(File.Exists))
        {
            if (Game.TryDrop(file) || Config.TryDrop(file)) { Page = 1; continue; }
            Page = 0;
            Add(file);
        }
    }

    [RelayCommand]
    private async Task AddFilesAsync()
    {
        foreach (string file in await AppHost.Files.OpenFilesAsync(T("Add payloads"), "payloads", Payloads)) Add(file);
    }

    [RelayCommand]
    private void AddFound(string path) => Add(path);

    [RelayCommand]
    private void Remove(PayloadItem item) => Items.Remove(item);

    [RelayCommand]
    private void MoveUp(PayloadItem item) => Move(item, -1);

    [RelayCommand]
    private void MoveDown(PayloadItem item) => Move(item, 1);

    [RelayCommand]
    private async Task SendAsync()
    {
        if (!Address.IsComplete()) return;
        if (Items.Count == 0) { Result = new ToolResult(T("Add a payload first.")) { IsError = true }; return; }
        Save();
        var jobs = Items.Select(i => (Item: i, Delay: (int)(i.Delay ?? 0), Port: (int)(i.Port ?? Address.PortNumber), i.UseHeader)).ToList();
        // All lines are checked first, so the list does not stop half way because of a typing error.
        foreach (var (item, _, port, _) in jobs)
        {
            item.State = PayloadState.Waiting;
            if (!File.Exists(item.Path)) { Result = new ToolResult(T($"{item.Path} does not exist anymore. Remove the line or choose the file again.")) { IsError = true }; return; }
            if (!HostNames.IsValidPort(port)) { Result = new ToolResult(T($"{item.Name}: enter a port from 1 to 65535.")) { IsError = true }; return; }
        }
        string host = Address.Host.Trim();
        var result = await RunJobAsync(T("Send payloads"), async operation =>
        {
            for (int i = 0; i < jobs.Count; i++)
            {
                var (item, delay, port, header) = jobs[i];
                for (int left = delay; left > 0; left--)
                {
                    operation.Begin(T($"{item.Name} will be sent in {left} s"));
                    await Task.Delay(1000, operation.Token);
                }
                item.State = PayloadState.Sending;
                try
                {
                    string answer = await SendFileAsync(host, port, item.Path, header, operation);
                    item.State = PayloadState.Sent;
                    operation.Log(T($"{item.Name} was sent to {host}:{port}."));
                    if (answer.Length > 0) operation.Log(answer);
                }
                catch (Exception ex)
                {
                    item.State = ex is OperationCanceledException ? PayloadState.Waiting : PayloadState.Failed;
                    if (ex is OperationCanceledException || jobs.Count == 1) throw;
                    throw new UserException(Sentences(Titled(item.Name, UserException.Describe(ex)), i + 1 < jobs.Count ? T("The payloads after it were not sent.") : null), ex);
                }
            }
            return new ToolResult(jobs.Count == 1 ? T($"{jobs[0].Item.Name} was sent.") : T(jobs.Count, $"{jobs.Count} payload was sent.", $"{jobs.Count} payloads were sent."));
        });
        if (result is not null) await OpenNextPagesAsync(host);
    }

    /// <summary>Sends one payload. GoldHEN ends its BinLoader after every payload, so the user gets the time to turn it on again.</summary>
    private async Task<string> SendFileAsync(string host, int port, string file, bool withHeader, Operation operation)
    {
        while (true)
        {
            try { return await PayloadSender.SendFileAsync(host, port, file, operation, header: withHeader ? PayloadFiles.Mast1coreHeader(ByteSize.OfFile(file)) : default); }
            catch (UserException ex) when (Address.Console == ConsoleId.PS4 && ex.InnerException is SocketException { SocketErrorCode: SocketError.ConnectionRefused })
            {
                string text = T($"The PS4 refuses the connection for {Path.GetFileName(file)}. GoldHEN turns its BinLoader off after every payload. Turn on \"BinLoader Server\" in the GoldHEN settings, then continue.");
                if (!await AppHost.Dialogs.ConfirmAsync(T("The payload receiver is off"), text, T("Continue"))) throw;
            }
        }
    }

    [RelayCommand]
    private async Task SendGameAsync()
    {
        if (!Address.IsComplete() || !Ready(Game)) return;
        string file = Game.Value;
        string size = ByteSize.Format(ByteSize.OfFile(file)), console = ConsoleInfo.Of(Address.Console).Name;
        if (!await AppHost.Dialogs.ConfirmAsync(T("Send the game"), T($"{Path.GetFileName(file)} ({size}) will be sent to the {console} at {Address.Host}. The network game loader has to be running there."), T("Send"))) return;
        await SendWithHeaderAsync(file, T("The game was sent. Send the config file now if the game needs one."));
    }

    [RelayCommand]
    private async Task SendConfigAsync()
    {
        if (!Address.IsComplete() || !Ready(Config)) return;
        await SendWithHeaderAsync(Config.Value, T("The config file was sent."));
    }

    private static bool Ready(FileField field)
    {
        field.Error = field.IsEmpty ? T("Choose a file.") : field.Check();
        return field.Error is null;
    }

    private Task<ToolResult?> SendWithHeaderAsync(string file, string message)
    {
        string host = Address.Host.Trim();
        return RunJobAsync(T($"Send {Path.GetFileName(file)}"), async operation =>
        {
            string answer = await PayloadSender.SendFileAsync(host, GamePort, file, operation, header: PayloadFiles.Mast1coreHeader(ByteSize.OfFile(file)));
            if (answer.Length > 0) operation.Log(answer);
            return new ToolResult(message);
        });
    }

    private async Task OpenNextPagesAsync(string host)
    {
        if (OpenWebsrv)
        {
            if (await WebsrvPages.OpenAsync(host, "/") is { } problem) AppHost.Toasts.Error(problem);
        }
        // With both options the log is on top and the way back leads to the SELF decrypter.
        if (OpenSelf && CanOpenSelf) AppHost.Navigator.OpenTool("ps5.self");
        if (OpenLog) AppHost.Navigator.OpenTool("ps5.log", tool => (tool as KernelLogTool)?.Connect());
    }

    private void Add(string path)
    {
        if (!PayloadFiles.IsPayload(path)) { AppHost.Toasts.Error(T($"{Path.GetFileName(path)} is not a payload. ELF, BIN, JAR, JS and LUA files can be sent.")); return; }
        int port = PayloadFiles.DefaultPort(path, 0);
        var item = new PayloadItem(path) { Port = port == 0 ? null : port };
        Add(item);
        _ = CheckAsync(item);
    }

    private void Add(PayloadItem item)
    {
        item.PropertyChanged += (_, e) => { if (e.PropertyName is nameof(PayloadItem.Delay) or nameof(PayloadItem.Port) or nameof(PayloadItem.UseHeader)) Save(); };
        Items.Add(item);
    }

    private async Task CheckAsync(PayloadItem item)
    {
        var console = Address.Console;
        try { item.Hint = await Task.Run(() => File.Exists(item.Path) ? PayloadFiles.Warning(item.Path, console) : T("This file does not exist anymore.")); }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { item.Hint = UserException.Describe(ex); }
    }

    private void Move(PayloadItem item, int offset)
    {
        int from = Items.IndexOf(item), to = from + offset;
        if (from >= 0 && to >= 0 && to < Items.Count) Items.Move(from, to);
    }

    /// <summary>Looks for payloads in the download folder. Large folders take a while, so it runs in the background.</summary>
    private async Task SearchAsync()
    {
        search?.Cancel();
        var current = search = new CancellationTokenSource();
        string folder = AppHost.Settings.EffectiveDownloadFolder;
        try
        {
            var files = await Task.Run(() => PayloadFiles.Find(folder, current.Token), current.Token);
            Found.Clear();
            foreach (var file in files.Take(200)) Found.Add(file.FullName);
            HasFound = Found.Count > 0;
        }
        catch (OperationCanceledException) { /* The page was left. */ }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { AppLog.Error($"{folder} could not be searched", ex); }
    }

    private void Load()
    {
        if (AppHost.Settings.Values.GetValueOrDefault(ListKey) is not { Length: > 0 } text) return;
        try
        {
            foreach (var saved in JsonSerializer.Deserialize(text, PayloadJson.Default.ListSavedPayload) ?? [])
            {
                var item = new PayloadItem(saved.Path) { Delay = saved.Delay, Port = saved.Port == 0 ? null : saved.Port, UseHeader = saved.Header };
                Add(item);
                _ = CheckAsync(item);
            }
        }
        catch (JsonException ex) { AppLog.Error("The payload list in the settings could not be read", ex); }
    }

    private void Save()
    {
        string text = JsonSerializer.Serialize([.. Items.Select(i => new SavedPayload(i.Path, (int)(i.Delay ?? 0), (int)(i.Port ?? 0), i.UseHeader))], PayloadJson.Default.ListSavedPayload);
        if (AppHost.Settings.Values.GetValueOrDefault(ListKey) != text) AppHost.SettingsStore.Update(s => s.Values[ListKey] = text);
    }
}
