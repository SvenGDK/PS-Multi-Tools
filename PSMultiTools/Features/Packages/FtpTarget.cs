using PSMultiTools.Core.App;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Features.Shared;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Packages;

/// <summary>A folder that is often needed.</summary>
public sealed record FtpPlace(string Path, string Description)
{
    public string Description { get => T(field); init; } = Description;
}

/// <summary>A console the FTP browser can connect to, with its address and usual folders.</summary>
public sealed class FtpTarget
{
    private readonly string server;

    private FtpTarget(ConsoleId id, string server, params FtpPlace[] places) => (Console, this.server, Places) = (ConsoleInfo.Of(id), server, places);

    public ConsoleInfo Console { get; }

    public string Name => Console.Name;

    /// <summary>What has to run on the console.</summary>
    public string Server => T(server);

    public IReadOnlyList<FtpPlace> Places { get; }

    /// <summary>True when system folders can be made writable with the command MTRW.</summary>
    public bool CanRemount => Console.Id is ConsoleId.PS4 or ConsoleId.PS5;

    public static IReadOnlyList<FtpTarget> All { get; } =
    [
        new(ConsoleId.PS3, Mark("webMAN MOD, multiMAN or another FTP server"), new("/dev_hdd0", Mark("Internal drive")), new("/dev_hdd0/game", Mark("Installed games")), new("/dev_hdd0/GAMES", Mark("Game folders")), new("/dev_hdd0/PS3ISO", Mark("Disc images")),
            new("/dev_hdd0/packages", Mark("Packages")), new("/dev_hdd0/home", Mark("Users and save data")), new("/dev_usb000", Mark("USB drive"))),
        new(ConsoleId.PS4, Mark("GoldHEN or an FTP payload"), new("/data", Mark("Data of homebrew")), new("/data/GoldHEN", "GoldHEN"), new("/data/pkg", Mark("Packages")), new("/user/app", Mark("Installed games")), new("/user/patch", Mark("Installed updates")),
            new("/user/addcont", Mark("Installed add-ons")), new("/user/home", Mark("Users and save data")), new("/mnt/usb0", Mark("USB drive"))),
        new(ConsoleId.PS5, Mark("etaHEN or an FTP payload"), new("/data", Mark("Data of homebrew")), new("/data/homebrew", Mark("Homebrew and games")), new("/data/etaHEN", "etaHEN"), new("/user/app", Mark("Installed games")), new("/user/appmeta", Mark("Pictures of installed games")),
            new("/mnt/usb0", Mark("USB drive")), new("/mnt/ext0", Mark("Extended storage")), new("/mnt/ext1", Mark("M.2 drive"))),
    ];

    public ConsoleAddress ReadAddress() => ConsoleAddressPrompt.SettingsOf(Console.Id);

    /// <summary>Keeps an address that worked, also for the other tools of this console.</summary>
    public void SaveAddress(ConsoleAddress address) => AppHost.SettingsStore.Update(_ =>
    {
        var saved = ConsoleAddressPrompt.SettingsOf(Console.Id);
        (saved.Host, saved.FtpPort, saved.FtpUser, saved.FtpPassword) = (address.Host, address.FtpPort, address.FtpUser, address.FtpPassword);
    });
}
