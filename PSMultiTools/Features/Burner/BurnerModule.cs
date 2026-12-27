using Avalonia;
using Avalonia.Controls.ApplicationLifetimes;
using PSMultiTools.Core.Burning;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Formats;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Burner;

/// <summary>Burning discs.</summary>
internal static class BurnerModule
{
    public static void Register()
    {
        ViewLocator.Register<DriveField, DriveFieldView>();
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "disc.burner", Title = Mark("Disc burner"), Description = Mark("Burns ISO images to Blu-ray discs, DVDs and CDs, checks them and erases rewritable discs."),
            Icon = "Icon.Flame", Group = ToolGroup.DiscImages, Consoles = [ConsoleId.PS5, ConsoleId.PS4, ConsoleId.PS3, ConsoleId.PS2],
            Accepts = [FileKind.Ps3Iso, FileKind.Ps2Iso, FileKind.OtherIso],
            Keywords = "burn write blu-ray bluray bd-r bd-re dvd cd erase drive imapi xorriso hdiutil", Create = () => new BurnTool(FindBurner()),
        });
    }

    /// <summary>Real drives are only used in the running program. Tests and rendered pages have no desktop, so they never touch one.</summary>
    private static IDiscBurner? FindBurner() => Application.Current?.ApplicationLifetime is IClassicDesktopStyleApplicationLifetime ? DiscBurner.ForThisSystem() : null;
}
