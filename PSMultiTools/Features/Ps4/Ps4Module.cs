using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Formats;
using PSMultiTools.Pages;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Ps4;

/// <summary>Library and tools of the PS4, plus the shared PUP extractor and drive writer.</summary>
internal static class Ps4Module
{
    public static void Register()
    {
        ConsoleFeatures.AddLibrary(ConsoleId.PS4, () => new Ps4Library());
        ViewLocator.Register<Ps4PkgTool, Ps4PkgView>();
        ViewLocator.Register<PsnInfoTool, PsnInfoView>();
        ViewLocator.Register<DriveWriterTool, DriveWriterView>();

        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ps4.pppwn", Title = "PPPwn", Description = Mark("Exploits a PS4 with firmware 7.50 to 11.00 over a network cable."),
            Icon = "Icon.Network", Group = ToolGroup.System, Consoles = [ConsoleId.PS4],
            Keywords = "pppwn exploit jailbreak goldhen stage payload", Create = () => new PppwnTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ps4.pkg", Title = Mark("PS4 package extractor"), Description = Mark("Extracts the files of a fake package, or of a retail package with its passcode."),
            Icon = "Icon.PackageOpen", Group = ToolGroup.Packages, Consoles = [ConsoleId.PS4], Accepts = [FileKind.Ps4Package],
            Keywords = "pkg fpkg extract unpack orbis passcode", Create = () => new Ps4PkgTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ps4.psn-info", Title = Mark("Store details"), Description = Mark("Shows the PlayStation Store entry of a package by its content ID."),
            Icon = "Icon.Globe", Group = ToolGroup.Packages, Consoles = [ConsoleId.PS4], Accepts = [FileKind.Ps4Package],
            Keywords = "psn store product price description picture", Create = () => new PsnInfoTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "pup.extractor", Title = Mark("PUP unpacker"), Description = Mark("Splits a decrypted PS4 or PS5 update into its parts."),
            Icon = "Icon.FileOutput", Group = ToolGroup.System, Consoles = [ConsoleId.PS4, ConsoleId.PS5], Accepts = [FileKind.Ps4Update, FileKind.Ps5Update],
            Keywords = "pup update firmware unpack dec", Create = () => new PupExtractorTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "drive.writer", Title = Mark("USB drive writer"), Description = Mark("Writes an image to a USB drive and checks it. For exploit drives such as exfathax."),
            Icon = "Icon.HardDriveDownload", Group = ToolGroup.Drives, Consoles = [ConsoleId.PS4, ConsoleId.PS5], Accepts = [FileKind.RawImage, FileKind.Payload],
            Keywords = "usb write image dd img iso exfathax burn", Create = () => new DriveWriterTool(),
        });
    }
}
