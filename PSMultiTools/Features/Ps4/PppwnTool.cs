using System.Net.NetworkInformation;
using System.Text.RegularExpressions;
using System.Runtime.Versioning;
using Microsoft.Win32;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.External;
using PSMultiTools.Tools;
using PSMultiTools.Services;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps4;

/// <summary>One firmware group of pppwn with its number and the names of its stage files.</summary>
internal sealed record PppwnFirmware(string Label, string Fw, string Stage1, string Stage2)
{
    public override string ToString() => Label;
}

/// <summary>
/// Runs the external program pppwn, which exploits a PS4 over a direct network connection. The program stays as it is;
/// this page only builds its arguments, shows its log and stops it. Stop is the Cancel button of the job.
/// </summary>
public sealed class PppwnTool : FormTool
{
    private const string Download = "https://npcap.com/#download";
    private static string NotOnFreeBsd => T("pppwn does not run on FreeBSD, because its Linux layer does not show the network adapters to it.");

    private static readonly IReadOnlyList<PppwnFirmware> Firmwares =
    [
        new("7.50 / 7.51 / 7.55", "750", "ToF-stage1-750.bin", "ToF-stage2-750.bin"),
        new("8.00 / 8.01 / 8.03", "800", "ToF-stage1-800.bin", "ToF-stage2-800.bin"),
        new("8.50 / 8.52", "850", "ToF-stage1-850.bin", "ToF-stage2-850.bin"),
        new("9.00", "900", "SiS-stage1-900.bin", "SiS-stage2-900.bin"),
        new("9.03 / 9.04", "903", "ToF-stage1-903.bin", "ToF-stage2-903.bin"),
        new("9.50 / 9.51 / 9.60", "950", "SiS-stage1-950.bin", "SiS-stage2-950.bin"),
        new("10.00 / 10.01", "1000", "SiS-stage1-1000.bin", "SiS-stage2-1000.bin"),
        new("10.50 / 10.70 / 10.71", "1050", "ToF-stage1-1050.bin", "ToF-stage2-1050.bin"),
        new("11.00", "1100", "SiS-stage1-1100.bin", "SiS-stage2-1100.bin"),
    ];

    private readonly ChoiceField adapter;
    private readonly ChoiceField firmware = new(T("PS4 firmware"), Firmwares.Select(f => new Choice(f.Label, f)), -1) { IsRequired = true, Help = T("The firmware that is running on the PS4 now.") };
    private readonly CheckField autoRetry = new(T("Retry until it works")) { Help = T("Starts again on its own after a failed attempt.") };
    private readonly NumberField timeout = new(T("Timeout for the PS4 answer in seconds"), 0, 600, 0) { Help = T("0 means no timeout. The wait for the first PADI packet is not counted, so pppwn can start before the PS4.") };
    private readonly NumberField waitAfterPin = new(T("Wait after the first CPU pinning round in seconds"), 0, 120, 1) { Help = T("20 seconds can improve stability. See pull request 1 of SiSTR0.") };
    private readonly NumberField groomDelay = new(T("Groom delay (1 to 4097)"), 1, 4097, 4) { Help = T("Wait of 1 ms every N rounds while the heap is groomed. Too small a value can cause a kernel panic. 4097 means no wait.") };
    private readonly NumberField bufferSize = new(T("PCAP buffer size in bytes"), 0, 1 << 24, 0) { Help = T("0 uses the default. A smaller value, such as 10240, saves memory on weak computers but may drop packets.") };
    private readonly CheckField noWaitPadi = new(T("Do not wait for a second PADI")) { Help = T("pppwn waits for two PADI requests by default, which improves stability. Turn this on to wait for only one.") };
    private readonly CheckField realSleep = new(T("Use the CPU for exact waits")) { Help = T("Only needed if the exploit runs too slowly.") };
    private readonly CheckField custom = new(T("Use custom files for Stage 1 and Stage 2"));
    private readonly FileField stage1 = new(T("Stage 1 payload"), new FileType(T("BIN files"), "*.bin")) { DialogKey = "ps4.pppwn.stage" };
    private readonly FileField stage2 = new(T("Stage 2 payload"), new FileType(T("BIN files"), "*.bin")) { DialogKey = "ps4.pppwn.stage" };
    private readonly NoteField noNetwork = new(T("No network adapter of type Ethernet was found. Connect the PS4 with a cable to a wired adapter of this computer."), NoteKind.Warning) { IsVisible = false };

