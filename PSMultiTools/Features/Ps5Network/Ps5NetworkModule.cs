using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Formats;
using PSMultiTools.Features.Shared;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Ps5Network;

/// <summary>Tools that talk to a PS5, and the payload sender for PS4 and PS5.</summary>
internal static class Ps5NetworkModule
{
    public static void Register()
    {
        SharedFeatures.Register();
        ViewLocator.Register<PayloadTool, PayloadView>();
        ViewLocator.Register<KernelLogTool, KernelLogView>();
        ViewLocator.Register<PortsTool, PortsView>();
        ViewLocator.Register<EtaHenTool, EtaHenView>();
        ViewLocator.Register<NotificationsTool, NotificationsView>();
        ViewLocator.Register<WebsrvTool, WebsrvView>();
        ViewLocator.Register<PkgSenderTool, PkgSenderView>();
        ViewLocator.Register<UpdatesTool, UpdatesView>();
        ViewLocator.Register<AssetsTool, AssetsView>();
        ViewLocator.Register<StatusTool, StatusView>();
        ViewLocator.Register<CapturesTool, CapturesView>();

        AppHost.Tools.Add(new ToolInfo
        {
            Id = "payload.sender", Title = Mark("Payload sender"), Description = Mark("Sends payloads to a PS4 or PS5, one or several in a row, and PS2 games to the mast1c0re loader."),
            Icon = "Icon.Send", Group = ToolGroup.Connection, Consoles = [ConsoleId.PS4, ConsoleId.PS5], Accepts = [FileKind.Elf, FileKind.Payload, FileKind.JavaScript, FileKind.Ps2Iso],
            Keywords = "elf bin jar js lua dispatcher loader goldhen etahen mast1c0re inject", Create = () => new PayloadTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ps5.log", Title = Mark("Kernel log"), Description = Mark("Shows the kernel log of the PS5 live, with colored words and filters."),
            Icon = "Icon.ScrollText", Group = ToolGroup.Connection, Consoles = [ConsoleId.PS5],
            Keywords = "klog klogsrv debug", Create = () => new KernelLogTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ps5.pkg-sender", Title = Mark("PKG sender"), Description = Mark("Installs packages on a PS4 or PS5 over the network, one or several in a row. Web addresses work, too."),
            Icon = "Icon.PackagePlus", Group = ToolGroup.Connection, Consoles = [ConsoleId.PS4, ConsoleId.PS5], Accepts = [FileKind.Ps5Package, FileKind.Ps4Package],
            Keywords = "remote direct package installer rpi dpi etahen goldhen ezremote install web server url queue", Create = () => new PkgSenderTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "net.find-consoles", Title = Mark("Find consoles"), Description = Mark("Searches your network for a PS3, PS4 or PS5 and saves the address for all tools."),
            Icon = "Icon.SatelliteDish", Group = ToolGroup.Connection, Consoles = [ConsoleId.PS3, ConsoleId.PS4, ConsoleId.PS5],
            Keywords = "ip address scan search discover network lan", Create = () => new FindConsolesTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "net.captures", Title = Mark("Screenshots and videos"), Description = Mark("Copies the screenshots and videos of a PS4 or PS5 to this device."),
            Icon = "Icon.Images", Group = ToolGroup.Connection, Consoles = [ConsoleId.PS4, ConsoleId.PS5],
            Keywords = "capture gallery media share pictures photos clips recordings hdr jxr webm mp4 jpg", Create = () => new CapturesTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ps5.websrv", Title = Mark("Homebrew manager"), Description = Mark("Installs and edits the homebrew of the websrv payload."),
            Icon = "Icon.Gamepad2", Group = ToolGroup.Connection, Consoles = [ConsoleId.PS5],
            Keywords = "webman websrv homebrew roms emulator retroarch start page file browser", Create = () => new WebsrvTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ps5.ftp-dump", Title = Mark("FTP dump"), Description = Mark("Copies the running game, a disc, any folder or the system libraries from the PS5 to this computer."),
            Icon = "Icon.HardDriveDownload", Group = ToolGroup.Connection, Consoles = [ConsoleId.PS5],
            Keywords = "grabber dumper backup metadata trophies self libraries sprx", Create = () => new FtpDumpTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ps5.notifications", Title = Mark("Notification manager"), Description = Mark("Adds shortcuts to the notification list of the PS5, for example to the debug settings or the web browser."),
            Icon = "Icon.Bell", Group = ToolGroup.Connection, Consoles = [ConsoleId.PS5],
            Keywords = "notification2.db debug settings browser bookmarks shortcut", Create = () => new NotificationsTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ps5.etahen", Title = Mark("etaHEN settings"), Description = Mark("Changes the settings of etaHEN on the PS5."),
            Icon = "Icon.SlidersHorizontal", Group = ToolGroup.Connection, Consoles = [ConsoleId.PS5],
            Keywords = "configurator config.ini overlay kstuff shortcuts", Create = () => new EtaHenTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ps5.app-database", Title = Mark("Block app updates"), Description = Mark("Stops the PS5 from asking for app updates, for example for YouTube."),
            Icon = "Icon.DatabaseZap", Group = ToolGroup.Connection, Consoles = [ConsoleId.PS5],
            Keywords = "app database updater appinfo.db app.db param.json youtube", Create = () => new AppDatabaseTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ps5.youtube", Title = Mark("YouTube toolbox"), Description = Mark("Tools for the YouTube app with Y2JB: data file, USB update, new installation and payloads."),
            Icon = "Icon.Tv", Group = ToolGroup.Connection, Consoles = [ConsoleId.PS5],
            Keywords = "y2jb yt2jb download0.dat lapse autoloader", Create = () => new YouTubeTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ps5.browser-app", Title = Mark("Web browser installer"), Description = Mark("Puts the web browser of the PS5 on its home screen."),
            Icon = "Icon.Globe", Group = ToolGroup.Connection, Consoles = [ConsoleId.PS5],
            Keywords = "internet browser adder NPXS20102 NPXS40169 app.db", Create = () => new BrowserAppTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ps5.status", Title = Mark("Console info and quick actions"), Description = Mark("Reads model, versions, temperatures and disc data, turns kstuff off and on, and clears the error history."),
            Icon = "Icon.Gauge", Group = ToolGroup.Connection, Consoles = [ConsoleId.PS5],
            Keywords = "authid serial temperature shsrv telnet disc info kstuff toggle spoof firmware error history websrv", Create = () => new StatusTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ps5.ports", Title = Mark("Port check"), Description = Mark("Shows which services of the PS5 answer."),
            Icon = "Icon.Network", Group = ToolGroup.Connection, Consoles = [ConsoleId.PS5],
            Keywords = "port checker open closed elf ftp klog", Create = () => new PortsTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ps5.patches", Title = Mark("Game updates"), Description = Mark("Finds and downloads official game updates from prosperopatches.com."),
            Icon = "Icon.CloudDownload", Group = ToolGroup.Packages, Consoles = [ConsoleId.PS5],
            Keywords = "patches prosperopatches update pkg sc merge", Create = () => new UpdatesTool(),
        });
        AppHost.Tools.Add(new ToolInfo
        {
            Id = "ps5.assets", Title = Mark("Game assets"), Description = Mark("Shows the videos, sounds, pictures and fonts of a game folder."),
            Icon = "Icon.Images", Group = ToolGroup.Files, Consoles = [ConsoleId.PS5], Accepts = [FileKind.Ps5Folder, FileKind.Ps4Folder],
            Keywords = "browser preview dds mp4 webm ogg ttf", Create = () => new AssetsTool(),
        });
    }
}
