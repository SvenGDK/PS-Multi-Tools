using System.Diagnostics;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Library;
using PSMultiTools.Core.Net;
using PSMultiTools.Core.Ps3;
using PSMultiTools.Dialogs;
using PSMultiTools.Features.Emulators;
using PSMultiTools.Library;
using PSMultiTools.Services;

namespace PSMultiTools.Features.Ps3;

/// <summary>Backups for the PS3 on this computer, on the console and on its network servers.</summary>
public sealed class Ps3Library() : LibraryViewModel(ConsoleId.PS3)
{
    public override string EmptyText
        => T("PS Multi Tools finds game folders, ISO and PKG files for the PS3, and disc images of PS1, PS2 and PSP. \"Load from console\" also shows the network folders of webMAN MOD.");

    /// <summary>PS3 covers are wider than high.</summary>
    public override double CoverHeight => 112;

    public override bool CanLoadFromConsole => true;

    protected override Task ScanFolderAsync(string folder, ILibrarySink sink, Operation operation)
    {
        Ps3FolderScanner.Scan(folder, sink, operation, AppHost.Settings.Library.ScanThreads);
        return Task.CompletedTask;
    }

    protected override async Task ScanConsoleAsync(ILibrarySink sink, Operation operation)
    {
        // The question for the address belongs to the window.
        var address = await Avalonia.Threading.Dispatcher.UIThread.InvokeAsync(Ps3Console.RequireAddressAsync);
        if (address is not null) await new Ps3ConsoleScanner(address, Ps3Console.WebPort).ScanAsync(sink, operation);
    }

    protected override IReadOnlyList<LibraryAction> CreateActions(LibraryEntry entry)
    {
        var item = (Ps3LibraryItem)entry.Item;
        return item.IsRemote ? RemoteActions(item) : LocalActions(item);
    }

    // --- Backups on this computer ---

    private static List<LibraryAction> LocalActions(Ps3LibraryItem item)
    {
        var actions = new List<LibraryAction>();
        bool isPs3 = item.Platform == ConsoleId.PS3;
        switch (item.Kind)
        {
            case Ps3BackupKind.Package:
                actions.Add(new(T("Extract package"), "Icon.PackageOpen", Do(() => Ps3PackageTool.Extract(item.Path))) { IsPrimary = true });
                if (isPs3) actions.Add(new(T("Play with RPCS3"), "Icon.Play", _ => PlayPackageAsync(item)) { IsButton = true });
                if (AppHost.Tools.Find("pkg.info") is not null)
                    actions.Add(new(T("Package details"), "Icon.BadgeInfo", Do(() => AppHost.Navigator.OpenTool("pkg.info", [item.Path]))) { IsButton = true });
                break;

            case Ps3BackupKind.Folder or Ps3BackupKind.Installed:
                actions.Add(new(isPs3 ? T("Play with RPCS3") : T("Play with an emulator"), "Icon.Play", _ => EmulatorLauncher.PlayAsync(item.Platform, item.Path)) { IsPrimary = true });
                if (isPs3 && item.Kind == Ps3BackupKind.Folder)
                    actions.Add(new(T("Create ISO"), "Icon.Disc3", Do(() => Ps3IsoTool.Open(Ps3IsoJob.Create, item.Path))) { IsButton = true });
                break;

            default:
                AddImageActions(actions, item);
                break;
        }

        actions.Add(CopyAction(e => FilesOf((Ps3LibraryItem)e.Item)) with { StartsGroup = true });
        if (RemoteFolderOf(item) is { } target) actions.Add(new(T("Copy to the PS3"), "Icon.HardDriveUpload", _ => UploadAsync(item, target)));
        if (item.Kind != Ps3BackupKind.Package && Ps3Server.Current.IsRunning) actions.Add(new(T("Mount on the PS3"), "Icon.Server", _ => MountSharedAsync(item)));
        if (item.Kind is Ps3BackupKind.Folder or Ps3BackupKind.Installed && AppHost.Tools.Find("sfo.editor") is not null)
            actions.Add(new(T("Edit PARAM.SFO"), "Icon.Pencil", Do(() => AppHost.Navigator.OpenTool("sfo.editor", [ParametersOf(item)]))));
        actions.Add(OpenFolderAction() with { StartsGroup = true });
        if (item.Id.Length > 0) actions.Add(CopyIdAction());
        if (isPs3) actions.Add(new(T("Open RPCS3"), "Icon.Settings2", _ => OpenRpcs3Async()));
        return actions;
    }

