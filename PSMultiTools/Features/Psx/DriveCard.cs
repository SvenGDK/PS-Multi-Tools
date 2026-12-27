using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Net;
using PSMultiTools.Core.Psx.Drives;
using PSMultiTools.Services;

namespace PSMultiTools.Features.Psx;

/// <summary>The card with the connected drive. All pages of the PSX show the same one.</summary>
public sealed partial class DriveCard : ObservableObject
{
    private const string AddressKey = "psx.address";
    private CancellationTokenSource? cancellation;
    private bool hasReadDrivers;

    public static DriveCard Shared { get; } = new();

    private DriveCard()
    {
        Address = AppHost.Settings.Values.GetValueOrDefault(AddressKey) ?? "";
        // All texts depend on the state of the session.
        Session.PropertyChanged += (_, _) => { OnPropertyChanged(string.Empty); DisconnectCommand.NotifyCanExecuteChanged(); RefreshCommand.NotifyCanExecuteChanged(); ConnectCommand.NotifyCanExecuteChanged(); FindCommand.NotifyCanExecuteChanged(); UseConnectionCommand.NotifyCanExecuteChanged(); };
    }

    public PsxSession Session => PsxSession.Current;

    /// <summary>IP address of the console.</summary>
    [ObservableProperty]
    public partial string Address { get; set; }

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasProblem))]
    public partial string? Problem { get; private set; }

    public bool HasProblem => Problem is not null;

    [ObservableProperty]
    public partial string Status { get; private set; } = "";

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsDisconnected))]
    [NotifyCanExecuteChangedFor(nameof(DisconnectCommand), nameof(RefreshCommand), nameof(ConnectCommand), nameof(FindCommand), nameof(UseConnectionCommand))]
    public partial bool IsWorking { get; private set; }

    /// <summary>The fields for a new connection are shown.</summary>
    public bool IsDisconnected => !Session.IsConnected;

    /// <summary>A network connection exists, but its drive is not in use.</summary>
    public bool HasLooseConnection => IsDisconnected && Session.Network.Mapping is not null;

    public string LooseConnection => Session.Network.Mapping is { Host.Length: > 0 } mapping ? T($"There is a connection to {mapping.Host}.") : T("There is a network connection.");

    public string Model => Session.Drive?.Device is { } device ? device.Model.Length > 0 ? device.Model : T("Unknown model") : "";

    public string Details => Session.Drive?.Device is not { } device ? "" : ListOf(
    [
        ByteSize.Format(device.Size), device.Name,
        Session.Network.Mapping is { } mapping && mapping.DevicePath == device.Path && mapping.Host.Length > 0 ? T($"network, {mapping.Host}") : device.ConnectionText,
    ]);

    public double UsedPercent => Session.Table is { TotalSize: > 0 } table ? 100.0 * table.UsedSize / table.TotalSize : 0;

    public string Space => Session.Table is { } table ? T($"{ByteSize.Format(table.UsedSize)} used, {ByteSize.Format(table.FreeSize)} free of {ByteSize.Format(table.TotalSize)}") : "";

    public string? Job => Session.Job is { } job && !IsWorking ? T($"In use: {job}") : null;

    public bool HasOpened => Session.Opened is not null;

    public string Opened => Session.Opened is { } open ? T($"{open.Partition} is open at {open.Target}. The drive is locked for other functions until you close it.") : "";

    // --- Drivers ---

    /// <summary>macOS and FreeBSD have no driver for network block devices.</summary>
    public bool HasNetwork => !OperatingSystem.IsMacOS() && !FreeBsd.IsHost;

    public string NetworkDriver => Session.Network is var state && !state.HasClient ? OperatingSystem.IsWindows() ? T("wnbd-client is missing") : T("nbd-client is missing") : state.HasDriver ? state.DriverVersion : T("not installed");

    public bool IsNetworkDriverReady => Session.Network is { HasClient: true, HasDriver: true };

    public bool CanInstallNetworkDriver => !IsNetworkDriverReady && Session.Network.HasClient && (!OperatingSystem.IsWindows() || File.Exists(WindowsNetworkDrive.DriverFile));

    /// <summary>Linux has the driver already and only loads it.</summary>
    public string InstallLabel => OperatingSystem.IsWindows() ? T("Install") : T("Load");

    public bool HasDokan => OperatingSystem.IsWindows();

    public string DokanDriver => Session.Dokan is { IsInstalled: true } state ? T($"library {state.Library}, driver {state.Driver}") : T("not installed");

    public bool IsDokanReady => !HasDokan || Session.Dokan.IsInstalled;

    /// <summary>Called when a page with this card is shown.</summary>
    public void OnShown()
    {
        if (hasReadDrivers) return;
        hasReadDrivers = true;
        _ = CheckDriversAsync();
    }

    private bool CanStart => !IsWorking && Session.IsIdle && !Session.HasOpenPartition;

    [RelayCommand(CanExecute = nameof(CanStart))]
    private async Task ConnectAsync()
    {
        string address = Address.Trim();
        if (!HostNames.IsValid(address)) { Problem = T("Enter the IP address of the console, for example 192.168.0.10. The NBD server on the console shows it."); return; }
        await WorkAsync(T($"Connecting to {address}"), async operation =>
        {
            if (await Session.ConnectNetworkAsync(address, operation)) AppHost.SettingsStore.Update(s => s.Values[AddressKey] = address);
        });
    }

    /// <summary>Uses the network connection that exists already.</summary>
    [RelayCommand(CanExecute = nameof(CanStart))]
    private Task UseConnectionAsync() => WorkAsync(T("Opening the drive"), async operation =>
    {
        if (await Session.UseConnectionAsync(operation) && Session.Network.Mapping is { Host.Length: > 0 } mapping) Address = mapping.Host;
    });

    /// <summary>Lists the drives of this computer and lets the user choose one.</summary>
    [RelayCommand(CanExecute = nameof(CanStart))]
    private Task FindAsync() => WorkAsync(T("Searching for drives"), async operation =>
    {
        if (await Session.FindDrivesAsync(operation) is not { } drives) return;
        if (await AppHost.Dialogs.ShowAsync(new DriveChoiceDialog(drives)) is { } drive) await Session.SelectAsync(drive, operation);
    });

    [RelayCommand(CanExecute = nameof(CanStart))]
    private Task DisconnectAsync() => WorkAsync(T("Disconnecting"), Session.DisconnectAsync);

    private bool CanRefresh => CanStart && Session.IsConnected;

    [RelayCommand(CanExecute = nameof(CanRefresh))]
    private Task RefreshAsync() => WorkAsync(T("Reading the partitions"), _ => Session.RefreshAsync());

    [RelayCommand]
    private Task ClosePartitionAsync() => WorkAsync(T("Closing the partition"), Session.ClosePartitionAsync);

    [RelayCommand]
    private void ShowPartition()
    {
        if (Session.Opened is { } open) SystemOpen.Folder(OperatingSystem.IsWindows() ? open.Target + "\\" : open.Target);
    }

    [RelayCommand]
    private void Cancel() => cancellation?.Cancel();

    [RelayCommand]
    private void ClearProblem() => Problem = null;

    [RelayCommand]
    private Task CheckDriversAsync() => WorkAsync(T("Checking the drivers"), _ => Session.RefreshDriversAsync());

    [RelayCommand]
    private Task InstallNetworkDriverAsync() => WorkAsync(T("Installing the NBD driver"), async operation =>
    {
        if (await Session.InstallNetworkDriverAsync(operation)) AppHost.Toasts.Success(T("The NBD driver is ready."));
    });

    [RelayCommand]
    private static void OpenNetworkDriverPage() => SystemOpen.Url(OperatingSystem.IsWindows() ? NetworkDrive.DriverPage : "https://nbd.sourceforge.io/");

    [RelayCommand]
    private static void OpenDokanPage() => SystemOpen.Url(PartitionMount.DokanPage);

    [RelayCommand]
    private static void ShowPartitions() => AppHost.Navigator.OpenTool("psx.partitions");

    private async Task WorkAsync(string status, Func<Operation, Task> work)
    {
        if (IsWorking) return;
        Problem = null;
        Status = status;
        IsWorking = true;
        using var source = cancellation = new CancellationTokenSource();
        var progress = new Progress<JobProgress>(p => { if (IsWorking && p.Status is { Length: > 0 } text) Status = text; });
        try { await work(new Operation(progress, AppLog.Info, source.Token)); }
        catch (OperationCanceledException) { /* The state before is still valid. */ }
        catch (Exception ex)
        {
            AppLog.Error(status, ex);
            Problem = UserException.Describe(ex);
        }
        finally
        {
            cancellation = null;
            IsWorking = false;
            Status = "";
        }
    }
}
