using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Downloads;
using PSMultiTools.Core.Install;
using PSMultiTools.Core.Net;
using PSMultiTools.Core.Ps5;
using PSMultiTools.Features.Shared;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps5Network;

/// <summary>Everything around the YouTube app with Y2JB: its data file, the update for USB, reinstalling the app and sending payloads.</summary>
public sealed class YouTubeTool : FormTool
{
    private enum Work { DataFile, UsbUpdate, Reinstall, EtaHen, OwnPayload, Lapse }

    private enum DataSource { Autoloader, Y2jb, OwnFile }

    private const string AutoloaderRepo = "itsPLK/ps5-y2jb-autoloader";

    /// <summary>The package on the download server of the project. The address of the server is not part of the source code.</summary>
    private const string PackagePath = "/ps5/hb/UP4381-PPSA01650_00-YOUTUBESIEA00000.pkg";

    private readonly ChoiceField task = new(T("What to do"),
    [
        new Choice(T("Replace download0.dat"), Work.DataFile, T("Copies the data file with Y2JB into the YouTube app. Close YouTube on the PS5 first.")),
        new Choice(T("Save y2jb_update.zip to a USB drive"), Work.UsbUpdate, T("Downloads the newest update of the Y2JB autoloader. Put the drive into the PS5 and start YouTube, which installs it.")),
        new Choice(T("Install YouTube again"), Work.Reinstall, T("Needs etaHEN with the Direct Package Installer V2 (toolbox, Services).")),
        new Choice(T("Send Lapse"), Work.Lapse, T("Start YouTube with Y2JB on the PS5 first and wait until it shows that it is waiting for a payload, and on which port.")),
        new Choice(T("Send etaHEN"), Work.EtaHen, T("Downloads the newest version from GitHub and sends it to the ELF loader. It is kept for the next time.")),
        new Choice(T("Send your own payload"), Work.OwnPayload, T("Sends a file to the ELF loader.")),
    ]);
    private readonly ConsoleAddressField ftp = ConsoleAddressField.Ftp(ConsoleId.PS5), loader = ConsoleAddressField.Payload(ConsoleId.PS5), host = ConsoleAddressField.HostOnly(ConsoleId.PS5);
    private readonly ConsoleAddressField lapsePort = ConsoleAddressField.Service(ConsoleId.PS5, T("Lapse port"), "ps5.youtube.lapse", PayloadFiles.Y2jbPort);
    private readonly TextField titleId = new(T("Title ID of YouTube"))
    {
        IsRequired = true, IsCode = true, MaxLength = 9, Text = UpdateBlocker.YouTubeId, Help = T("PPSA01650, PPSA01651 or PPSA01652, depending on the region of the app."), Validate = Checks.TitleId,
    };
    private readonly ChoiceField dataSource = new(T("Data file"),
    [
        new Choice(T("Newest Y2JB autoloader (itsPLK)"), DataSource.Autoloader, T("About 320 MB. It is downloaded once and kept.")),
        new Choice(T("Newest Y2JB (Gezine)"), DataSource.Y2jb, T("About 300 MB. It is downloaded once and kept. This version does not block YouTube updates.")),
        new Choice(T("Your own file"), DataSource.OwnFile),
    ]);
    private readonly FileField dataFile = new("download0.dat", new FileType(T("Data files"), "*.dat")) { IsRequired = true, DialogKey = "ps5.download0" };
    private readonly FileField payload = new(T("Payload"), new FileType(T("Payloads"), "*.elf", "*.bin", "*.js")) { IsRequired = true, DialogKey = "payloads" };
    private readonly FolderField drive = new(T("USB drive")) { IsRequired = true, MustExist = true, DialogKey = "ps5.usb", Help = T("Choose the drive itself, not a folder on it.") };
    private readonly TextField package = new(T("Address of the YouTube package")) { Placeholder = "https://", Validate = Checks.WebAddress };
    private readonly NoteField loaderNote = new(T("The ELF loader that the Y2JB autoloader starts only takes payloads from the PS5 itself. To send from this computer, add your own elfldr.elf to its autoload.txt."));
    private string payloadFile = "";

    public YouTubeTool()
    {
        AddSection(null, task, dataSource, dataFile, payload, drive, package, titleId);
        AddSection(T("Console"), ftp, loader, lapsePort, host, loaderNote);
        AddSection(T("Block updates"), new NoteField(T("YouTube must not update itself. Otherwise Y2JB is lost.")), new ButtonField(T("Block YouTube updates"), "Icon.Shield", OpenBlockerAsync));
        task.Changed += _ => ShowFields();
        dataSource.Changed += _ => ShowFields();
        ShowFields();
    }

    private Work Selected => task.ValueAs<Work>();

    protected override string JobTitle => Selected switch
    {
        Work.DataFile => T("Replace download0.dat", "name of a running job"),
        Work.UsbUpdate => T("Save y2jb_update.zip to a USB drive", "name of a running job"),
        Work.Reinstall => T("Install YouTube again", "name of a running job"),
        Work.Lapse => T("Send Lapse", "name of a running job"),
        Work.EtaHen => T("Send etaHEN", "name of a running job"),
        _ => T("Send your own payload", "name of a running job"),
    };

    public override void OnShown()
    {
        foreach (var field in new[] { ftp, loader, host, lapsePort }) field.Refresh();
        package.Help = DownloadServer.Address is null ? T("This build has no address for the download server. Enter the address of the package.")
            : T("Empty: the package on the download server of PS Multi Tools (US version PPSA01650).");
    }

    public override void UseFiles(IReadOnlyList<string> files)
    {
        if (dataFile.TryDrop(files[0])) (task.Selected, dataSource.Selected) = (task.Choices[0], dataSource.Choices[2]);
        else if (payload.TryDrop(files[0])) task.Select(Work.OwnPayload);
    }