    private static void AddImageActions(List<LibraryAction> actions, Ps3LibraryItem item)
    {
        bool isPart = SplitFiles.IsPart(item.Path);
        if (item.Group == Ps3LibraryItem.OtherDiscs) return;
        if (item.Platform != ConsoleId.PS3)
        {
            if (item.Format != "BIN.ENC") actions.Add(new(T("Play with an emulator"), "Icon.Play", _ => EmulatorLauncher.PlayAsync(item.Platform, item.Path)) { IsPrimary = true });
            return;
        }

        LibraryAction Job(string label, string icon, Ps3IsoJob job) => new(label, icon, Do(() => Ps3IsoTool.Open(job, item.Path)));
        if (item.IsEncrypted == true) actions.Add(Job(T("Decrypt ISO"), "Icon.LockOpen", Ps3IsoJob.Decrypt) with { IsPrimary = true });
        else if (!isPart) actions.Add(new(T("Play with RPCS3"), "Icon.Play", _ => PlayImageAsync(item)) { IsPrimary = true });
        actions.Add(Job(T("Extract ISO"), "Icon.FolderOutput", Ps3IsoJob.Extract) with { IsButton = true });
        var tools = new List<LibraryAction> { Job(T("Extract"), "Icon.FolderOutput", Ps3IsoJob.Extract), Job(T("Patch"), "Icon.Wrench", Ps3IsoJob.Patch) };
        tools.Add(isPart ? Job(T("Join parts"), "Icon.Combine", Ps3IsoJob.Join) : Job(T("Split"), "Icon.Split", Ps3IsoJob.Split));
        if (item.IsEncrypted != false && !isPart) tools.Add(Job(T("Decrypt"), "Icon.LockOpen", Ps3IsoJob.Decrypt));
        actions.Add(LibraryAction.Menu(T("ISO tools"), "Icon.Disc3", tools));
    }

    /// <summary>Starts an installed package, or installs it first.</summary>
    private static async Task PlayPackageAsync(Ps3LibraryItem item)
    {
        if (await EmulatorLauncher.RequireAsync(ConsoleId.PS3) is null) return;
        string game = "%RPCS3_GAMEID%:" + item.Id;
        if (IsInstalled(item.Id)) { await EmulatorLauncher.PlayAsync(ConsoleId.PS3, game); return; }

        string? choice = await AppHost.Dialogs.ChooseAsync(T("Install the package in RPCS3"),
            T($"{item.Title} has to be installed first. Games from the PlayStation Store also need their license, a file with the extension .rap. Close RPCS3 when it has finished installing."),
            new DialogChoice("cancel", T("Cancel")), new DialogChoice("without", T("Install without license")), new DialogChoice("license", T("Choose license file"), IsPrimary: true));
        string? license = null;
        if (choice is not ("without" or "license") || (choice == "license"
            && (license = await AppHost.Files.OpenFileAsync(T("License file"), "ps3.rap", new FileType(T("License files"), "*.rap"))) is null))
            return;
        if (!await EmulatorLauncher.RunAsync(ConsoleId.PS3, T($"Install {item.Title}"), "--installpkg", item.Path)) return;
        if (license is not null && !await EmulatorLauncher.RunAsync(ConsoleId.PS3, T($"Install the license of {item.Title}"), "--installpkg", license)) return;
        if (IsInstalled(item.Id)) await EmulatorLauncher.PlayAsync(ConsoleId.PS3, game);
        else
            await AppHost.Dialogs.MessageAsync(T("Package not installed"),
                T($"RPCS3 has no game with the ID {item.Id}. An update or add-on may be installed, but only its game can be started."));

        static bool IsInstalled(string id) => EmulatorLauncher.StorageFolder(ConsoleId.PS3) is { } storage && Directory.Exists(Path.Combine(storage, "dev_hdd0", "game", id));
    }

    /// <summary>Mounts an image, starts it, and ejects it when RPCS3 is closed.</summary>
    private static async Task PlayImageAsync(Ps3LibraryItem item)
    {
        if (await EmulatorLauncher.RequireAsync(ConsoleId.PS3) is not { } emulator) return;
        AppHost.Toasts.Info(T($"Mounting {Path.GetFileName(item.Path)}"));
        var disc = await Task.Run(() => DiscMounter.MountAsync(item.Path, Operation.None));
        var started = DateTime.Now.AddSeconds(-1);
        try { await EmulatorLauncher.PlayAsync(ConsoleId.PS3, disc.Folder); }
        finally { _ = EjectLaterAsync(disc, emulator, started); }
    }

