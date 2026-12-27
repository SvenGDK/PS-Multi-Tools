using System.Collections.ObjectModel;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Library;
using PSMultiTools.Core.Net;
using PSMultiTools.Core.Packages;
using PSMultiTools.Core.Ps5;
using PSMultiTools.Features.Shared;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Ps5Network;

/// <summary>A button with an explanation.</summary>
public sealed record QuickAction(string Title, string Text, string Icon, string Button, IAsyncRelayCommand Command);

/// <summary>Reads data of a PS5 and its disc, and runs small actions: kstuff, firmware spoofer, error history, pages of websrv.</summary>
public sealed partial class StatusTool : ToolViewModel
{
    public StatusTool() => Actions =
    [
        new(T("Turn kstuff off or on"), T("Sends kstuff-toggle.elf to the ELF loader. Send it again to change back."), "Icon.Zap", T("Send"), ToggleKstuffCommand),
        new(T("Show the highest firmware version"),
            T("Sends spoof.elf to the ELF loader, so discs that ask for newer firmware can be installed. Then eject the disc and insert it again. Send spoof.elf again to change back."),
            "Icon.CircleArrowUp", T("Send"), SpoofCommand),
        new(T("Clear the error history"), T("Deletes the list in Settings, System, System Software, Error History over FTP."), "Icon.Trash", T("Clear"), ClearErrorsCommand),
        new(T("websrv start page"), T("Opens the page of the websrv payload that starts homebrew and games."), "Icon.ExternalLink", T("Open"), OpenStartPageCommand),
        new(T("websrv file browser"), T("Shows the files of the PS5 in your browser, read-only."), "Icon.FolderTree", T("Open"), OpenFileBrowserCommand),
    ];

    public ConsoleAddressField Address { get; } = ConsoleAddressField.Payload(ConsoleId.PS5);

    public IReadOnlyList<QuickAction> Actions { get; }

    /// <summary>Model, serial number, versions and temperatures.</summary>
    public ObservableCollection<DetailRow> Console { get; } = [];

    [ObservableProperty]
    public partial bool HasConsole { get; private set; }

    public ObservableCollection<DetailRow> Disc { get; } = [];

    [ObservableProperty]
    public partial bool HasDisc { get; private set; }

    /// <summary>Port of the shell server. Only tests use another one.</summary>
    internal int ShellPort { get; set; } = ShellClient.Port;

    public override void OnShown() => Address.Refresh();

    [RelayCommand]
    private async Task ReadConsoleAsync()
    {
        if (!Address.IsComplete()) return;
        string host = Address.Host.Trim(), authId = "";
        ConsoleStatus? status = null;
        await RunJobAsync(T("Read the console data"), async operation =>
        {
            operation.Begin(T("Connecting to the shell server"));
            using var shell = await ShellClient.ConnectAsync(host, operation.Token, ShellPort);
            status = ShellClient.ParseStatus(shell.Greeting);
            operation.Begin(T("Reading the AuthID"));
            authId = await shell.RunAsync("authid", operation.Token);
            return null;
        });
        if (status is null) return;
        Fill(Console, (T("Model"), status.Model), (T("Serial number"), status.Serial), (T("System software"), status.Software), (T("Temperature of the chip"), status.SocTemperature),
            (T("Temperature of the processor"), status.CpuTemperature), (T("Processor clock"), status.CpuFrequency), (T("AuthID of the shell"), authId));
        HasConsole = Console.Count > 0;
    }

    [RelayCommand]
    private async Task ReadDiscAsync()
    {
        if (!Address.IsComplete()) return;
        DiscInfo? disc = null;
        await RunJobAsync(T("Read the disc"), async operation =>
        {
            await using var ftp = await ConsoleFtp.ConnectToAnyAsync(Address.Address, operation.Token);
            operation.Begin(T("Reading the disc information"));
            disc = await DiscInfo.ReadAsync(ftp, operation.Token);
            return null;
        });
        if (disc is null) return;
        Fill(Disc, (T("Master data ID"), disc.MasterDataId), (T("Role"), disc.Role), (T("Disc"), disc.Total.Length > 0 ? T($"{disc.Number} of {disc.Total}") : disc.Number),
            (T("Master version"), disc.MasterVersion), (T("Publishing tools"), VersionText(disc.PubToolsVersion)), (T("Required system software"), VersionText(disc.RequiredSoftware)));
        HasDisc = Disc.Count > 0;
    }

