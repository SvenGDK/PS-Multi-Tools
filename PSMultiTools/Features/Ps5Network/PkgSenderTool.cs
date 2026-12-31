using System.Collections.ObjectModel;
using System.ComponentModel;
using System.Globalization;
using Avalonia.Media.Imaging;
using Avalonia.Threading;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Install;
using PSMultiTools.Core.Net;
using PSMultiTools.Core.Ps5;
using PSMultiTools.Features.Packages;
using PSMultiTools.Features.Shared;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps5Network;

/// <summary>One line of the package list.</summary>
public sealed partial class SendLine(SendItem item) : ObservableObject
{
    public SendItem Item => item;

    public string Title => item.Content.Title;

    public string FileName => item.Content.FileName;

    public Bitmap? Icon { get; } = PictureLoader.Create(item.Content.Icon, 96);

    public bool HasIcon => Icon is not null;

    /// <summary>Kind and size, or how far the console is.</summary>
    public string Details
    {
        get
        {
            var p = item.Progress;
            string size = p.Total > 0 ? ByteSize.Format(p.Total) : "";
            string amount = p.Total > 0 ? T($"{ByteSize.Format(p.Loaded)} of {ByteSize.Format(p.Total)}") : "";
            return p.State switch
            {
                SendState.Asking => T("Asking the console to install the package"),
                SendState.Loading => ListOf([amount, p.Speed > 10_000 ? ByteSize.FormatSpeed(p.Speed) : null, p.TimeLeft is { } left ? T($"{ByteSize.FormatTime(left)} left") : null]),
                SendState.Paused => ListOf([T("Paused"), amount]),
                SendState.Done => ListOf([T("Sent"), size]),
                SendState.Failed => T("Failed"),
                SendState.Cancelled => T("Canceled"),
                _ => ListOf([item.Content.KindText, size]),
            };
        }
    }

    /// <summary>Reason of a failure or a hint.</summary>
    public string Message => item.Progress.Message;

    public bool HasMessage => Message.Length > 0;

    public bool IsWaiting => item.Progress.State == SendState.Waiting;

    public bool IsActive => item.Progress.IsActive;

    public bool IsDone => item.Progress.State == SendState.Done;

    public bool IsFailed => item.Progress.State == SendState.Failed;

    public bool CanRetry => item.Progress.State is SendState.Failed or SendState.Cancelled;

    public bool CanPause => item.CanPause && item.Progress.State == SendState.Loading;

    public bool CanResume => item.Progress.State == SendState.Paused;

    public bool CanRemove => !IsDone;

    public string RemoveLabel => IsActive ? T("Cancel") : T("Remove from the list");

    /// <summary>0 to 100.</summary>
    public double Percent => (item.Progress.Fraction ?? 0) * 100;

    public bool IsIndeterminate => item.Progress.State == SendState.Asking || (IsActive && item.Progress.Loaded == 0);

    /// <summary>Reads the progress again.</summary>
    public void Refresh() => OnPropertyChanged(string.Empty);
}

/// <summary>Installs packages on a PS4 or PS5. The console loads them from a web server in this program, or from the internet by itself.</summary>
public sealed partial class PkgSenderTool : ToolViewModel
{
    private const string ConsoleKey = "sender.console", PortKey = "sender.port", RelayKey = "sender.relay";
    private static readonly FileType Packages = new(Mark("Packages"), "*.pkg");
    private readonly PackageQueue queue;
    private readonly Queue<Func<Task<SendPackage>>> unread = [];
    private readonly DispatcherTimer timer;
    private volatile bool hasNews;