    private static async Task EjectLaterAsync(MountedDisc disc, Emulator emulator, DateTime started)
    {
        try
        {
            string name = Path.GetFileNameWithoutExtension(EmulatorLauncher.ProgramOf(emulator));
            await Task.Run(async () =>
            {
                foreach (var process in Process.GetProcessesByName(name))
                    using (process) if (process.StartTime >= started) await process.WaitForExitAsync();
                await DiscMounter.EjectAsync(disc);
            });
        }
        catch (Exception ex) { AppLog.Error($"{disc.Image} is still mounted", ex); }
    }

    private static async Task OpenRpcs3Async()
    {
        if (await EmulatorLauncher.RequireAsync(ConsoleId.PS3) is { } emulator) EmulatorLauncher.Open(emulator);
    }

    /// <summary>All files of a backup: the parts of a split image, or a CUE sheet with its tracks.</summary>
    private static IReadOnlyList<string> FilesOf(Ps3LibraryItem item)
    {
        if (item.Kind != Ps3BackupKind.Image) return [item.Path];
        if (SplitFiles.IsPart(item.Path)) return SplitFiles.PartsOf(item.Path);
        return FileNames.HasExtension(item.Path, ".cue") ? [item.Path, .. Core.Discs.CueSheet.Load(item.Path).Files] : [item.Path];
    }

    private static string ParametersOf(Ps3LibraryItem item)
        => Path.Combine(item.Path, item.Kind == Ps3BackupKind.Installed ? "" : item.Platform == ConsoleId.PSP ? "PSP_GAME" : "PS3_GAME", "PARAM.SFO");

    // --- Backups for and on the console ---

    /// <summary>Folder in which webMAN MOD looks for this kind of backup. Null when the console cannot use it from a folder.</summary>
    internal static string? RemoteFolderOf(Ps3LibraryItem item) => (item.Kind, item.Platform) switch
    {
        (Ps3BackupKind.Package, ConsoleId.PS3) => "packages",
        (Ps3BackupKind.Folder, ConsoleId.PS3) => "GAMES",
        (Ps3BackupKind.Image, _) when item.Group == Ps3LibraryItem.OtherDiscs => null,
        (Ps3BackupKind.Image, ConsoleId.PS3) => "PS3ISO",
        (Ps3BackupKind.Image, ConsoleId.PS2) => "PS2ISO",
        (Ps3BackupKind.Image, ConsoleId.PS1) => "PSXISO",
        (Ps3BackupKind.Image, ConsoleId.PSP) => "PSPISO",
        _ => null,
    };

    private static async Task UploadAsync(Ps3LibraryItem item, string folderName)
    {
        if (await Ps3Console.RequireAddressAsync() is not { } address) return;
        string folder = "/dev_hdd0/" + folderName;
        var sources = FilesOf(item);
        if (await AppHost.Dialogs.AskTextAsync(T("Copy to the PS3"),
            T($"{item.Title} has a size of {ByteSize.Format(item.Size)}. Files with the same name on the console are replaced. A USB drive is /dev_usb000/{folderName}. With FAT32 it only takes files up to 4 GB."),
            folder, T("Copy"), validate: t => t.StartsWith("/dev_", StringComparison.Ordinal) && t.Length > 6 ? null : T($"Enter a folder such as {folder}.")) is not { } entered) return;
        string target = RemotePath.Clean(entered);
        _ = AppHost.Activity.RunAsync(new ActivityItem { Title = T($"Copy {item.Title} to the PS3"), Icon = "Icon.HardDriveUpload", Detail = target }, async operation =>
        {
            await using var ftp = await ConsoleFtp.ConnectAsync(address, operation.Token);
            await ftp.CreateFolderAsync(target, operation.Token);
            for (int i = 0; i < sources.Count; i++)
            {
                string remote = RemotePath.Combine(target, Path.GetFileName(Path.TrimEndingDirectorySeparator(sources[i])));
                var part = operation.Part((double)i / sources.Count, (double)(i + 1) / sources.Count);
                if (Directory.Exists(sources[i])) await ftp.UploadFolderAsync(sources[i], remote, part);
                else await ftp.UploadFileAsync(sources[i], remote, part);
            }
            return null;
        });
    }