    protected override async Task<string?> ValidateAsync()
    {
        switch (Selected)
        {
            case Work.DataFile:
                return await AppHost.Dialogs.ConfirmAsync(T("Replace download0.dat"), T($"The data file of {titleId.Value} on the PS5 at {ftp.Host} will be replaced. YouTube must be closed."), T("Replace")) ? null : "";
            case Work.UsbUpdate:
                payloadFile = Path.Combine(drive.Value, "y2jb_update.zip");
                return !File.Exists(payloadFile) || await AppHost.Dialogs.ConfirmAsync(T("Replace the update"), T($"{payloadFile} already exists."), T("Replace")) ? null : "";
            case Work.Reinstall when package.Value.Length == 0 && DownloadServer.Address is null:
                return T("Enter the address of the YouTube package.");
            case Work.Reinstall:
                return await AppHost.Dialogs.ConfirmAsync(T("Install YouTube again"), T($"The PS5 at {host.Host} will download and install the YouTube package."), T("Install")) ? null : "";
            case Work.Lapse:
                if (await BundledPayload.Lapse.FindAsync() is not { } lapse) return "";
                payloadFile = lapse;
                return null;
            default: return null;
        }
    }

    protected override async Task<ToolResult?> ExecuteAsync(Operation operation)
    {
        switch (Selected)
        {
            case Work.DataFile: return await ReplaceDataFileAsync(operation);
            case Work.UsbUpdate:
                var release = await DownloadResolver.LatestReleaseAsync(AutoloaderRepo, "y2jb_update.zip", operation.Token) ?? throw new UserException(T("The project has no y2jb_update.zip at the moment."));
                await PayloadStore.LoadAsync(new Uri(release.Url), payloadFile, release.Sha256, "y2jb_update.zip", operation);
                return new ToolResult(T($"y2jb_update.zip {release.Version} was saved.")) { OutputPath = payloadFile };
            case Work.Reinstall:
                var address = new Uri(package.Value.Length > 0 ? package.Value : DownloadServer.Address + PackagePath);
                await using (var installer = PackageInstaller.Create(host.Host.Trim(), new FoundInstaller(InstallerKind.EtaHen2), "")) await installer.InstallAsync(new InstallRequest(address, "YouTube"), operation);
                return new ToolResult(T("The PS5 is installing YouTube. The download list of the console shows the progress."));
            case Work.EtaHen:
                string etaHen = await PayloadStore.GetAsync("etaHEN/etaHEN", "etaHEN-*.bin", operation);
                return await SendAsync(etaHen, loader.PortNumber, operation);
            case Work.Lapse: return await SendAsync(payloadFile, lapsePort.PortNumber, operation);
            default: return await SendAsync(payload.Value, loader.PortNumber, operation);
        }
    }

    private async Task<ToolResult> ReplaceDataFileAsync(Operation operation)
    {
        string file = dataSource.ValueAs<DataSource>() switch
        {
            DataSource.Autoloader => await PayloadStore.GetAsync(AutoloaderRepo, "download0.dat", operation.Part(0, 0.5)),
            DataSource.Y2jb => await PayloadStore.GetAsync("Gezine/Y2JB", "Y2JB_download0_*.zip", operation.Part(0, 0.5)),
            _ => dataFile.Value,
        };
        await using var connection = await ConsoleFtp.ConnectAsync(ftp.Address, operation.Token);
        string id = titleId.Value.ToUpperInvariant(), remote = $"/user/download/{id}/download0.dat";
        if (!await connection.ExistsAsync($"/user/appmeta/{id}", operation.Token)) throw new UserException(T($"The app {id} is not installed on the PS5. Check the title ID, or install YouTube first."));
        await connection.UploadFileAsync(file, remote, dataSource.ValueAs<DataSource>() == DataSource.OwnFile ? operation : operation.Part(0.5, 1));
        operation.Log(T($"{remote} was replaced."));
        return new ToolResult(T("download0.dat was replaced. Start YouTube on the PS5."));
    }

    private async Task<ToolResult> SendAsync(string file, int port, Operation operation)
    {
        string answer = await PayloadSender.SendFileAsync(loader.Host, port, file, operation);
        if (answer.Length > 0) operation.Log(answer);
        return new ToolResult(T($"{Path.GetFileName(file)} was sent to port {port}."));
    }

    private Task OpenBlockerAsync()
    {
        string id = titleId.Value.ToUpperInvariant();
        AppHost.Navigator.OpenTool("ps5.app-database", tool => (tool as AppDatabaseTool)?.Use(UpdateBlocker.IsTitleId(id) ? id : UpdateBlocker.YouTubeId));
        return Task.CompletedTask;
    }

    private void ShowFields()
    {
        var now = Selected;
        RunLabel = now switch { Work.DataFile => T("Replace"), Work.UsbUpdate => T("Save"), Work.Reinstall => T("Install"), _ => T("Send") };
        dataSource.IsVisible = titleId.IsVisible = ftp.IsVisible = now == Work.DataFile;
        dataFile.IsVisible = now == Work.DataFile && dataSource.ValueAs<DataSource>() == DataSource.OwnFile;
        payload.IsVisible = now == Work.OwnPayload;
        drive.IsVisible = now == Work.UsbUpdate;
        package.IsVisible = host.IsVisible = now == Work.Reinstall;
        loader.IsVisible = loaderNote.IsVisible = now is Work.EtaHen or Work.OwnPayload;
        lapsePort.IsVisible = now == Work.Lapse;
        if (Sections.Count > 1) Sections[1].IsVisible = now != Work.UsbUpdate;
    }
}
