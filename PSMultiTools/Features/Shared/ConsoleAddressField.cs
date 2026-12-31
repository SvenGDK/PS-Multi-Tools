using System.Globalization;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Net;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Shared;

/// <summary>
/// One line with the IP address and the port of a console. It shows the values of the settings, saves changes there and can test the connection.
/// Use it like every other field of a form, or in an own view with a ContentControl.
/// </summary>
public sealed partial class ConsoleAddressField : Field
{
    private readonly Func<ConsoleAddress, int>? readPort;
    private readonly Action<ConsoleAddress, int>? writePort;
    private bool isPayload;

    private ConsoleAddressField(ConsoleId console, string? portLabel, Func<ConsoleAddress, int>? readPort, Action<ConsoleAddress, int>? writePort) : base("")
    {
        (Console, PortLabel, this.readPort, this.writePort) = (console, portLabel ?? "", readPort, writePort);
        Refresh();
    }

    /// <summary>IP address and FTP port of the settings.</summary>
    public static ConsoleAddressField Ftp(ConsoleId console) => new(console, T("FTP port"), a => a.FtpPort, (a, p) => a.FtpPort = p);

    /// <summary>IP address and payload port of the settings.</summary>
    public static ConsoleAddressField Payload(ConsoleId console) => new(console, T("Payload port"), a => a.PayloadPort, (a, p) => a.PayloadPort = p) { isPayload = true };

    /// <summary>IP address of the settings and the port of one tool, which is kept in the free values under <paramref name="key"/>.</summary>
    public static ConsoleAddressField Service(ConsoleId console, string portLabel, string key, int defaultPort) => new(console, portLabel,
        _ => int.TryParse(AppHost.Settings.Values.GetValueOrDefault(key), NumberStyles.None, CultureInfo.InvariantCulture, out int port) && HostNames.IsValidPort(port) ? port : defaultPort,
        (_, p) => AppHost.Settings.Values[key] = p.ToString(CultureInfo.InvariantCulture));

    /// <summary>Only the IP address.</summary>
    public static ConsoleAddressField HostOnly(ConsoleId console) => new(console, null, null, null);

    /// <summary>The console whose address is shown. Can be changed for tools that work with several consoles.</summary>
    [ObservableProperty]
    public partial ConsoleId Console { get; set; }

    /// <summary>The choice of the console on a page for several ones. The search changes it to the console that it has found.</summary>
    public ChoiceField? Consoles { get; set; }

    public string PortLabel { get; }

    public bool HasPort => readPort is not null;

    [ObservableProperty]
    public partial string Host { get; set; } = "";

    [ObservableProperty]
    public partial string Port { get; set; } = "";

    /// <summary>Result of the last test, "" when there was none.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasState))]
    public partial string State { get; private set; } = "";

    public bool HasState => State.Length > 0;

    [ObservableProperty]
    public partial bool IsReachable { get; private set; }

    /// <summary>The settings behind the field.</summary>
    public ConsoleAddress Address => ConsoleAddressPrompt.SettingsOf(Console);

    /// <summary>The port as number, 0 when the text is not a valid port.</summary>
    public int PortNumber => int.TryParse(Port.Trim(), NumberStyles.None, CultureInfo.InvariantCulture, out int port) && HostNames.IsValidPort(port) ? port : 0;

    /// <summary>Raised after a valid host or port was entered.</summary>
    public event Action? Changed;

    /// <summary>Shows the values of the settings again, for example after another page changed them.</summary>
    public void Refresh()
    {
        Label = T($"{ConsoleInfo.Of(Console).Name} address");
        Host = Address.Host;
        if (readPort is not null) Port = readPort(Address).ToString(CultureInfo.InvariantCulture);
        Error = null;
        State = "";
    }

    public override string? Check()
    {
        if (Host.Trim().Length == 0) return T("Enter the IP address of the console.");
        if (!HostNames.IsValid(Host.Trim())) return T("Enter an IP address such as 192.168.0.20.");
        return HasPort && PortNumber == 0 ? T("Enter a port from 1 to 65535.") : null;
    }

    /// <summary>Checks the values and shows the error at the field.</summary>
    public bool IsComplete() => (Error = Check()) is null;

    partial void OnConsoleChanged(ConsoleId value) => Refresh();

    partial void OnHostChanged(string value)
    {
        string text = value.Trim();
        (Error, State) = (null, "");
        if (text == Address.Host || (text.Length > 0 && !HostNames.IsValid(text))) return;
        AppHost.SettingsStore.Update(_ => Address.Host = text);
        Changed?.Invoke();
    }

    partial void OnPortChanged(string value)
    {
        (Error, State) = (null, "");
        if (writePort is null || PortNumber == 0 || PortNumber == readPort!(Address)) return;
        AppHost.SettingsStore.Update(_ => writePort(Address, PortNumber));
        Changed?.Invoke();
    }

    /// <summary>Searches the network and takes the address of the chosen console. The page changes to this console when it works with several ones.</summary>
    [RelayCommand]
    private async Task FindAsync()
    {
        IReadOnlyList<ConsoleId> choices = Consoles is null ? [Console] : [.. Consoles.Choices.Select(c => c.Value).OfType<ConsoleId>()];
        if (await ConsoleSearchDialog.AskAsync(choices) is not { } found) return;
        if (found.Console is { } console) Consoles?.Select(console);
        Host = found.Address;
    }

    [RelayCommand]
    private async Task TestAsync()
    {
        if (!IsComplete()) return;
        if (isPayload && Console == ConsoleId.PS4)
        {
            // Even a connection without data ends the BinLoader, so the test would break what it tests.
            (IsReachable, State) = (false, T("Not tested, because GoldHEN turns its BinLoader off after every connection"));
            return;
        }
        (ConsoleId console, string host, int port) = (Console, Host.Trim(), PortNumber);
        State = T("Testing");
        bool isOpen = await PayloadSender.IsOpenAsync(host, port, TimeSpan.FromSeconds(3), CancellationToken.None);
        // The answer belongs to the old address when the user has changed it in the meantime.
        if ((console, host, port) != (Console, Host.Trim(), PortNumber)) return;
        (IsReachable, State) = (isOpen, isOpen ? T("Reachable") : T($"No answer on port {port}"));
    }
}
