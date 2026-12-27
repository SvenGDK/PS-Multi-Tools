using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Formats;
using PSMultiTools.Pages;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Psp;

/// <summary>Library and tools of the PSP.</summary>
internal static class PspModule
{
    public static void Register()
    {
        ConsoleFeatures.AddLibrary(ConsoleId.PSP, () => new PspLibrary());

        AppHost.Tools.Add(new ToolInfo
        {
            Id = "disc.cso", Title = Mark("CSO converter"), Description = Mark("Compresses PSP disc images to CSO or ZSO and unpacks them back to ISO."),
            Icon = "Icon.Combine", Group = ToolGroup.DiscImages, Consoles = [ConsoleId.PSP], Accepts = [FileKind.PspIso, FileKind.CompressedIso, FileKind.OtherIso],
            Keywords = "cso zso dax ciso compress maxcso mciso", Create = () => new CsoConverterTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "psp.pbp", Title = Mark("PBP packer"), Description = Mark("Unpacks a PBP file into its parts and builds a PBP from individual files."),
            Icon = "Icon.Package", Group = ToolGroup.Packages, Consoles = [ConsoleId.PSP], Accepts = [FileKind.Pbp],
            Keywords = "pbp eboot unpack pack sections zpbptool", Create = () => new PbpTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "psp.pbp.iso", Title = Mark("PBP and ISO converter"), Description = Mark("Packs a disc image into a signed EBOOT.PBP, or extracts the image from one."),
            Icon = "Icon.Replace", Group = ToolGroup.Packages, Consoles = [ConsoleId.PSP], Accepts = [FileKind.PspIso],
            Keywords = "pbp iso sign npumdimg eboot converter", Create = () => new PbpIsoTool(),
        });
    }
}
