using System.Runtime.Versioning;
using Microsoft.Win32;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.External;

namespace PSMultiTools.Core.MemoryCards;

/// <summary>What the computer needs before it can use the memory card adaptor.</summary>
public enum AdaptorSetup
{
    Ready,

    /// <summary>Windows: the driver is not installed.</summary>
    DriverMissing,

    /// <summary>Linux: normal users have no access to the adaptor.</summary>
    AccessRuleMissing,

    /// <summary>FreeBSD: its Linux layer has no access to USB devices.</summary>
    NotAvailable,
}

/// <summary>Driver of the PS3 memory card adaptor on Windows and the access rule on Linux.</summary>
public static class AdaptorDriver
{
    private const string Device = "VID_054C&PID_02EA";

    /// <summary>Rule for Linux that allows all users to use the adaptor.</summary>
    public const string UdevRule = "SUBSYSTEM==\"usb\", ATTR{idVendor}==\"054c\", ATTR{idProduct}==\"02ea\", MODE=\"0666\"";

    public const string UdevFile = "/etc/udev/rules.d/60-ps3-memory-card-adaptor.rules";

    private static string DriverFolder => AppPaths.Tool("PS3MCADriver");

    /// <summary>Checks the driver without using the adaptor.</summary>
    public static AdaptorSetup Check()
    {
        if (OperatingSystem.IsWindows()) return HasWindowsDriver() ? AdaptorSetup.Ready : AdaptorSetup.DriverMissing;
        if (FreeBsd.IsHost) return AdaptorSetup.NotAvailable;
        if (OperatingSystem.IsLinux()) return HasAccessRule() ? AdaptorSetup.Ready : AdaptorSetup.AccessRuleMissing;
        return AdaptorSetup.Ready;
    }

    /// <summary>Starts the installer of the driver. Windows asks for administrator rights.</summary>
    /// <returns>False when the user refused.</returns>
    public static async Task<bool> InstallAsync(CancellationToken token)
    {
        if (!OperatingSystem.IsWindows()) throw new UserException(T("The driver is only needed on Windows."));
        var installer = ExternalTool.At(Path.Combine(DriverFolder, Environment.Is64BitOperatingSystem ? "dpinst64.exe" : "dpinst32.exe"));
        int? code = await installer.RunElevatedAsync([], token).ConfigureAwait(false);
        if (code is null) return false;
        // The highest byte is 0x80 when a driver could not be installed, 0x40 when a restart is needed.
        if (((uint)code & 0x80000000) != 0) throw new UserException(T("The driver could not be installed. Disconnect the adaptor and try again."));
        return true;
    }

    /// <summary>
    /// False when ps3mca-tool cannot start. It is a 32-bit program and loads libusb0.dll, which comes with the driver. Without the file Windows would show its own error window.
    /// </summary>
    internal static bool HasLibrary
    {
        get
        {
            if (!OperatingSystem.IsWindows()) return true;
            string system = Environment.GetFolderPath(Environment.Is64BitOperatingSystem ? Environment.SpecialFolder.SystemX86 : Environment.SpecialFolder.System);
            return File.Exists(Path.Combine(system, "libusb0.dll")) || File.Exists(AppPaths.Tool("libusb0.dll"));
        }
    }

    [SupportedOSPlatform("windows")]
    private static bool HasWindowsDriver()
    {
        if (!HasLibrary) return false;
        try
        {
            // When the adaptor was connected before, Windows knows which driver it uses.
            using var device = Registry.LocalMachine.OpenSubKey($@"SYSTEM\CurrentControlSet\Enum\USB\{Device}");
            if (device is null) return true;
            foreach (string name in device.GetSubKeyNames())
            {
                using var instance = device.OpenSubKey(name);
                if (instance?.GetValue("Service") is string { Length: > 0 }) return true;
            }
            return false;
        }
        catch (Exception ex) when (ex is System.Security.SecurityException or UnauthorizedAccessException or IOException) { return true; }
    }

    private static bool HasAccessRule()
    {
        if (Environment.IsPrivilegedProcess) return true;
        foreach (string folder in new[] { "/etc/udev/rules.d", "/usr/lib/udev/rules.d", "/lib/udev/rules.d" })
        {
            try
            {
                if (Directory.Exists(folder) && Directory.EnumerateFiles(folder, "*.rules").Any(f => File.ReadAllText(f).Contains("02ea", StringComparison.OrdinalIgnoreCase))) return true;
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { /* Rules that cannot be read do not help here. */ }
        }
        return false;
    }
}
