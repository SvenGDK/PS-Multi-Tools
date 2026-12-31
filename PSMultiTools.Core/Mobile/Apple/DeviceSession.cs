using System.Security.Authentication;
using System.Security.Cryptography;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Mobile.Apple;

/// <summary>An iPhone or iPad with the values that the user knows from its settings.</summary>
/// <param name="Name">The name that the user has given it.</param>
/// <param name="Kind">iPhone or iPad.</param>
/// <param name="System">Version of iOS or iPadOS.</param>
/// <param name="IsTrusted">False until the user has tapped "Trust" on the device.</param>
/// <param name="HasDeveloperMode">True when the developer mode is on. iOS 16 and newer start apps with an own signature only then. Null when the device does not tell it.</param>
public sealed record AppleDevice(HubDevice Connection, string Name, string Kind, Version System, bool IsTrusted, bool? HasDeveloperMode)
{
    public string SystemName => $"{(Kind == "iPad" ? "iPadOS" : "iOS")} {System}";
}

/// <summary>A conversation with the main service of a device. It answers questions and opens the other services.</summary>
public sealed class DeviceSession : IDisposable
{
    private const int Port = 62078;
    private const string Label = "PS Multi Tools";
    private readonly HubDevice device;
    private readonly PlistDictionary? pairing;
    private readonly PlistChannel channel;

    private DeviceSession(HubDevice device, PlistDictionary? pairing, PlistChannel channel) => (this.device, this.pairing, this.channel) = (device, pairing, channel);

    /// <summary>Reads the values of a device. Without trust it only tells some of them.</summary>
    public static async Task<AppleDevice> DescribeAsync(HubDevice device, CancellationToken token)
    {
        using var session = await TryOpenAsync(device, token).ConfigureAwait(false) ?? await OpenPublicAsync(device, token).ConfigureAwait(false);
        var values = (await session.AskAsync(new() { ["Request"] = "GetValue" }, token).ConfigureAwait(false)).Dictionary("Value") ?? [];
        bool? mode = null;
        if (session.pairing is not null)
        {
            var answer = await session.channel.AskAsync(new() { ["Label"] = Label, ["Request"] = "GetValue", ["Domain"] = "com.apple.security.mac.amfi", ["Key"] = "DeveloperModeStatus" }, token).ConfigureAwait(false);
            if (answer.GetValueOrDefault("Value") is bool isOn) mode = isOn;
        }
        string kind = values.Text("DeviceClass") ?? "iPhone";
        return new AppleDevice(device, values.Text("DeviceName") ?? kind, kind, Version.TryParse(Complete(values.Text("ProductVersion")), out var version) ? version : new Version(0, 0), session.pairing is not null, mode);

        // The class Version needs two numbers.
        static string? Complete(string? text) => text?.Contains('.', StringComparison.Ordinal) == false ? text + ".0" : text;
    }

    /// <summary>Opens a session with a device that trusts this computer. Asks the user to tap "Trust" when it does not do so yet.</summary>
    /// <param name="ask">Tells the user what to do on the device.</param>
    public static async Task<DeviceSession> OpenAsync(HubDevice device, Action<string> ask, CancellationToken token)
    {
        if (await TryOpenAsync(device, token).ConfigureAwait(false) is { } session) return session;
        await PairAsync(device, ask, token).ConfigureAwait(false);
        return await TryOpenAsync(device, token).ConfigureAwait(false) ?? throw new UserException(T("The device does not trust this computer. Connect it again and tap \"Trust\" on it."));
    }

    /// <summary>Without trust the device only tells a few values.</summary>
    private static async Task<DeviceSession> OpenPublicAsync(HubDevice device, CancellationToken token)
        => new(device, null, new PlistChannel(await DeviceHub.ConnectAsync(device, Port, token).ConfigureAwait(false)));

    /// <summary>Null when the device does not trust this computer, or not any more.</summary>
    private static async Task<DeviceSession?> TryOpenAsync(HubDevice device, CancellationToken token)
    {
        if (await DeviceHub.ReadPairingAsync(device.Udid, token).ConfigureAwait(false) is not { } pairing) return null;
        var channel = new PlistChannel(await DeviceHub.ConnectAsync(device, Port, token).ConfigureAwait(false));
        try
        {
            var answer = await channel.AskAsync(new() { ["Label"] = Label, ["Request"] = "StartSession", ["HostID"] = pairing.Text("HostID") ?? "", ["SystemBUID"] = pairing.Text("SystemBUID") ?? "" }, token).ConfigureAwait(false);
            if (answer.Text("Error") is { } error)
            {
                if (error == "PasswordProtected") throw Refused(error);
                AppLog.Info($"The device refuses the known pairing: {error}");
                channel.Dispose();
                return null;
            }
            if (!answer.Flag("EnableSessionSSL")) return new DeviceSession(device, pairing, channel);
            return new DeviceSession(device, pairing, new PlistChannel(await DevicePairing.SecureAsync(channel.Stream, pairing, token).ConfigureAwait(false)));
        }
        catch (Exception ex) when (ex is AuthenticationException or CryptographicException)
        {
            AppLog.Error("The certificates of the known pairing do not work", ex);
            channel.Dispose();
            return null;
        }
        catch { channel.Dispose(); throw; }
    }

