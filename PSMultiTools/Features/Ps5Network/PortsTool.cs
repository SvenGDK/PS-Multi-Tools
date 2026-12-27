using System.Collections.ObjectModel;
using System.Globalization;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Net;
using PSMultiTools.Core.Ps5;
using PSMultiTools.Features.Shared;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Ps5Network;

/// <summary>Result of a port check.</summary>
public enum PortState
{
    Unknown,
    Checking,
    Open,
    Closed,
}

/// <summary>A service with the result of its check.</summary>
public sealed partial class PortItem(ConsoleService service) : ObservableObject
{
    public ConsoleService Service => service;
    public string Port => service.Port.ToString(CultureInfo.InvariantCulture);
    public string Name => service.Name;
    public string Provider => service.Provider;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsOpen), nameof(IsClosed), nameof(StateText))]
    public partial PortState State { get; set; }

    public bool IsOpen => State == PortState.Open;
    public bool IsClosed => State == PortState.Closed;

    public string StateText => State switch { PortState.Open => T("Open", "state of a port"), PortState.Closed => T("Closed", "state of a port"), PortState.Checking => T("Checking"), _ => T("Not checked") };
}

/// <summary>Shows which services of a PS5 answer.</summary>
public sealed partial class PortsTool : ToolViewModel
{
    private CancellationTokenSource? running;

    public PortsTool() => Address.Changed += () => { foreach (var item in Items) item.State = PortState.Unknown; };

    public ConsoleAddressField Address { get; } = ConsoleAddressField.HostOnly(ConsoleId.PS5);

    public IReadOnlyList<PortItem> Items { get; } = [.. ServicePorts.All.Select(s => new PortItem(s))];

    /// <summary>Ports the user has added.</summary>
    public ObservableCollection<PortItem> Own { get; } = [];

    [ObservableProperty]
    public partial decimal? OwnPort { get; set; }

    [ObservableProperty]
    public partial bool IsChecking { get; private set; }

    [ObservableProperty]
    public partial string Summary { get; private set; } = "";

    /// <summary>With a known address the check starts by itself.</summary>
    public override void OnShown()
    {
        Address.Refresh();
        if (Address.Address.HasHost) CheckCommand.Execute(null);
    }

    public override void OnHidden() => running?.Cancel();

    [RelayCommand]
    private async Task CheckAsync()
    {
        if (!Address.IsComplete()) return;
        await CheckAsync([.. Items, .. Own]);
    }

    [RelayCommand]
    private async Task CheckOwnAsync()
    {
        if (!Address.IsComplete() || OwnPort is not { } value) return;
        int port = (int)value;
        if (!HostNames.IsValidPort(port)) return;
        var item = Items.Concat(Own).FirstOrDefault(i => i.Service.Port == port);
        if (item is null) Own.Add(item = new PortItem(new ConsoleService(port, T("Other port"), "")));
        await CheckAsync([item]);
    }

    private async Task CheckAsync(IReadOnlyList<PortItem> items)
    {
        running?.Cancel();
        var current = running = new CancellationTokenSource();
        string host = Address.Host.Trim();
        IsChecking = true;
        foreach (var item in items) item.State = PortState.Checking;
        try
        {
            await Task.WhenAll(items.Select(async i =>
            {
                bool open = await ServicePorts.CheckAsync(host, i.Service.Port, current.Token);
                i.State = open ? PortState.Open : PortState.Closed;
            }));
            int count = Items.Concat(Own).Count(i => i.IsOpen);
            Summary = count == 0 ? T($"Nothing answers at {host}. Check the address and that a payload is running.") : T(count, $"{count} service answers at {host}.", $"{count} services answer at {host}.");
        }
        catch (OperationCanceledException)
        {
            foreach (var item in items.Where(i => i.State == PortState.Checking)) item.State = PortState.Unknown;
        }
        finally
        {
            if (ReferenceEquals(running, current)) IsChecking = false;
        }
    }
}
