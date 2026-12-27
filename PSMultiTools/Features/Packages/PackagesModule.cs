using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Formats;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Packages;

/// <summary>Package viewer, PARAM.SFO editor and FTP browser for all consoles.</summary>
internal static class PackagesModule
{
    public static void Register()
    {
        ViewLocator.Register<PackageInfoTool, PackageInfoView>();
        ViewLocator.Register<SfoEditorTool, SfoEditorView>();
        ViewLocator.Register<FtpBrowserTool, FtpBrowserView>();
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "pkg.info", Title = Mark("Package info"), Description = Mark("Shows title, versions, pictures, files, parameters and trophies of a package."),
            Icon = "Icon.PackageSearch", Group = ToolGroup.Packages, Consoles = [ConsoleId.PS3, ConsoleId.PS4, ConsoleId.PS5, ConsoleId.PSP, ConsoleId.Vita],
            Accepts = [FileKind.Ps3Package, FileKind.PspPackage, FileKind.VitaPackage, FileKind.Ps4Package, FileKind.Ps5Package, FileKind.Pbp, FileKind.ParamSfo, FileKind.Ps3Folder, FileKind.PspFolder, FileKind.Ps4Folder, FileKind.Ps5Folder, FileKind.VitaFolder],
            Keywords = "PKG viewer details content id trophies icon background checksum PBP", Create = () => new PackageInfoTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "sfo.editor", Title = Mark("PARAM.SFO editor"), Description = Mark("Creates and edits PARAM.SFO files with title, IDs, versions and attributes."),
            Icon = "Icon.SlidersHorizontal", Group = ToolGroup.Editors, Consoles = [ConsoleId.PS3, ConsoleId.PS4, ConsoleId.PSP, ConsoleId.Vita],
            Accepts = [FileKind.ParamSfo, FileKind.Ps3Folder, FileKind.PspFolder, FileKind.Ps4Folder, FileKind.VitaFolder],
            Keywords = "SFO PSF attribute title id resolution category", Create = () => new SfoEditorTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ftp.browser", Title = Mark("FTP browser"), Description = Mark("Copies, renames and deletes files on a console over FTP."),
            Icon = "Icon.FolderSync", Group = ToolGroup.Connection, Consoles = [ConsoleId.PS3, ConsoleId.PS4, ConsoleId.PS5],
            Keywords = "file manager upload download explorer webMAN GoldHEN etaHEN ftpsrv", Create = () => new FtpBrowserTool(),
        });
    }
}
