using System.Collections.ObjectModel;
using Avalonia.Threading;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Downloads;
using PSMultiTools.Core.Net;
using PSMultiTools.Core.Ps5;
using PSMultiTools.Features.Shared;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps5Network;

/// <summary>Installs packages on a PS5 through etaHEN, from an internet address or from this computer.</summary>
public sealed partial class PkgSenderTool : ToolViewModel
{
    private static string AutomaticAddress => T("Automatic");
    private PkgServer? server;
    private SharedFile? shared;
    private ActivityItem? transfer;

    public PkgSenderTool()
    {
        OwnAddress = new ChoiceField(T("Address of this computer"), [new Choice(AutomaticAddress, null)]);
        FileSections = [new FormSection(null, [File, OwnAddress, Port])];
        AddressSections = [new FormSection(null, [Url])];
    }

    public ConsoleAddressField Address { get; } = ConsoleAddressField.HostOnly(ConsoleId.PS5);

    public ChoiceField Version { get; } = new(T("Installer"), [new Choice(T("Version 2 (port 12800)"), InstallerVersion.V2), new Choice(T("Version 1 (port 9090)"), InstallerVersion.V1)])
    {
        Help = T("Turn it on in the etaHEN toolbox under Services: Direct Package Installer."),
    };

    /// <summary>0: file on this computer, 1: internet address.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsFilePage))]
    public partial int Page { get; set; }

    public bool IsFilePage => Page == 0;

    public FileField File { get; } = new(T("Package"), new FileType(T("Packages"), "*.pkg")) { DialogKey = "ps5.pkg" };

    /// <summary>The address under which the console reaches this computer.</summary>
    public ChoiceField OwnAddress { get; }

    public NumberField Port { get; } = new(T("Port of the web server"), 1024, 65535, PkgServer.DefaultPort) { Help = T("The console downloads the package from a small web server in this program.") };

    public TextField Url { get; } = new(T("Address of the package")) { Placeholder = "https://", Validate = Checks.WebAddress };

    public IReadOnlyList<FormSection> FileSections { get; }

    public IReadOnlyList<FormSection> AddressSections { get; }

