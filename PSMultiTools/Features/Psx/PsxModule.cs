using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Formats;
using PSMultiTools.Core.Psx.Projects;
using PSMultiTools.Pages;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Psx;

/// <summary>Everything for the PSX (DESR), the PS2 with a video recorder.</summary>
internal static class PsxModule
{
    public static void Register()
    {
        ViewLocator.Register<DriveChoiceDialog, DriveChoiceDialogView>();
        ViewLocator.Register<DriveConfirmDialog, DriveConfirmDialogView>();
        ViewLocator.Register<NewPartitionDialog, NewPartitionDialogView>();
        ViewLocator.Register<GameSettingsDialog, GameSettingsDialogView>();
        ViewLocator.Register<ProjectsViewModel, ProjectsView>();
        ViewLocator.Register<ProjectTool, ProjectToolView>();
        ViewLocator.Register<InstallTool, InstallToolView>();
        ViewLocator.Register<PartitionsTool, PartitionsToolView>();
        ViewLocator.Register<XmbAssetsTool, XmbAssetsView>();
        ViewLocator.Register<XmbTextTool, XmbTextView>();
        ViewLocator.Register<XmbPictureTool, XmbPictureView>();
        ViewLocator.Register<TranslateDialog, TranslateDialogView>();
        ViewLocator.Register<ColorDialog, ColorDialogView>();
        ConsoleFeatures.AddFirstTab(ConsoleId.PSX, Mark("Projects"), () => new ProjectsViewModel());
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "psx.install", Title = Mark("Install project"), Description = Mark("Installs, updates and removes prepared games and programs on the drive of the PSX."),
            Icon = "Icon.HardDriveDownload", Group = ToolGroup.Drives, Consoles = [ConsoleId.PSX],
            Keywords = "PSX DESR XMB hdl_dump pfsshell HDD partition", Create = () => new InstallTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "psx.partitions", Title = Mark("Drive partitions"), Description = Mark("Shows partitions, games and files on the drive of the PSX and changes them."),
            Icon = "Icon.HardDrive", Group = ToolGroup.Drives, Consoles = [ConsoleId.PSX],
            Keywords = "PSX DESR HDD manager APA PFS HDL hdl_dump pfsshell pfsfuse Dokan POPS OPL header flags DMA", Create = () => new PartitionsTool(),
        });
        AddProject(PsxProjectKind.Ps2Game, "psx.ps2-project", Mark("PS2 game project"), Mark("Prepares a PS2 game with texts and pictures for the menu of the PSX."), "Icon.Disc3", [FileKind.Ps2Iso], "OPL launcher ISO CUE cover manual");
        AddProject(PsxProjectKind.Ps1Game, "psx.ps1-project", Mark("PS1 game project"), Mark("Prepares a PS1 game in VCD format with texts and pictures for the menu of the PSX."), "Icon.Disc", [FileKind.PopsImage], "POPSTARTER POPS VCD discs cover manual");
        AddProject(PsxProjectKind.Homebrew, "psx.app-project", Mark("Homebrew project"), Mark("Wraps a PS2 program with texts and a cover for the menu of the PSX."), "Icon.SquareTerminal", [FileKind.Elf], "KELF ELF wLaunchELF OPL application");
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "psx.assets", Title = Mark("Menu files"), Description = Mark("Shows pictures, videos, sounds, fonts and texts of a copied PSX menu and replaces them."),
            Icon = "Icon.Images", Group = ToolGroup.Sound, Consoles = [ConsoleId.PSX],
            Keywords = "PSX DESR XMB xosd assets browser DDS PNG MP4 OGG TTF XML DIC", Create = () => new XmbAssetsTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "psx.xmb", Title = Mark("Menu texts"), Description = Mark("Edits XML and DIC files of the PSX menu and translates their texts."),
            Icon = "Icon.Languages", Group = ToolGroup.Editors, Consoles = [ConsoleId.PSX],
            Keywords = "PSX DESR XMB xosd translate LibreTranslate dictionary editor", Create = () => new XmbTextTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "psx.xmb.graphics", Title = Mark("Picture colors"), Description = Mark("Replaces colors in pictures of the PSX menu."),
            Icon = "Icon.Palette", Group = ToolGroup.Sound, Consoles = [ConsoleId.PSX],
            Keywords = "PSX DESR XMB xosd graphics editor recolor color picker PNG DDS", Create = () => new XmbPictureTool(),
        });
        AppHost.ExitBlockers.Add(() => PsxSession.Current.ExitProblem);
    }

    private static void AddProject(PsxProjectKind kind, string id, string title, string description, string icon, FileKind[] accepts, string keywords) => AppHost.Tools.Add(new ToolInfo
    {
        Id = id, Title = title, Description = description, Icon = icon, Group = ToolGroup.Editors, Consoles = [ConsoleId.PSX],
        Accepts = accepts, Keywords = $"PSX DESR XMB {keywords}", Create = () => new ProjectTool(kind),
    });
}
