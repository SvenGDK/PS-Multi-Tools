using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Formats;
using PSMultiTools.Features.Shared;
using PSMultiTools.Pages;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Ps3;

/// <summary>Library, tools and console panel of the PS3.</summary>
internal static class Ps3Module
{
    public static void Register()
    {
        SharedFeatures.Register();
        ConsoleFeatures.AddLibrary(ConsoleId.PS3, () => new Ps3Library());
        ConsoleFeatures.AddConsolePanel(ConsoleId.PS3, () => new Ps3ConsolePanel());
        ViewLocator.Register<GameCardField, GameCardFieldView>();
        ViewLocator.Register<DiscKeyField, DiscKeyFieldView>();
        ViewLocator.Register<Ps3ConsolePanel, Ps3ConsolePanelView>();
        ViewLocator.Register<Ps3SelfTool, Ps3SelfView>();
        ViewLocator.Register<Ps3NetServerTool, Ps3NetServerView>();
        ViewLocator.Register<Ps3NetFoldersTool, Ps3NetFoldersView>();
        ViewLocator.Register<Ps3WebManTool, Ps3WebManView>();

        Add("ps3.iso", Mark("PS3 ISO tools"), Mark("Creates, extracts, patches, splits, joins and decrypts PS3 disc images."), "Icon.Disc3", ToolGroup.DiscImages, () => new Ps3IsoTool(),
            "makeps3iso extractps3iso patchps3iso splitps3iso ps3dec dkey redump key FAT32 66600 firmware", FileKind.Ps3Iso, FileKind.Ps3Folder);
        Add("ps3.pkg", Mark("PS3 and PSP package extractor"), Mark("Extracts all files of a package for PS3 or PSP."), "Icon.PackageOpen", ToolGroup.Packages, () => new Ps3PackageTool(),
            "PKG unpack decrypt", FileKind.Ps3Package, FileKind.PspPackage);
        Add("ps3.coreos", Mark("CoreOS tools"), Mark("Decrypts, unpacks, packs and encrypts the CoreOS of the PS3 firmware."), "Icon.Cpu", ToolGroup.System, () => new Ps3CoreOsTool(),
            "CORE_OS_PACKAGE fwpkg cosunpkg cospkg discore hexdump lv2_kernel firmware");
        Add("ps3.fix-tar", Mark("TAR fixer"), Mark("Writes the owner data that the PS3 updater expects into TAR archives."), "Icon.FileArchive", ToolGroup.System, () => new Ps3FixTarTool(),
            "fix_tar update_files firmware PUP", FileKind.Tar);
        Add("ps3.pup", Mark("PS3 firmware unpacker"), Mark("Unpacks a PS3UPDAT.PUP with all archives inside."), "Icon.ArchiveArrowDown", ToolGroup.System, () => new Ps3PupTool(),
            "PUP pupunpack update_files firmware", FileKind.Ps3Update);
        Add("ps3.rco", Mark("PS3 and PSP resource files"), Mark("Takes apart RCO files with menus, pictures, sounds and texts, and builds them again."), "Icon.Layers", ToolGroup.System,
            () => new Ps3RcoTool(),
            "RCO rcomage dump compile plugin XMB", FileKind.PspResource);
        Add("ps3.self", Mark("SELF reader"), Mark("Shows the header of signed PS3 programs."), "Icon.FileSearch", ToolGroup.System, () => new Ps3SelfTool(),
            "readself SPRX EBOOT.BIN fself program information", FileKind.SignedElf);
        Add("ps3.webman", Mark("webMAN MOD"), Mark("Controls the PS3 with the commands and the web interface of webMAN MOD."), "Icon.Globe", ToolGroup.Connection, () => new Ps3WebManTool(),
            "mount eject insert shutdown restart reboot refresh XML install package theme temperature fan browser record");
        Add("ps3.netsrv", Mark("Share with the PS3"), Mark("Plays backups from this computer over the network with ps3netsrv."), "Icon.Server", ToolGroup.Connection,
            () => new Ps3NetServerTool(),
            "ps3netsrv server net0 network folder structure GAMES PS3ISO webMAN MOD");
        Add("ps3.folders", Mark("Folder lists for ps3netsrv"), Mark("Joins folders from several drives into one folder for the PS3."), "Icon.FolderTree", ToolGroup.Connection,
            () => new Ps3NetFoldersTool(),
            "virtual folders INI GAMES.INI PS3ISO.INI PS2ISO PSXISO PSPISO ROMS GAMEI PKG REDKEY BDISO DVDISO");
    }

    private static void Add(string id, string title, string description, string icon, ToolGroup group, Func<ToolViewModel> create, string keywords, params FileKind[] accepts)
        => AppHost.Tools.Add(new ToolInfo
        {
            Id = id, Title = title, Description = description, Icon = icon, Group = group, Accepts = accepts, Keywords = keywords, Create = create,
            Consoles = id is "ps3.pkg" or "ps3.rco" ? [ConsoleId.PS3, ConsoleId.PSP] : [ConsoleId.PS3],
        });
}
