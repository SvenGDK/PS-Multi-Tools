using PSMultiTools.Core.App;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Net;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Shared;

/// <summary>Asks for the address of a console when it is missing.</summary>
public static class ConsoleAddressPrompt
{
    /// <summary>The address in the settings of a console with a network connection.</summary>
    public static ConsoleAddress SettingsOf(ConsoleId console) => console switch
    {
        ConsoleId.PS3 => AppHost.Settings.Ps3,
        ConsoleId.PS4 => AppHost.Settings.Ps4,
        ConsoleId.PS5 => AppHost.Settings.Ps5,
        _ => throw new ArgumentOutOfRangeException(nameof(console), console, "This console has no address."),
    };

    /// <summary>Returns the address from the settings. When there is none the user is asked once and the answer is saved. Null when the user cancels.</summary>
    public static async Task<ConsoleAddress?> RequireAsync(ConsoleId console)
    {
        var address = SettingsOf(console);
        if (address.HasHost) return address;
        string name = ConsoleInfo.Of(console).Name;
        string? host = await AppHost.Dialogs.AskTextAsync(T($"Address of the {name}"), T($"Enter the IP address of your {name}. The console shows it in {PlaceOf(console)}."),
            confirm: T("Save"), placeholder: "192.168.0.20", validate: t => HostNames.IsValid(t) ? null : T("Enter an IP address such as 192.168.0.20."));
        if (host is null) return null;
        AppHost.SettingsStore.Update(_ => address.Host = host);
        return address;
    }

    private static string PlaceOf(ConsoleId console) => console switch
    {
        ConsoleId.PS3 => T("Settings, Network Settings, Settings and Connection Status List"),
        ConsoleId.PS4 => T("Settings, Network, View Connection Status"),
        _ => T("Settings, Network, Connection Status, View Connection Status"),
    };
}