    [RelayCommand]
    private Task ToggleKstuffAsync() => SendAsync(BundledPayload.KstuffToggle, T("kstuff was turned off or on. Send the payload again to change back."));

    [RelayCommand]
    private Task SpoofAsync() => SendAsync(BundledPayload.Spoofer, T("The PS5 shows the highest firmware version now. Eject the disc and insert it again to install it. Send the payload again to change back."));

    [RelayCommand]
    private async Task ClearErrorsAsync()
    {
        if (!Address.IsComplete()) return;
        IReadOnlyList<FtpEntry>? files = null;
        await RunJobAsync(T("Read the error history"), async operation =>
        {
            await using var ftp = await ConsoleFtp.ConnectToAnyAsync(Address.Address, operation.Token);
            files = await ErrorHistory.ListAsync(ftp, operation.Token);
            return files.Count == 0 ? new ToolResult(T("The error history is already empty.")) : null;
        });
        if (files is null || files.Count == 0) return;
        string text = T(files.Count, $"{files.Count} file in {ErrorHistory.RemoteFolder} on the PS5 at {Address.Host} will be deleted.", $"{files.Count} files in {ErrorHistory.RemoteFolder} on the PS5 at {Address.Host} will be deleted.");
        if (!await AppHost.Dialogs.ConfirmAsync(T("Clear the error history"), text, T("Clear"), dangerous: true)) return;
        await RunJobAsync(T("Clear the error history", "name of a running job"), async operation =>
        {
            await using var ftp = await ConsoleFtp.ConnectToAnyAsync(Address.Address, operation.Token);
            int count = await ErrorHistory.ClearAsync(ftp, operation.Token);
            return new ToolResult(T(count, $"The error history was cleared. {count} entry was deleted.", $"The error history was cleared. {count} entries were deleted."));
        });
    }

    [RelayCommand]
    private Task OpenStartPageAsync() => OpenPageAsync("/");

    [RelayCommand]
    private Task OpenFileBrowserAsync() => OpenPageAsync("/fs/");

    private async Task OpenPageAsync(string path)
    {
        if (!Address.IsComplete()) return;
        if (await WebsrvPages.OpenAsync(Address.Host.Trim(), path) is { } problem) Result = new ToolResult(problem) { IsError = true };
    }

    private async Task SendAsync(BundledPayload payload, string message)
    {
        if (!Address.IsComplete() || await payload.FindAsync() is not { } file) return;
        string host = Address.Host.Trim();
        int port = Address.PortNumber;
        await RunJobAsync(T($"Send {payload.Name}"), async operation =>
        {
            string path = file.Length > 0 ? file : await PayloadStore.GetAsync(payload.Repo!, payload.Asset!, operation);
            string answer = await PayloadSender.SendFileAsync(host, port, path, operation);
            if (answer.Length > 0) operation.Log(answer);
            return new ToolResult(message);
        });
    }

    /// <summary>"08.00 (0x0800000000000000)". Values with another format stay as they are.</summary>
    private static string VersionText(string value) => value.StartsWith("0x", StringComparison.OrdinalIgnoreCase) && Ps5ParamInfo.FirmwareText(value) is { Length: > 0 } text ? $"{text} ({value})" : value;

    private static void Fill(ObservableCollection<DetailRow> rows, params (string Label, string Value)[] values)
    {
        rows.Clear();
        foreach (var (label, value) in values) if (value.Length > 0) rows.Add(new DetailRow(label, value));
    }
}
