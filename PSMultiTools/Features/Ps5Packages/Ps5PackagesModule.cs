using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Formats;
using PSMultiTools.Features.Shared;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Ps5Packages;

/// <summary>Packages, sounds, resource files and libraries of the PS5.</summary>
internal static class Ps5PackagesModule
{
    public static void Register()
    {
        SharedFeatures.Register();
        ViewLocator.Register<AppInfoField, AppInfoFieldView>();
        ViewLocator.Register<SecretField, SecretFieldView>();
        ViewLocator.Register<ResourceTool, ResourceView>();
        ViewLocator.Register<Ps5ViewerTool, Ps5ViewerView>();
        ViewLocator.Register<ProjectEditorTool, ProjectEditorView>();
        ViewLocator.Register<ShortcutTool, ShortcutView>();
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ps5.pkg.viewer", Title = Mark("PS5 package viewer"), Description = Mark("Shows title, pictures, param.json, tables and files of PS5 packages and saves individual parts."),
            Icon = "Icon.PackageSearch", Group = ToolGroup.Packages, Consoles = [ConsoleId.PS5], Accepts = [FileKind.Ps5Package],
            Keywords = "pkg viewer reader entries chunks icon0 pic0", Create = () => new Ps5ViewerTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ps5.pkg.extractor", Title = Mark("Extract PS5 package"),
            Description = Mark("Extracts fake-signed packages, other packages with their passcode, and pictures and details from store packages."),
            Icon = "Icon.PackageOpen", Group = ToolGroup.Packages, Consoles = [ConsoleId.PS5], Accepts = [FileKind.Ps5Package],
            Keywords = "pkg extractor unpack passcode", Create = () => new Ps5ExtractorTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ps5.pkg.builder", Title = Mark("Build PS5 package"), Description = Mark("Packs the folder of an app or a GP5 project into a fake-signed package and signs its programs."),
            Icon = "Icon.PackagePlus", Group = ToolGroup.Packages, Consoles = [ConsoleId.PS5], Accepts = [FileKind.Ps5Folder, FileKind.PkgProject5],
            Keywords = "pkg builder create pack fpkg debug publishing tools prospero-pub-cmd", Create = () => new Ps5BuilderTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ps5.pkg.check", Title = Mark("Check PS5 package"), Description = Mark("Shows whether kstuff accepts a package, whether its app can start and whether the file is damaged."),
            Icon = "Icon.PackageCheck", Group = ToolGroup.Packages, Consoles = [ConsoleId.PS5], Accepts = [FileKind.Ps5Package],
            Keywords = "validate verify checksum damaged corrupt install error kstuff fpkg", Create = () => new PackageCheckTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ps5.app-check", Title = Mark("Check PS5 app"), Description = Mark("Shows whether the app or game in a folder can start, and what keeps it from starting."),
            Icon = "Icon.Rocket", Group = ToolGroup.Packages, Consoles = [ConsoleId.PS5], Accepts = [FileKind.Ps5Folder],
            Keywords = "launch readiness start report eboot encrypted signed dump", Create = () => new AppCheckTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ps5.disc", Title = Mark("PS5 disc backup"), Description = Mark("Joins the parts of a PS5 disc into one package and checks them with the checksums of the disc."),
            Icon = "Icon.Disc3", Group = ToolGroup.Packages, Consoles = [ConsoleId.PS5], Accepts = [FileKind.Ps5DiscBackup],
            Keywords = "app.json app.crc app_0.pkg app_sc.pkg bluray dump merge verify", Create = () => new DiscBackupTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ps5.shortcut", Title = Mark("Home screen shortcut"), Description = Mark("Creates a small PS5 app that opens a web page, a homebrew app or a system page."),
            Icon = "Icon.Link", Group = ToolGroup.Packages, Consoles = [ConsoleId.PS5],
            Keywords = "shortcut pkg creator url deeplink homebrew media app web", Create = () => new ShortcutTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ps5.gp5", Title = Mark("Package project editor"), Description = Mark("Creates and edits GP5 projects: files, folders, chunks and passcode of a PS5 package."),
            Icon = "Icon.ListTree", Group = ToolGroup.Editors, Consoles = [ConsoleId.PS5], Accepts = [FileKind.PkgProject5],
            Keywords = "gp5 creator project chunk", Create = () => new ProjectEditorTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "pkg.merger", Title = Mark("Merge split packages"), Description = Mark("Merges the parts of PS4 and PS5 games and updates into one package."),
            Icon = "Icon.Merge", Group = ToolGroup.Packages, Consoles = [ConsoleId.PS4, ConsoleId.PS5], Accepts = [FileKind.Ps5Package, FileKind.Ps4Package],
            Keywords = "pkg merger _sc.pkg _0.pkg join", Create = () => new PackageMergerTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "sound.at9", Title = Mark("AT9 converter"), Description = Mark("Plays AT9 sounds, saves them as WAV and creates AT9 files with at9tool."),
            Icon = "Icon.FileMusic", Group = ToolGroup.Sound, Consoles = [ConsoleId.PS4, ConsoleId.PS5], Accepts = [FileKind.Atrac9, FileKind.Wave],
            Keywords = "atrac9 snd0.at9 wav music home screen", Create = () => new SoundTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "rco.extractor", Title = Mark("Resource files (RCO)"), Description = Mark("Shows and extracts pictures, sounds and texts of PS Vita, PS4 and PS5 system apps."),
            Icon = "Icon.Images", Group = ToolGroup.System, Consoles = [ConsoleId.PS5, ConsoleId.PS4, ConsoleId.Vita], Accepts = [FileKind.Resource],
            Keywords = "rco extractor cxml dds vag resource container dump", Create = () => new ResourceTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ps5.bps", Title = Mark("Library patcher"), Description = Mark("Applies and creates BPS patches for decrypted PRX libraries and patches libc for firmware 6.xx."),
            Icon = "Icon.Puzzle", Group = ToolGroup.System, Consoles = [ConsoleId.PS5], Accepts = [FileKind.BpsPatch],
            Keywords = "bps prx sprx rom patcher libc", Create = () => new LibraryPatchTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ps5.backporter", Title = Mark("Backport"), Description = Mark("Lowers the SDK version of decrypted games, so they start on older firmware."),
            Icon = "Icon.ClockFading", Group = ToolGroup.System, Consoles = [ConsoleId.PS5], Accepts = [FileKind.Ps5Folder],
            Keywords = "backporter sdk downgrade fakelib", Create = () => new BackportTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ps5.fself", Title = Mark("Fake sign programs"), Description = Mark("Adds a fake signature to all decrypted ELF, PRX and SPRX files of a game and restores the originals."),
            Icon = "Icon.Signature", Group = ToolGroup.System, Consoles = [ConsoleId.PS5], Accepts = [FileKind.Ps5Folder],
            Keywords = "make_fself fself elf esbak", Create = () => new FakeSignTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ps5.self", Title = Mark("SELF decrypter"), Description = Mark("Sends a decrypter or dumper payload to the PS5 and shows its output."),
            Icon = "Icon.LockOpen", Group = ToolGroup.Connection, Consoles = [ConsoleId.PS5],
            Keywords = "self dumper decrypt payload elf", Create = () => new SelfDecrypterTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ps5.payload-builder", Title = Mark("Payload builder"),
            Description = Mark("Builds \"SELF decrypter\" and \"App titles\" with your settings on GitHub and restores changed icons."),
            Icon = "Icon.Hammer", Group = ToolGroup.Connection, Consoles = [ConsoleId.PS5],
            Keywords = "github actions elf app title icon restore", Create = () => new PayloadBuilderTool(),
        });
    }
}