    public PkgSenderTool()
    {
        var console = AppHost.Settings.Values.GetValueOrDefault(ConsoleKey) == nameof(ConsoleId.PS4) ? ConsoleId.PS4 : ConsoleId.PS5;
        ConsoleChoice = new ChoiceField(T("Console"), [new Choice("PS4", ConsoleId.PS4), new Choice("PS5", ConsoleId.PS5)], console == ConsoleId.PS4 ? 0 : 1) { AsButtons = true };
        Address = ConsoleAddressField.HostOnly(console);
        Address.Consoles = ConsoleChoice;
        Installer = new ChoiceField(T("Installer"), InstallersOf(console));
        OwnAddress = new ChoiceField(T("Address of this computer"), [new Choice(T("Automatic"), null)]);
        Port = new NumberField(T("Port of the web server"), 1024, 65534, int.TryParse(AppHost.Settings.Values.GetValueOrDefault(PortKey), NumberStyles.None, CultureInfo.InvariantCulture, out int port) ? port : PkgServer.DefaultPort)
        {
            Help = T("The console downloads the package from a small web server in this program."),
        };
        Relay = new CheckField(T("Download packages from the internet through this device"), AppHost.Settings.Values.GetValueOrDefault(RelayKey) == "true")
        {
            Help = T("For consoles without access to the internet. It applies to addresses that you add from now on."),
        };
        Relay.Changed += value => AppHost.SettingsStore.Update(s => s.Values[RelayKey] = value ? "true" : "false");
        ConsoleChoice.Changed += c =>
        {
            if (c?.Value is not ConsoleId id) return;
            Address.Console = id;
            AppHost.SettingsStore.Update(s => s.Values[ConsoleKey] = id.ToString());
            Installer.Reset(InstallersOf(id));
            OnPropertyChanged(nameof(IsPs5));
            State = null;
        };
        Address.Changed += () => State = null;
        Installer.Changed += _ => State = null;
        Options = [new FormSection(null, [OwnAddress, Port, Relay])];

        queue = new PackageQueue(Log.Add);
        queue.Changed += () => Dispatcher.UIThread.Post(ShowItems);
        // The progress changes several times per second and from worker threads.
        timer = new DispatcherTimer(TimeSpan.FromMilliseconds(250), DispatcherPriority.Background, (_, _) => RefreshLines());
    }

    public ChoiceField ConsoleChoice { get; }

    public ConsoleAddressField Address { get; }

    /// <summary>The value null means that the program finds out what the console offers.</summary>
    public ChoiceField Installer { get; }

    /// <summary>The address under which the console reaches this computer.</summary>
    public ChoiceField OwnAddress { get; }

    public NumberField Port { get; }

    public CheckField Relay { get; }

    public IReadOnlyList<FormSection> Options { get; }

    public ObservableCollection<SendLine> Lines { get; } = [];

    public bool HasLines => Lines.Count > 0;

    public bool HasFinished => Lines.Any(l => !l.IsActive && !l.IsWaiting);

    public bool CanSend => IsIdle && !IsReading && Lines.Any(l => l.IsWaiting);

    public bool CanSort => Lines.Count(l => l.IsWaiting) > 1;

    public string SendLabel
    {
        get
        {
            var waiting = Lines.Where(l => l.IsWaiting).ToList();
            return waiting.Count == 0 ? T("Send") : T(waiting.Count, $"Send {waiting.Count} package ({ByteSize.Format(waiting.Sum(l => l.Item.Content.Size))})", $"Send {waiting.Count} packages ({ByteSize.Format(waiting.Sum(l => l.Item.Content.Size))})");
        }
    }

    public bool IsPs5 => Console == ConsoleId.PS5;

    /// <summary>True while packages are opened.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(CanSend))]
    public partial bool IsReading { get; private set; }

    [ObservableProperty]
    public partial bool ShowsOptions { get; set; }

    /// <summary>What the last test has found, or null.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasState))]
    public partial string? State { get; private set; }

    [ObservableProperty]
    public partial bool IsReady { get; private set; }

    public bool HasState => State is not null;

    /// <summary>Installer of a mock console. Only tests set it.</summary>
    internal FoundInstaller? FixedInstaller { get; set; }

    private ConsoleId Console => ConsoleChoice.ValueAs<ConsoleId>();

    private InstallerKind? Kind => Installer.Selected?.Value as InstallerKind?;

    public override void OnShown()
    {
        Address.Refresh();
        OwnAddress.Reset([new Choice(T("Automatic"), null, T("The address in the network of the console.")), .. LocalNetwork.All().Select(n => new Choice($"{n.Address} ({n.Adapter})", n.Address.ToString()))]);
    }

    public override void UseFiles(IReadOnlyList<string> files)
    {
        var paths = files.SelectMany(f => Directory.Exists(f) ? FolderTree.Paths(f).Where(p => FileNames.HasExtension(p, ".pkg")).Order(StringComparer.OrdinalIgnoreCase).AsEnumerable() : [f]);
        _ = AddAsync([.. paths.Select(p => (Func<Task<SendPackage>>)(() => Task.Run(() => PackageReader.FromFile(p))))]);
    }