    private static async Task PairAsync(HubDevice device, Action<string> ask, CancellationToken token)
    {
        using var session = await OpenPublicAsync(device, token).ConfigureAwait(false);
        var values = (await session.AskAsync(new() { ["Request"] = "GetValue" }, token).ConfigureAwait(false)).Dictionary("Value") ?? [];
        byte[]? key = values.Data("DevicePublicKey") ?? (await session.AskAsync(new() { ["Request"] = "GetValue", ["Key"] = "DevicePublicKey" }, token).ConfigureAwait(false)).Data("Value");
        if (key is null) throw Refused("DevicePublicKey");
        var record = DevicePairing.Create(key, await DeviceHub.ReadComputerIdAsync(token).ConfigureAwait(false));
        var end = DateTime.UtcNow.AddMinutes(3);
        string shown = "";
        while (true)
        {
            var answer = await session.channel.AskAsync(new()
            {
                ["Label"] = Label, ["Request"] = "Pair", ["PairRecord"] = DevicePairing.PublicPart(record), ["ProtocolVersion"] = "2", ["PairingOptions"] = new PlistDictionary { ["ExtendedPairingErrors"] = true },
            }, token).ConfigureAwait(false);
            string? error = answer.Text("Error");
            if (error is null)
            {
                if (answer.Data("EscrowBag") is { } bag) record["EscrowBag"] = bag;
                if (values.Text("WiFiAddress") is { } wireless) record["WiFiMACAddress"] = wireless;
                await DeviceHub.SavePairingAsync(device, record, token).ConfigureAwait(false);
                return;
            }
            string? text = error switch
            {
                "PairingDialogResponsePending" => T("Tap \"Trust\" on the device and enter its code."),
                "PasswordProtected" => T("Unlock the device. Then tap \"Trust\" on it."),
                _ => null,
            };
            if (text is null || DateTime.UtcNow > end) throw Refused(error);
            if (text != shown) ask(shown = text);
            await Task.Delay(1000, token).ConfigureAwait(false);
        }
    }

    /// <summary>An error of the device in words for the user.</summary>
    internal static UserException Refused(string error) => new(error switch
    {
        "PasswordProtected" => T("The device is locked. Unlock it and try again."),
        "UserDeniedPairing" or "PairingDialogResponsePending" => T("The device does not trust this computer. Connect it again and tap \"Trust\" on it."),
        _ => T($"The device has refused the request: {error}"),
    });

    private async Task<PlistDictionary> AskAsync(PlistDictionary message, CancellationToken token)
    {
        message["Label"] = Label;
        var answer = await channel.AskAsync(message, token).ConfigureAwait(false);
        return answer.Text("Error") is { } error ? throw Refused(error) : answer;
    }

    /// <summary>Starts a service of the device and connects to it.</summary>
    internal async Task<Stream> StartAsync(string service, CancellationToken token)
    {
        if (pairing is null) throw Refused("UserDeniedPairing");
        var answer = await AskAsync(new() { ["Request"] = "StartService", ["Service"] = service }, token).ConfigureAwait(false);
        var stream = await DeviceHub.ConnectAsync(device, (int)(answer.Number("Port") ?? 0), token).ConfigureAwait(false);
        if (!answer.Flag("EnableServiceSSL")) return stream;
        try { return await DevicePairing.SecureAsync(stream, pairing, token).ConfigureAwait(false); }
        catch { await stream.DisposeAsync().ConfigureAwait(false); throw; }
    }

    /// <summary>iOS hides the switch for the developer mode until a program for developers has asked for it.</summary>
    public async Task ShowDeveloperModeAsync(CancellationToken token)
    {
        const int ShowSwitch = 0;
        try
        {
            using var service = new PlistChannel(await StartAsync("com.apple.amfi.lockdown", token).ConfigureAwait(false));
            await service.AskAsync(new() { ["action"] = ShowSwitch }, token).ConfigureAwait(false);
        }
        // iOS shows the switch after the installation at the latest.
        catch (Exception ex) when (ex is UserException or IOException or TimeoutException) { AppLog.Error("The switch for the developer mode could not be shown", ex); }
    }

    public void Dispose() => channel.Dispose();
}
