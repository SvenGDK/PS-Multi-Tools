using System.Diagnostics;
using System.Globalization;
using System.Text.Json;
using PSMultiTools.Core.External;

namespace PSMultiTools.Core.Psx.Drives;

/// <summary>Drives of Linux from lsblk. Without this program /sys/block and /proc/mounts give the same facts.</summary>
public sealed class LinuxDriveSystem : IDriveSystem
{
    private static readonly string[] SystemFolders = ["/", "/boot", "/boot/efi", "/usr", "/var", "/home", "[SWAP]"];
    private static readonly string[] Ignored = ["loop", "ram", "zram", "dm-", "md", "sr", "fd"];

    public IReadOnlyList<PhysicalDrive> List()
    {
        if (ExternalTool.OnSystem("lsblk") is { } lsblk)
        {
            var run = Run(lsblk.Path, "--json", "--bytes", "--output", "NAME,TYPE,SIZE,VENDOR,MODEL,SERIAL,TRAN,MOUNTPOINT");
            if (run is not null) return Parse(run);
        }
        return ReadSysfs("/sys/block", File.ReadAllLines("/proc/mounts").Concat(File.Exists("/proc/swaps") ? File.ReadAllLines("/proc/swaps") : []));
    }

    public IRawDrive Open(PhysicalDrive drive, bool writable) => new RawDrive(drive.Path, writable);

    /// <summary>Reads the JSON text of lsblk.</summary>
    internal static IReadOnlyList<PhysicalDrive> Parse(string json)
    {
        using var document = JsonDocument.Parse(json);
        var drives = new List<PhysicalDrive>();
        foreach (var device in document.RootElement.GetProperty("blockdevices").EnumerateArray())
        {
            string name = Text(device, "name");
            long size = long.TryParse(Text(device, "size"), NumberStyles.None, CultureInfo.InvariantCulture, out long bytes) ? bytes : 0;
            if (Text(device, "type") != "disk" || IsIgnored(name) || IsUnusedNetworkDevice(name, size)) continue;
            var mounts = new List<string>();
            CollectMounts(device, mounts);
            drives.Add(Create(name, size, $"{Text(device, "vendor")} {Text(device, "model")}".Trim(), Text(device, "serial"), Text(device, "tran"), mounts, HasChildren(device)));
        }
        return drives;
    }

    /// <summary>The same facts without lsblk.</summary>
    internal static IReadOnlyList<PhysicalDrive> ReadSysfs(string root, IEnumerable<string> mountLines)
    {
        var mounts = mountLines.Select(l => l.Split([' ', '\t'], StringSplitOptions.RemoveEmptyEntries)).Where(p => p.Length > 1 && p[0].StartsWith("/dev/", StringComparison.Ordinal))
            .Select(p => (Device: p[0]["/dev/".Length..], Folder: p[1] == "partition" || p[1] == "file" ? "[SWAP]" : p[1])).ToList();
        var drives = new List<PhysicalDrive>();
        foreach (string folder in Directory.EnumerateDirectories(root).Order(StringComparer.Ordinal))
        {
            string name = Path.GetFileName(folder);
            long size = long.TryParse(Value(folder, "size"), NumberStyles.None, CultureInfo.InvariantCulture, out long sectors) ? sectors * 512 : 0;
            if (IsIgnored(name) || IsUnusedNetworkDevice(name, size)) continue;
            string[] parts = [.. Directory.EnumerateDirectories(folder, name + "*").Select(d => Path.GetFileName(d)!)];
            // Encrypted and logical volumes on top of a partition are listed as its holders.
            bool held = parts.Append("").Any(p => Directory.Exists(Path.Combine(folder, p, "holders")) && Directory.EnumerateFileSystemEntries(Path.Combine(folder, p, "holders")).Any());
            string[] used = [.. mounts.Where(m => m.Device == name || parts.Contains(m.Device)).Select(m => m.Folder), .. held ? (string[])[T("logical volume")] : []];
            drives.Add(Create(name, size, $"{Value(folder, "device/vendor")} {Value(folder, "device/model")}".Trim(), Value(folder, "device/serial"), "", used, parts.Length > 0));
        }
        return drives;
    }

    private static PhysicalDrive Create(string name, long size, string model, string serial, string transport, IReadOnlyList<string> mounts, bool hasPartitions) => new()
    {
        Path = "/dev/" + name,
        Name = name,
        Model = model.Length > 0 ? model : name.StartsWith("nbd", StringComparison.Ordinal) ? T("Network block device") : "",
        Serial = serial,
        Size = size,
        Connection = name.StartsWith("nbd", StringComparison.Ordinal) ? DriveConnection.Network : transport switch
        {
            "usb" => DriveConnection.Usb,
            "sata" or "ata" or "sas" => DriveConnection.Sata,
            "nvme" => DriveConnection.Nvme,
            "iscsi" => DriveConnection.Network,
            _ when name.StartsWith("mmcblk", StringComparison.Ordinal) => DriveConnection.Card,
            _ when name.StartsWith("nvme", StringComparison.Ordinal) => DriveConnection.Nvme,
            _ when name.StartsWith("vd", StringComparison.Ordinal) => DriveConnection.Virtual,
            _ => DriveConnection.Unknown,
        },
        IsSystem = mounts.Any(m => SystemFolders.Contains(m)),
        Volumes = [.. mounts.Distinct()],
        HasForeignPartitions = hasPartitions,
    };

    private static bool IsIgnored(string name) => Array.Exists(Ignored, i => name.StartsWith(i, StringComparison.Ordinal));

    /// <summary>The network driver creates sixteen devices of size 0 that wait for a connection.</summary>
    private static bool IsUnusedNetworkDevice(string name, long size) => size == 0 && name.StartsWith("nbd", StringComparison.Ordinal);

    private static bool HasChildren(JsonElement device) => device.TryGetProperty("children", out var children) && children.GetArrayLength() > 0;

    private static void CollectMounts(JsonElement device, List<string> mounts)
    {
        if (Text(device, "mountpoint") is { Length: > 0 } folder) mounts.Add(folder);
        if (!HasChildren(device)) return;
        foreach (var child in device.GetProperty("children").EnumerateArray()) CollectMounts(child, mounts);
    }

    /// <summary>lsblk writes numbers as text in older versions.</summary>
    private static string Text(JsonElement device, string key) => !device.TryGetProperty(key, out var value) ? "" : value.ValueKind switch
    {
        JsonValueKind.String => value.GetString()!.Trim(),
        JsonValueKind.Number => value.GetRawText(),
        _ => "",
    };

    private static string Value(string folder, string name)
    {
        string file = Path.Combine(folder, name);
        try { return File.Exists(file) ? File.ReadAllText(file).Trim() : ""; }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { return ""; }
    }

    /// <summary>Output of a small system program, or null when it failed.</summary>
    internal static string? Run(string program, params string[] arguments)
    {
        var start = new ProcessStartInfo(program) { RedirectStandardOutput = true, RedirectStandardError = true, UseShellExecute = false };
        foreach (string argument in arguments) start.ArgumentList.Add(argument);
        try
        {
            using var process = Process.Start(start);
            if (process is null) return null;
            process.ErrorDataReceived += (_, _) => { };
            process.BeginErrorReadLine();
            string text = process.StandardOutput.ReadToEnd();
            process.WaitForExit();
            return process.ExitCode == 0 ? text : null;
        }
        catch (System.ComponentModel.Win32Exception ex)
        {
            App.AppLog.Error($"{program} could not be started", ex);
            return null;
        }
    }
}