    protected override void OnPropertyChanged(PropertyChangedEventArgs e)
    {
        base.OnPropertyChanged(e);
        if (e.PropertyName == nameof(IsBusy)) OnPropertyChanged(nameof(CanSend));
    }

    private static IEnumerable<Choice> InstallersOf(ConsoleId console) =>
    [
        new Choice(T("Automatic"), null, console == ConsoleId.PS4 ? T("Remote Package Installer when it is open, otherwise GoldHEN") : T("The first installer that answers on the PS5")),
        .. Installers.Of(console).Select(k => new Choice(k.Label, k, k.Help)),
    ];

    [RelayCommand]
    private async Task AddFilesAsync()
    {
        var files = await AppHost.Files.OpenFilesAsync(T("Add files"), "sender.files", Packages, FileType.Any);
        if (files.Count > 0) UseFiles(files);
    }

    [RelayCommand]
    private async Task AddAddressAsync()
    {
        string? text = await AppHost.Dialogs.AskTextAsync(T("Add a web address"), T("The console loads the package from this address."), confirm: T("Add"), placeholder: "https://", validate: t => t.Length == 0 ? T("Enter an address.") : Checks.WebAddress(t));
        if (text is null) return;
        var address = new Uri(text);
        bool isRelayed = Relay.IsChecked;
        await AddAsync([async () =>
        {
            try { return await PackageReader.FromAddressAsync(address, isRelayed, CancellationToken.None); }
            catch (Exception ex) when (!isRelayed && ex is HttpRequestException or IOException or TimeoutException or OperationCanceledException or UserException { InnerException: not null })
            {
                string problem = Sentences(UserException.Describe(ex), T("The console can still try to download the package."));
                if (await AppHost.Dialogs.ConfirmAsync(T("The address does not answer"), problem, T("Send anyway"))) return PackageReader.Unknown(address);
                throw new OperationCanceledException();
            }
        }]);
    }

    /// <summary>Opens packages one after the other and puts them in the list. One message lists the ones that cannot be read.</summary>
    private async Task AddAsync(IReadOnlyList<Func<Task<SendPackage>>> readers)
    {
        foreach (var reader in readers) unread.Enqueue(reader);
        // The call that is reading takes the new ones, too.
        if (IsReading) return;
        IsReading = true;
        var packages = new List<SendPackage>();
        var errors = new List<string>();
        try
        {
            while (unread.TryDequeue(out var read))
            {
                try { packages.Add(await read()); }
                catch (OperationCanceledException) { /* The user has said no. */ }
                catch (Exception ex) { AppLog.Error("A package could not be added", ex); errors.Add(UserException.Describe(ex)); }
            }
        }
        finally { IsReading = false; }
        queue.Add(packages);
        // A PS4 cannot install packages of the PS5, but the other way round works.
        if (IsIdle && Console == ConsoleId.PS4 && packages.Any(p => p.IsForPs5)) ConsoleChoice.Select(ConsoleId.PS5);
        if (IsIdle) Result = errors.Count > 0 ? new ToolResult(string.Join('\n', errors.Distinct())) { IsError = true } : null;
        else foreach (string error in errors) AppHost.Toasts.Error(error);
    }

    /// <summary>Asks the console what it offers, without sending anything.</summary>
    [RelayCommand]
    private async Task CheckAsync()
    {
        if (!Address.IsComplete() || IsBusy) return;
        State = null;
        if (await FindAsync() is not { } found) return;
        string host = Address.Host.Trim();
        var match = found.Where(f => Kind is null || f.Kind == Kind).Select(f => f.Kind.Label).ToList();
        if (match.Count == 0 && await CanStartReceiverAsync(host) && await StartReceiverAsync(host, ask: true) is { } started) match.Add(started.Kind.Label);
        if (match.Count > 0) (IsReady, State) = (true, T($"Ready: {ListOf(match)}"));
        else (IsReady, State) = (false, !IsPs5 && Kind is null or InstallerKind.GoldHen
            ? Sentences(Kind is null ? T("The Remote Package Installer does not answer.") : null, T("A test of GoldHEN is not possible, because it turns its BinLoader off after every connection."), InstallerKind.GoldHen.Help) : Advice());
    }

