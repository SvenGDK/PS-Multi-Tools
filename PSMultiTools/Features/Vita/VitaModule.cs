using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Formats;
using PSMultiTools.Pages;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Vita;

/// <summary>Library and tools of the PS Vita.</summary>
internal static class VitaModule
{
    public static void Register()
    {
        ConsoleFeatures.AddLibrary(ConsoleId.Vita, () => new VitaLibrary());

        AppHost.Tools.Add(new ToolInfo
        {
            Id = "vita.pkg", Title = Mark("PS Vita package extractor"), Description = Mark("Unpacks a package with pkg2zip. You enter the zRIF key yourself."),
            Icon = "Icon.PackageOpen", Group = ToolGroup.Packages, Consoles = [ConsoleId.Vita], Accepts = [FileKind.VitaPackage, FileKind.PspPackage],
            Keywords = "pkg pkg2zip extract unpack zrif nonpdrm", Create = () => new VitaPkgTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "vita.pfs", Title = Mark("Decrypt PFS content"), Description = Mark("Decrypts the protected files of a Vita game folder with psvpfsparser."),
            Icon = "Icon.LockOpen", Group = ToolGroup.System, Consoles = [ConsoleId.Vita], Accepts = [FileKind.VitaFolder],
            Keywords = "pfs decrypt psvpfsparser nonpdrm sce_pfs sealed key", Create = () => new VitaPfsTool(),
        });
    }
}
