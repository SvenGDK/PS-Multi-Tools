using PSMultiTools.Core.App;

namespace PSMultiTools.Pages;

/// <summary>A program of another developer that comes in the folder Tools.</summary>
/// <param name="Name">Name as in its project.</param>
/// <param name="By">Authors.</param>
/// <param name="UsedFor">Functions of PS Multi Tools that start it.</param>
/// <param name="Url">Page of the project, null when there is none any more.</param>
/// <param name="Files">Names without folder and without the ending .exe.</param>
public sealed record BundledProgram(string Name, string By, string UsedFor, string? Url, params IReadOnlyList<string> Files)
{
    public static IReadOnlyList<BundledProgram> All { get; } =
    [
        new("dokanctl", "Dokany project", Mark("Closing partitions of the PSX that are open as a drive"), "https://github.com/dokan-dev/dokany", "dokanctl"),
        new("fwpkg", "fail0verflow, evilsperm", Mark("Decrypting and encrypting the CoreOS of the PS3"), "https://github.com/UseAfterMe/fwtool", "fwpkg"),
        new("hdl_dump", "ps2homebrew", Mark("Installing games on the drive of the PSX"), "https://github.com/ps2homebrew/hdl-dump", "hdl_dump"),
        new("IsoPbpConverter", "LMAN", Mark("Converting between ISO and PBP"), null, "IsoPbpConverter"),
        new("make_fself for PS5", "flatz, LightningMods", Mark("Signing PS5 programs"), null, "make_fself_ps5"),
        new("pfsshell and pfsfuse", "ps2homebrew", Mark("Partitions and files on the drive of the PSX"), "https://github.com/ps2homebrew/pfsshell", "pfsshell", "pfsfuse"),
        new("pkg2zip", "mmozeiko, lusid1", Mark("Unpacking PS Vita packages"), "https://github.com/lusid1/pkg2zip", "pkg2zip"),
        new("PPPwn", "TheOfficialFloW, xfangfang", Mark("PPPwn for the PS4"), "https://github.com/xfangfang/PPPwn_cpp", "pppwn"),
        new("ps3dec", "Redrrx", Mark("Decrypting PS3 disc images"), "https://github.com/Redrrx/ps3dec", "PS3Dec"),
        new("ps3mca-ps1", "paolo-caroni", Mark("Reading PS1 memory cards"), "https://github.com/paolo-caroni/ps3mca-ps1", "ps3mca-ps1"),
        new("ps3mca-tool", "jimmikaelkael", Mark("Reading and writing PS2 memory cards"), null, "ps3mca-tool"),
        new("ps3netsrv", "Cobra team, aldostools", Mark("Sharing backups with the PS3"), "https://github.com/aldostools/webMAN-MOD", "ps3netsrv"),
        new("pspdecrypt", "John-K", Mark("Decrypting PSP programs for PS Classics packages"), "https://github.com/John-K/pspdecrypt", "pspdecrypt"),
        new("psvpfsparser", "motoharu-gosuto", Mark("Decrypting PS Vita content"), "https://github.com/motoharu-gosuto/psvpfstools", "psvpfsparser"),
        new("RCOMage", "ZiNgA BuRgA, kakaroto", Mark("PS3 and PSP resource files"), "https://github.com/kakaroto/RCOMage", "rcomage"),
        new("readself", "fail0verflow", Mark("More details about signed PS3 programs"), "https://github.com/daryl317/fail0verflow-PS3-tools", "readself"),
        new("SCEDoormat_NoME", "krHACKen", Mark("Wrapping programs for PS2 and PSX"), "https://github.com/ps2dev-mirror/SCEDoormat_NoME", "SCEDoormat_NoME"),
        new("wnbd-client", "Cloudbase Solutions", Mark("Drive of the PSX over the network"), "https://github.com/cloudbase/wnbd", "wnbd-client"),
    ];

    public string UsedFor { get => T(field); init; } = UsedFor;

    public bool HasPage => Url is not null;

    /// <summary>The programs that exist for this system.</summary>
    public static IReadOnlyList<BundledProgram> OfThisCopy() => [.. All.Where(p => p.Files.Any(IsHere))];

    private static bool IsHere(string file)
    {
        string name = OperatingSystem.IsWindows() ? file + ".exe" : file;
        // Linux tells upper and lower case apart, and the name of ps3dec differs between the systems.
        return new[] { name, name.ToLowerInvariant() }.Any(n => File.Exists(AppPaths.Tool(n)) || File.Exists(AppPaths.Tool(file, n)));
    }
}