    private async Task<IReadOnlyList<FoundInstaller>?> FindAsync()
    {
        string host = Address.Host.Trim();
        var console = Console;
        IReadOnlyList<FoundInstaller>? found = null;
        await RunJobAsync(T("Searching for an installer"), async operation =>
        {
            found = await InstallerFinder.FindAsync(host, console, operation.Token);
            return null;
        });
        return found;
    }

    /// <summary>What the user has to do when nothing answers.</summary>
    private string Advice() => Kind is { } kind ? Sentences(T($"{kind.Label} does not answer."), kind.Help)
        : IsPs5 ? Sentences(T("No installer answers on the PS5."), InstallerKind.EtaHen2.Help) : Sentences(T("No installer answers on the PS4."), InstallerKind.RemoteInstaller.Help);

    [RelayCommand]
    private async Task SendAsync()
    {
        if (!CanSend || !Address.IsComplete()) return;
        if ((Port.Error = Port.Check()) is not null) { ShowsOptions = true; return; }
        AppHost.SettingsStore.Update(s => s.Values[PortKey] = Port.Value.ToString(CultureInfo.InvariantCulture));
        string host = Address.Host.Trim();
        string? own = OwnAddress.Selected?.Value as string ?? LocalNetwork.AddressTowards(host);
        if (own is null) { Result = new ToolResult(T($"There is no network connection to {host}. Choose the address of this computer yourself.")) { IsError = true }; ShowsOptions = true; return; }
        if ((FixedInstaller ?? await ChooseInstallerAsync(host)) is not { } installer) return;
        State = null;
        int port = Port.Value;
        var waiting = queue.Items.Where(i => i.Progress.State == SendState.Waiting).ToList();
        if (waiting.Count == 0) return;
        await RunJobAsync(waiting.Count == 1 ? T($"Sending {waiting[0].Content.Title}") : T("Sending packages"), async operation =>
        {
            operation.Log(installer.Kind.Label);
            return Summary(await queue.RunAsync(host, installer, own, port, operation));
        });
        RefreshLines(force: true);
    }

    private static ToolResult Summary(IReadOnlyCollection<SendItem> items)
    {
        int done = items.Count(i => i.Progress.State == SendState.Done), failed = items.Count(i => i.Progress.State == SendState.Failed);
        string text = T(done, $"The console has received {done} package. Its notifications show the end of the installation.", $"The console has received {done} packages. Its notifications show the end of each installation.");
        string problem = T(failed, $"{failed} package failed.", $"{failed} packages failed.");
        return failed > 0 ? new ToolResult(done > 0 ? Sentences(text, problem) : problem) { IsWarning = done > 0, IsError = done == 0 }
            : done > 0 ? new ToolResult(text) : new ToolResult(T("Canceled")) { IsWarning = true };
    }

    /// <summary>The installer for this transfer. Null when there is none, then the page says what to do.</summary>
    private async Task<FoundInstaller?> ChooseInstallerAsync(string host)
    {
        // The Remote Package Installer can use two ports, and the program can start the receiver itself. All others are tried directly, so an installer that does not answer to a test still gets its chance.
        if (Kind is { } kind and not (InstallerKind.RemoteInstaller or InstallerKind.Receiver)) return new FoundInstaller(kind);
        if (await FindAsync() is not { } found) return null;
        if (found.FirstOrDefault(f => Kind is null || f.Kind == Kind) is { } match) return match;
        if (Kind is null && !IsPs5) return new FoundInstaller(InstallerKind.GoldHen);
        if (await CanStartReceiverAsync(host)) return await StartReceiverAsync(host, ask: true);
        Result = new ToolResult(Advice()) { IsError = true };
        return null;
    }

    /// <summary>The PS5 runs an ELF loader and the user has not chosen another installer.</summary>
    private async Task<bool> CanStartReceiverAsync(string host) =>
        IsPs5 && Kind is null or InstallerKind.Receiver && await ReceiverStarter.CanStartAsync(host, CancellationToken.None);