    public PppwnTool()
    {
        RunLabel = T("Start PPPwn");
        adapter = new ChoiceField(T("Ethernet adapter"), ReadAdapters(), 0) { IsRequired = true, Help = T("The wired adapter the PS4 is connected to.") };
        AddSection(T("Connection"), new NoteField(NotOnFreeBsd, NoteKind.Warning) { IsVisible = FreeBsd.IsHost }, adapter, firmware, noNetwork);
        AddSection(T("Options"), autoRetry, timeout, waitAfterPin, groomDelay, bufferSize, noWaitPadi, realSleep);

        var customFiles = AddSection(T("Custom files for Stage 1 and Stage 2"), custom, stage1, stage2);
        stage1.IsVisible = stage2.IsVisible = false;
        custom.Changed += on => { stage1.IsVisible = stage2.IsVisible = on; };

        AddSection("GoldHEN", new NoteField(T("GoldHEN is the payload that most games need. Copy it to a USB drive and load it on the PS4 after the exploit.")),
            new ButtonField(T("Copy the bundled goldhen.bin to a folder"), "Icon.Copy", CopyGoldHenAsync),
            new ButtonField(T("Download the newest GoldHEN to a folder"), "Icon.Download", DownloadGoldHenAsync));
    }

    protected override string JobTitle => T("Running pppwn");

    public override void UseFiles(IReadOnlyList<string> files) { }

    protected override async Task<string?> ValidateAsync()
    {
        if (FreeBsd.IsHost) return NotOnFreeBsd;
        if (!Pppwn.Exists) return T($"The program {Path.GetFileName(Pppwn.Path)} is missing. Put it into {Path.GetDirectoryName(Pppwn.Path)}.");
        if (custom.IsChecked)
        {
            if (stage1.Check() is { } e1) return e1;
            if (stage2.Check() is { } e2) return e2;
            if (stage1.IsEmpty || stage2.IsEmpty) return T("Choose the files for Stage 1 and Stage 2, or turn off the custom files.");
        }
        else if (MissingStageFiles() is { Count: > 0 } missing)
            return T($"The Stage 1 and Stage 2 files for firmware {firmware.ValueAs<PppwnFirmware>().Label} are missing: {ListOf(missing)}. They are part of the full release and belong in {AppPaths.Tool("PS4", "stage1")} and {AppPaths.Tool("PS4", "stage2")}.");

        if (OperatingSystem.IsWindows() && !HasNpcap())
        {
            if (!await AppHost.Dialogs.ConfirmAsync(T("Npcap is missing"), T("pppwn needs the packet driver Npcap on Windows. It is not installed."), T("Open the download page"), T("Cancel")))
                return "";
            SystemOpen.Url(Download);
            return T("Install Npcap and start pppwn again.");
        }
        if (!OperatingSystem.IsWindows() && !Environment.IsPrivilegedProcess)
            return OperatingSystem.IsMacOS() ? T("pppwn needs administrator rights to use the network adapter. Start PS Multi Tools with sudo.") : T("pppwn needs root rights to use the network adapter. Start PS Multi Tools with sudo.");
        return null;
    }

    protected override async Task<ToolResult?> ExecuteAsync(Operation operation)
    {
        var fw = firmware.ValueAs<PppwnFirmware>();
        var (one, two) = custom.IsChecked ? (stage1.Value, stage2.Value) : (AppPaths.Tool("PS4", "stage1", fw.Stage1), AppPaths.Tool("PS4", "stage2", fw.Stage2));
        var arguments = new List<string> { "--interface", InterfaceName(adapter.ValueAs<NetworkAdapter>().Id), "--fw", fw.Fw, "--stage1", one, "--stage2", two };
        if (autoRetry.IsChecked) arguments.Add("--auto-retry");
        if (timeout.Number is > 0) arguments.AddRange(["--timeout", timeout.Value.ToString(System.Globalization.CultureInfo.InvariantCulture)]);
        if (waitAfterPin.Number is not null) arguments.AddRange(["--wait-after-pin", waitAfterPin.Value.ToString(System.Globalization.CultureInfo.InvariantCulture)]);
        if (groomDelay.Number is not null) arguments.AddRange(["--groom-delay", groomDelay.Value.ToString(System.Globalization.CultureInfo.InvariantCulture)]);
        if (bufferSize.Number is > 0) arguments.AddRange(["--buffer-size", bufferSize.Value.ToString(System.Globalization.CultureInfo.InvariantCulture)]);
        if (noWaitPadi.IsChecked) arguments.Add("--no-wait-padi");
        if (realSleep.IsChecked) arguments.Add("--real-sleep");

        operation.Begin(T("Waiting for the PS4. Open the network connection on the PS4 now."));
        var run = await Pppwn.RunAsync(arguments, operation).ConfigureAwait(false);
        bool done = run.Output.Contains("Done", StringComparison.OrdinalIgnoreCase) || run.Succeeded;
        return new ToolResult(done ? T("pppwn finished. Load GoldHEN on the PS4 now.") : T($"pppwn stopped. {run.LastLine}")) { IsWarning = !done };
    }

    private static ExternalTool Pppwn => ExternalTool.Bundled("pppwn");

    /// <summary>Windows needs the device name of the adapter, Linux and macOS the plain name (eth0, en0).</summary>
    private static string InterfaceName(string id) => OperatingSystem.IsWindows() ? $@"\Device\NPF_{id}" : id;

