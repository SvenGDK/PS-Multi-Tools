using PSMultiTools.Tools;

namespace PSMultiTools.Features.Emulators;

/// <summary>Emulators for all consoles.</summary>
internal static class EmulatorsModule
{
    public static void Register()
    {
        ViewLocator.Register<EmulatorsTool, EmulatorsView>();
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "emulators", Title = Mark("Emulators"), Description = Mark("Chooses the programs that play backups on this computer."),
            Icon = "Icon.Gamepad2", Group = ToolGroup.Files, Consoles = EmulatorsTool.Consoles,
            Keywords = "ePSXe DuckStation PCSX2 RPCS3 shadPS4 psOff PPSSPP Vita3K BIOS settings play", Create = () => new EmulatorsTool(),
        });
    }
}