    [RelayCommand]
    private async Task StartReceiverAsync()
    {
        if (!Address.IsComplete() || IsBusy || await StartReceiverAsync(Address.Host.Trim(), ask: false) is null) return;
        (IsReady, State) = (true, T($"Ready: {InstallerKind.Receiver.Label}"));
    }

    /// <summary>A PS5 can run an ELF loader without an installer. The program brings one along.</summary>
    private async Task<FoundInstaller?> StartReceiverAsync(string host, bool ask)
    {
        if (ask && !await AppHost.Dialogs.ConfirmAsync(T("Start the receiver?"),
            T("No installer answers on the PS5, but its ELF loader does. PS Multi Tools can start the receiver of the project pkg-sender there. It runs until you restart the PS5."), T("Start"))) return null;
        FoundInstaller? receiver = null;
        await RunJobAsync(T("Starting the receiver on the PS5"), async operation =>
        {
            receiver = await ReceiverStarter.StartAsync(host, operation);
            return null;
        });
        return receiver;
    }

    [RelayCommand]
    private void Remove(SendLine line) => queue.Remove(line.Item);

    [RelayCommand]
    private async Task RetryAsync(SendLine line)
    {
        PackageQueue.Retry(line.Item);
        RefreshLines(force: true);
        if (!IsBusy) await SendAsync();
    }

    [RelayCommand]
    private void MoveUp(SendLine line) => queue.Move(line.Item, down: false);

    [RelayCommand]
    private void MoveDown(SendLine line) => queue.Move(line.Item, down: true);

    [RelayCommand]
    private void ClearFinished() => queue.ClearFinished();

    [RelayCommand]
    private async Task PauseAsync(SendLine line)
    {
        try
        {
            if (line.CanResume) await PackageQueue.ResumeAsync(line.Item, Operation.None);
            else await PackageQueue.PauseAsync(line.Item, Operation.None);
        }
        catch (UserException ex) { AppHost.Toasts.Error(ex.Message); }
    }

    /// <summary>Adds or removes the permission in the firewall of the system, after a question that says what changes.</summary>
    [RelayCommand]
    private Task AllowInFirewallAsync() => ChangeFirewallAsync(allow: true);

    [RelayCommand]
    private Task RemoveFromFirewallAsync() => ChangeFirewallAsync(allow: false);

    private async Task ChangeFirewallAsync(bool allow)
    {
        int port = Port.Value, second = PackageQueue.SecondPort(port);
        string text = Sentences(allow ? FirewallRule.Describe(port, second) : T("The permission will be removed."), T("The system will ask for administrator rights."));
        if (!await AppHost.Dialogs.ConfirmAsync(allow ? T("Allow in the firewall") : T("Remove from the firewall"), text, allow ? T("Allow") : T("Remove"))) return;
        await RunJobAsync(T("Change the firewall"), async operation =>
        {
            await FirewallRule.ApplyAsync(port, second, allow, operation);
            return new ToolResult(allow ? T("The console can reach this computer now.") : T("The permission was removed."));
        });
    }

    /// <summary>Shows the packages of the queue. Lines that stay keep their pictures.</summary>
    private void ShowItems()
    {
        var items = queue.Items;
        for (int i = Lines.Count - 1; i >= 0; i--)
        {
            if (items.Contains(Lines[i].Item)) continue;
            Lines[i].Item.Changed -= OnItemChanged;
            Lines.RemoveAt(i);
        }
        for (int i = 0; i < items.Count; i++)
        {
            int at = Lines.IndexOf(Lines.FirstOrDefault(l => l.Item == items[i])!);
            if (at < 0)
            {
                items[i].Changed += OnItemChanged;
                Lines.Insert(i, new SendLine(items[i]));
            }
            else if (at != i) Lines.Move(at, i);
        }
        RefreshLines(force: true);
    }

    private void OnItemChanged()
    {
        hasNews = true;
        if (!timer.IsEnabled) Dispatcher.UIThread.Post(timer.Start);
    }

    private void RefreshLines(bool force = false)
    {
        if (!hasNews && !force) { if (IsIdle) timer.Stop(); return; }
        hasNews = false;
        foreach (var line in Lines) line.Refresh();
        foreach (string name in new[] { nameof(HasLines), nameof(HasFinished), nameof(CanSend), nameof(CanSort), nameof(SendLabel) }) OnPropertyChanged(name);
    }
}
