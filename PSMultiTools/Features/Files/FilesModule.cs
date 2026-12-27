using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Formats;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Files;

/// <summary>Tools for files of all consoles.</summary>
internal static class FilesModule
{
    public static void Register()
    {
        ViewLocator.Register<RenameTool, RenameView>();
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "files.rename", Title = Mark("Rename backups"), Description = Mark("Renames folders, packages and disc images by title, ID, region or version, with preview and undo."),
            Icon = "Icon.TextCursorInput", Group = ToolGroup.Files, Consoles = [ConsoleId.PS3, ConsoleId.PS4, ConsoleId.PS5, ConsoleId.PS1, ConsoleId.PS2, ConsoleId.PSP, ConsoleId.Vita],
            Accepts =
            [
                FileKind.OtherFolder, FileKind.Ps3Folder, FileKind.Ps4Folder, FileKind.Ps5Folder, FileKind.PspFolder, FileKind.VitaFolder, FileKind.Ps3Package, FileKind.Ps4Package, FileKind.Ps5Package,
                FileKind.PspPackage, FileKind.VitaPackage, FileKind.Ps1Iso, FileKind.Ps2Iso, FileKind.Ps3Iso, FileKind.PspIso, FileKind.CompressedIso, FileKind.Cue, FileKind.RawImage,
            ],
            Keywords = "batch rename redump dkeydb region languages gametitle gameid names organize webman", Create = () => new RenameTool(),
        });
    }
}