    private IReadOnlyList<Choice> ReadAdapters()
    {
        var found = NetworkAdapter.All();
        noNetwork.IsVisible = found.Count == 0;
        return [.. found.Select(a => new Choice(a.Label, a, a.Help))];
    }

    private IReadOnlyList<string> MissingStageFiles()
    {
        var fw = firmware.Selected?.Value as PppwnFirmware ?? Firmwares[0];
        return [.. new[] { ("stage1", fw.Stage1), ("stage2", fw.Stage2) }.Where(f => !File.Exists(AppPaths.Tool("PS4", f.Item1, f.Item2))).Select(f => f.Item2)];
    }

    private async Task CopyGoldHenAsync()
    {
        var source = ExternalTool.WindowsOnly("PS4/goldhen.bin");
        if (!File.Exists(source.Path)) { await AppHost.Dialogs.MessageAsync(T("goldhen.bin is missing"), T($"The bundled file is not there. It belongs in {Path.GetDirectoryName(source.Path)}.")); return; }
        if (await AppHost.Files.OpenFolderAsync(T("Copy goldhen.bin to a USB drive"), "ps4.goldhen") is not { } folder) return;
        await AppHost.Activity.RunAsync(new ActivityItem { Title = T("Copy goldhen.bin"), Icon = "Icon.Copy", Detail = folder }, operation => Task.FromResult<string?>(FileCopy.CopyInto([source.Path], folder, operation)));
    }

    private async Task DownloadGoldHenAsync()
    {
        var entry = Core.Downloads.DownloadCatalog.Current.For(Core.Consoles.ConsoleId.PS4).FirstOrDefault(e => e.Title == "GoldHEN" && e.Repo is not null);
        if (entry is null) { await AppHost.Dialogs.MessageAsync(T("No source"), T("The newest GoldHEN is not in the download list. Use the Downloads tab of the PS4.")); return; }
        if (await AppHost.Files.OpenFolderAsync(T("Download GoldHEN to a USB drive"), "ps4.goldhen") is not { } folder) return;
        var resolved = await Core.Downloads.DownloadResolver.ResolveAsync(entry, Core.Downloads.DownloadCatalog.MirrorAddress, CancellationToken.None);
        await AppHost.Downloads.StartAsync(new DownloadRequest(resolved.Url, "GoldHEN") { Folder = folder, Sha256 = resolved.Sha256 });
    }

    [SupportedOSPlatform("windows")]
    private static bool HasNpcap()
    {
        foreach (string path in (string[])[@"SOFTWARE\WOW6432Node\Npcap", @"SOFTWARE\Npcap"])
            using (var key = Registry.LocalMachine.OpenSubKey(path))
                if (key is not null) return true;
        return File.Exists(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), "Npcap", "wpcap.dll"))
            || File.Exists(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), "wpcap.dll"));
    }
}

/// <summary>A network adapter for the choice list.</summary>
internal sealed partial record NetworkAdapter(string Name, string Description, string Id, bool IsConnected)
{
    /// <summary>Linux and macOS have no description and repeat the name.</summary>
    public string Label => Description.Length == 0 || Description == Name ? Name : $"{Name} ({Description})";

    public string Help => IsConnected ? T("A cable is connected.") : T("No cable is connected.");

    /// <summary>Adapters of virtual machines and other programs. The cable of the console is never there.</summary>
    private bool IsVirtual => new[] { "virtual", "host-only", "hyper-v", "docker", "veth", "virbr", "bridge", "bluetooth" }.Any(w => $"{Name} {Description}".Contains(w, StringComparison.OrdinalIgnoreCase));

    public override string ToString() => Label;

    /// <summary>The wired adapters of this computer.</summary>
    public static IReadOnlyList<NetworkAdapter> All()
    {
        try
        {
            return [.. NetworkInterface.GetAllNetworkInterfaces()
                .Where(n => n.NetworkInterfaceType is NetworkInterfaceType.Ethernet or NetworkInterfaceType.FastEthernetT or NetworkInterfaceType.GigabitEthernet)
                .Where(n => !OperatingSystem.IsWindows() || !IsPartOfWindows(n))
                .Select(n => new NetworkAdapter(n.Name, n.Description, n.Id, n.OperationalStatus == OperationalStatus.Up))
                .OrderBy(a => a.IsVirtual).ThenByDescending(a => a.IsConnected).ThenBy(a => a.Name, StringComparer.CurrentCultureIgnoreCase)];
        }
        catch (NetworkInformationException) { return []; }
    }

    /// <summary>Windows also reports the layers of its drivers, such as "Ethernet-QoS Packet Scheduler-0000", and adapters that are not plugged in or have no address.</summary>
    private static bool IsPartOfWindows(NetworkInterface adapter) => adapter.OperationalStatus == OperationalStatus.NotPresent || adapter.GetPhysicalAddress().GetAddressBytes().Length == 0
        || LayerNumber().IsMatch(adapter.Name);

    [GeneratedRegex(@"-\d{4}$")]
    private static partial Regex LayerNumber();
}