    /// <summary>Port of the installer when it is not the usual one of the version. Only tests use it.</summary>
    internal int? InstallerPort { get; set; }

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(ServerLabel), nameof(IsServerStopped))]
    public partial bool IsServerRunning { get; private set; }

    public bool IsServerStopped => !IsServerRunning;

    public string ServerLabel => IsServerRunning ? T("Stop server") : T("Start server");

    [ObservableProperty]
    public partial string ServerState { get; private set; } = T("The web server is stopped.");

    /// <summary>Requests of the console, newest last.</summary>
    public ObservableCollection<string> Requests { get; } = [];

    public bool HasRequests => Requests.Count > 0;

    /// <summary>0 to 100, how much of the file the console has loaded.</summary>
    [ObservableProperty]
    public partial double Loaded { get; private set; }

    public override void OnShown()
    {
        Address.Refresh();
        var addresses = PkgServer.OwnAddresses().Select(a => new Choice($"{a.Address} ({a.Adapter})", a.Address));
        OwnAddress.Reset([new Choice(AutomaticAddress, null, T("The address in the network of the console.")), .. addresses]);
    }

    public override void UseFiles(IReadOnlyList<string> files)
    {
        if (!File.TryDrop(files[0])) return;
        Page = 0;
    }

    [RelayCommand]
    private async Task InstallAsync()
    {
        if (!Address.IsComplete()) return;
        string host = Address.Host.Trim();
        var version = Version.ValueAs<InstallerVersion>();
        if (Page == 1) { await InstallFromAddressAsync(host, version); return; }

        File.Error = File.IsEmpty ? T("Choose a package.") : File.Check();
        Port.Error = Port.Check();
        if (File.Error is not null || Port.Error is not null || !StartServer()) return;
        string path = File.Value;
        string? own = OwnAddress.Selected?.Value as string ?? PkgServer.AddressTowards(host);
        if (own is null) { Result = new ToolResult(T($"There is no network connection to {host}. Choose the address of this computer yourself.")) { IsError = true }; return; }
        SharedFile file;
        try { file = shared = server!.Share(path); }
        catch (UserException ex) { Result = new ToolResult(ex.Message) { IsError = true }; return; }
        var address = server.AddressOf(file, own);
        var item = ListTransfer(file);
        var result = await RunJobAsync(T($"Install {file.Name}"), async operation =>
        {
            operation.Log(T($"{file.Name} is offered at {address}"));
            await DirectInstaller.InstallAsync(host, version, address, operation, InstallerPort);
            return new ToolResult(T("The console is downloading the package now. Keep this program open until it is finished."));
        });
        if (result is not null || file.Progress > 0 || !ReferenceEquals(shared, file)) return;
        // The console does not know about the file, so nothing will be loaded.
        shared = null;
        item.State = ActivityState.Failed;
        ServerState = RunningText;
    }

    [RelayCommand]
    private void ToggleServer()
    {
        if (IsServerRunning) StopServer();
        else if ((Port.Error = Port.Check()) is null) StartServer();
    }

    /// <summary>Adds or removes the permission in the firewall of the system, after a question that says what changes.</summary>
    [RelayCommand]
    private Task AllowInFirewallAsync() => ChangeFirewallAsync(allow: true);

    [RelayCommand]
    private Task RemoveFromFirewallAsync() => ChangeFirewallAsync(allow: false);

    private async Task ChangeFirewallAsync(bool allow)
    {
        int port = Port.Value;
        string text = Sentences(allow ? FirewallRule.Describe(port) : T("The permission will be removed."), T("The system will ask for administrator rights."));
        if (!await AppHost.Dialogs.ConfirmAsync(allow ? T("Allow in the firewall") : T("Remove from the firewall"), text, allow ? T("Allow") : T("Remove"))) return;
        await RunJobAsync(T("Change the firewall"), async operation =>
        {
            await FirewallRule.ApplyAsync(port, allow, operation);
            return new ToolResult(allow ? T("The console can reach this computer now.") : T("The permission was removed."));
        });
    }

    private async Task InstallFromAddressAsync(string host, InstallerVersion version)
    {
        Url.Error = Url.Value.Length == 0 ? T("Enter an address.") : Url.Check();
        if (Url.Error is not null) return;
        var address = new Uri(Url.Value);
        string? problem = null;
        await RunJobAsync(T("Check the address"), async operation =>
        {
            try
            {
                var file = await new FileDownload().ProbeAsync(address, operation.Token);
                operation.Log($"{file.FileName}{(file.Size is { } size ? $", {ByteSize.Format(size)}" : "")}");
            }
            catch (Exception ex) when (ex is UserException or HttpRequestException or IOException or OperationCanceledException)
            {
                operation.ThrowIfCancelled();
                problem = UserException.Describe(ex);
            }
            return null;
        });
        if (Result is { IsWarning: true }) return;
        if (problem is not null && !await AppHost.Dialogs.ConfirmAsync(T("The address does not answer"), T($"{problem} The PS5 can still try to download it."), T("Send anyway"))) return;
        await RunJobAsync(T("Install a package", "name of a running job"), async operation =>
        {
            await DirectInstaller.InstallAsync(host, version, address, operation, InstallerPort);
            return new ToolResult(T("The console is downloading the package now. Its download list shows the progress."));
        }, keepLog: true);
    }

    private bool StartServer()
    {
        if (server is not null)
        {
            if (server.Port == Port.Value) return true;
            StopServer();
        }
        try { server = PkgServer.Start(Port.Value, line => Dispatcher.UIThread.Post(() => AddRequest(line))); }
        catch (UserException ex) { Result = new ToolResult(ex.Message) { IsError = true }; return false; }
        (IsServerRunning, ServerState) = (true, RunningText);
        return true;
    }

    private string RunningText => T($"The web server is running on port {server?.Port}.");

    private void StopServer()
    {
        server?.Dispose();
        (server, shared) = (null, null);
        (IsServerRunning, ServerState, Loaded) = (false, T("The web server is stopped."), 0);
        if (transfer is { IsActive: true } item) item.State = ActivityState.Cancelled;
        transfer = null;
    }

    private void AddRequest(string line)
    {
        Requests.Add($"{DateTime.Now:T}  {line}");
        while (Requests.Count > 300) Requests.RemoveAt(0);
        OnPropertyChanged(nameof(HasRequests));
    }

    /// <summary>The transfer runs as long as the console needs it, also when another page is open, so it is listed as an activity.</summary>
    private ActivityItem ListTransfer(SharedFile file)
    {
        if (transfer is { IsActive: true } running) running.State = ActivityState.Cancelled;
        var item = transfer = new ActivityItem { Title = T($"{file.Name} to the PS5"), Icon = Info.Icon, Detail = T("Web server for the console"), ShowPage = () => AppHost.Navigator.Open(this) };
        AppHost.Activity.Add(item);
        item.Token.Register(() => Dispatcher.UIThread.Post(() => { if (ReferenceEquals(transfer, item)) StopServer(); }));
        _ = WatchAsync(file, item);
        return item;
    }

    /// <summary>Shows the progress until the console has the whole file, another file is offered or the server is stopped.</summary>
    private async Task WatchAsync(SharedFile file, ActivityItem item)
    {
        while (ReferenceEquals(shared, file) && item.IsActive)
        {
            double progress = file.Progress;
            Loaded = item.Percent = progress * 100;
            item.IsIndeterminate = progress == 0;
            item.Status = progress == 0 ? T("Waiting for the console") : T($"{ByteSize.Format((long)(file.Size * progress))} of {ByteSize.Format(file.Size)}");
            if (progress >= 1)
            {
                item.State = ActivityState.Done;
                ServerState = T($"The console has downloaded {file.Name} completely.");
                AppHost.Toasts.Success(T($"The console has downloaded {file.Name}."));
                return;
            }
            ServerState = progress > 0 ? T($"Loaded by the console: {item.Status}") : T($"{file.Name} is offered on port {server?.Port}. The console has not asked for it yet.");
            await Task.Delay(400);
        }
    }
}
