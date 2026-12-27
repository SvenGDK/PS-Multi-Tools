using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Formats;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Classics;

/// <summary>Packages with PS1, PS2 and PSP games.</summary>
internal static class ClassicsModule
{
    public static void Register()
    {
        ViewLocator.Register<PictureField, PictureFieldView>();
        ViewLocator.Register<FieldRow, FieldRowView>();
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "fpkg.classics", Title = Mark("PS Classics packages"), Description = Mark("Packs PS1, PS2 and PSP games with an emulator into packages for PS4 and PS5."),
            Icon = "Icon.PackagePlus", Group = ToolGroup.Packages, Consoles = [ConsoleId.PS4, ConsoleId.PS5, ConsoleId.PS1, ConsoleId.PS2, ConsoleId.PSP],
            Accepts = [FileKind.Cue, FileKind.RawImage, FileKind.Ps1Iso, FileKind.Ps2Iso, FileKind.PspIso, FileKind.CompressedIso],
            Keywords = "fpkg fake pkg builder emulator ps1hd psphd jak rogue multitap widescreen libcrypt guncon toc gp4 orbis-pub-cmd", Create = () => new ClassicsTool(),
        });
    }
}