    private static List<LibraryAction> RemoteActions(Ps3LibraryItem item)
    {
        var actions = new List<LibraryAction>();
        switch (item.Kind)
        {
            case Ps3BackupKind.Package:
                actions.Add(new(T("Install on the PS3"), "Icon.PackagePlus", _ => InstallAsync(item)) { IsPrimary = true });
                break;
            case Ps3BackupKind.Installed when !item.IsOnServer:
                actions.Add(new(T("Start on the PS3"), "Icon.Play", _ => SendAsync(T($"Start {item.Title}"), WebManCommands.PlayInstalled(item.Id))) { IsPrimary = true });
                break;
            default:
                actions.Add(new(T("Mount and play"), "Icon.Play", _ => MountAsync(item.Title, item.File!.WebPath, item.IsOnServer, play: true)) { IsPrimary = true });
                actions.Add(new(T("Mount"), "Icon.Disc3", _ => MountAsync(item.Title, item.File!.WebPath, item.IsOnServer, play: false)) { IsButton = true });
                break;
        }
        actions.Add(new(T("Copy to computer"), "Icon.HardDriveDownload", _ => DownloadAsync(item)) { IsButton = true, StartsGroup = true });
        if (item.Id.Length > 0) actions.Add(CopyIdAction());
        actions.Add(new(T("Copy path"), "Icon.Clipboard", async _ => { if (await SystemClipboard.SetTextAsync(item.Path)) AppHost.Toasts.Info(T("The path was copied.")); }));
        return actions;
    }

    /// <summary>Mounts a backup. On a network server it cannot be started with the same command, so a second one follows.</summary>
    private static async Task MountAsync(string title, string path, bool isOnServer, bool play)
    {
        if (await Ps3Console.RequireAddressAsync() is not { } address) return;
        if (!play || isOnServer)
        {
            if (!await Ps3Console.SendAsync(address, T($"Mount {title}"), c => c.SendAsync(WebManCommands.Mount(path), CancellationToken.None, takesLong: true)) || !play) return;
            await Ps3Console.SendAsync(address, T($"Start {title}"), c => c.SendAsync(WebManCommands.Play, CancellationToken.None));
        }
        else await Ps3Console.SendAsync(address, T($"Start {title}"), c => c.SendAsync(WebManCommands.MountAndPlay(path), CancellationToken.None, takesLong: true));
    }

    /// <summary>Mounts a backup of this computer that the running server shares.</summary>
    private static async Task MountSharedAsync(Ps3LibraryItem item)
    {
        if (await Ps3Console.RequireAddressAsync() is not { } address) return;
        string? path;
        using (var client = new WebManClient(address.Host, Ps3Console.WebPort)) path = await Ps3Server.Current.FindOnConsoleAsync(client, item.Path);
        if (path is null)
        {
            await AppHost.Dialogs.MessageAsync(T("The PS3 does not see this backup"),
                T("The backup is not in a shared folder, or webMAN MOD has no network server with the address of this computer. Both are shown on the page \"Share with the PS3\"."));
            return;
        }
        await MountAsync(item.Title, path, isOnServer: true, play: false);
    }

    private static async Task InstallAsync(Ps3LibraryItem item)
    {
        if (await AppHost.Dialogs.ConfirmAsync(T("Install on the PS3"), T($"{Path.GetFileName(item.Path)} will be installed on the console."), T("Install")))
            await SendAsync(T($"Installation of {item.Title}"), WebManCommands.InstallPackage(item.File!.WebPath));
    }

    private static async Task SendAsync(string title, string path)
    {
        if (await Ps3Console.RequireAddressAsync() is { } address) await Ps3Console.SendAsync(address, title, c => c.SendAsync(path, CancellationToken.None, takesLong: true));
    }

    private static async Task DownloadAsync(Ps3LibraryItem item)
    {
        if (await AppHost.Files.OpenFolderAsync(T("Copy to folder"), "copy") is not { } folder) return;
        string target = Path.Combine(folder, FileNames.Clean(item.File!.Name));
        bool exists = File.Exists(target) || Directory.Exists(target);
        if (exists && !await AppHost.Dialogs.ConfirmAsync(T("Replace backup"), T($"{Path.GetFileName(target)} is already in {folder}."), T("Replace"))) return;
        _ = AppHost.Activity.RunAsync(new ActivityItem { Title = T($"Copy {item.Title} from the PS3"), Icon = "Icon.HardDriveDownload", Detail = folder },
            async operation => await item.Remote!.DownloadAsync(item.File, folder, operation));
    }

    private static Func<LibraryEntry, Task> Do(Action action) => _ =>
    {
        action();
        return Task.CompletedTask;
    };
}
