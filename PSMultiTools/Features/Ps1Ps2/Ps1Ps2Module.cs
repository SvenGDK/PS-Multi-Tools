using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Formats;
using PSMultiTools.Pages;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Ps1Ps2;

/// <summary>Libraries and tools for PS1 and PS2.</summary>
internal static class Ps1Ps2Module
{
    private static readonly ConsoleId[] Discs = [ConsoleId.PS1, ConsoleId.PS2];
    private static readonly ConsoleId[] Pops = [ConsoleId.PS1, ConsoleId.PS2, ConsoleId.PSX];
    private static readonly ConsoleId[] Both = [ConsoleId.PS2, ConsoleId.PSX];

    public static void Register()
    {
        ConsoleFeatures.AddLibrary(ConsoleId.PS1, () => new Ps1Ps2Library(ConsoleId.PS1));
        ConsoleFeatures.AddLibrary(ConsoleId.PS2, () => new Ps1Ps2Library(ConsoleId.PS2));
        ViewLocator.Register<ArchiveTool, ArchiveView>();
        ViewLocator.Register<PnachTool, PnachView>();
        ViewLocator.Register<MemoryCardTool, MemoryCardView>();
        ViewLocator.Register<NewCardDialog, NewCardDialogView>();

        AppHost.Tools.Add(new ToolInfo
        {
            Id = "disc.convert", Title = Mark("BIN/CUE converter"), Description = Mark("Turns CD images into ISO and WAV files, merges or splits their tracks and creates TOC files for the PS4."),
            Icon = "Icon.Disc3", Group = ToolGroup.DiscImages, Consoles = Discs, Accepts = [FileKind.Cue, FileKind.RawImage],
            Keywords = "bchunk binmerge cue2toc merge split tracks ISO WAV CDR TOC", Create = () => new DiscConvertTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ps1.pops", Title = Mark("POPS converter"), Description = Mark("Converts PS1 disc images to VCD files for POPS on the PS2 and PSX, and back to BIN/CUE."),
            Icon = "Icon.Disc2", Group = ToolGroup.DiscImages, Consoles = Pops, Accepts = [FileKind.Cue, FileKind.RawImage, FileKind.PopsImage],
            Keywords = "cue2pops pops2cue POPStarter VCD IMAGE0 PSX", Create = () => new PopsTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ps2.esr", Title = Mark("ESR patcher"), Description = Mark("Prepares PS2 DVD images so that a burned disc starts with ESR, and removes the patch again."),
            Icon = "Icon.Disc", Group = ToolGroup.DiscImages, Consoles = [ConsoleId.PS2], Accepts = [FileKind.Ps2Iso],
            Keywords = "esrpatch esrunpatch DVD video burn", Create = () => new EsrTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ps2.elf", Title = Mark("KELF wrapper"), Description = Mark("Puts a PS2 program into a KELF container, for the hard disk of the PS2 and the menu of the PSX."),
            Icon = "Icon.Box", Group = ToolGroup.Packages, Consoles = Both, Accepts = [FileKind.Elf],
            Keywords = "ELF to KELF SCEDoormat EXECUTE.KELF PSX DESR", Create = () => new KelfTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ps2.pak", Title = Mark("PAK archives"), Description = Mark("Shows, extracts and creates the PAK archives of PS2 utility discs and PSX update discs."),
            Icon = "Icon.Archive", Group = ToolGroup.Packages, Consoles = Both, Accepts = [FileKind.PakArchive],
            Keywords = "PAKerUtility FILES.PAK manifest", Create = () => new PakTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ps2.star", Title = Mark("STAR packages"), Description = Mark("Shows, extracts and creates packages of the PSX package manager."),
            Icon = "Icon.Star", Group = ToolGroup.Packages, Consoles = Both, Accepts = [FileKind.StarArchive],
            Keywords = "stargazer PackmanJr PSX DESR", Create = () => new StarTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ps2.pnach", Title = Mark("Cheat converter"), Description = Mark("Converts PNACH cheats of PCSX2 to RAW codes for Open PS2 Loader, and back."),
            Icon = "Icon.WandSparkles", Group = ToolGroup.Editors, Consoles = [ConsoleId.PS2], Accepts = [FileKind.Pnach, FileKind.RawCheats],
            Keywords = "PNACH CHT RAW codes OPL PCSX2 PS2_pnach_converter", Create = () => new PnachTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ps2.memorycard", Title = Mark("Memory cards"), Description = Mark("Reads, writes and formats PS2 memory cards in the adaptor of the PS3 and card images. Saves PS1 cards as images."),
            Icon = "Icon.MemoryStick", Group = ToolGroup.Drives, Consoles = [ConsoleId.PS2, ConsoleId.PS1], Accepts = [FileKind.MemoryCard],
            Keywords = "ps3mca-tool CECHZM1 VMC PCSX2 vm2 Free MC Boot FMCB save game mcd Speicherkarte", Create = () => new MemoryCardTool(),
        });
    }
}
