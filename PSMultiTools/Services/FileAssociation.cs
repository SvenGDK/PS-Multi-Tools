using System.Runtime.InteropServices;
using System.Runtime.Versioning;
using System.Security;
using Microsoft.Win32;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.External;

namespace PSMultiTools.Services;

/// <summary>
/// Opens .pkg files with this program by a double click. Only the current user is affected.
/// On macOS the program bundle already declares its file types.
/// </summary>
public static partial class FileAssociation
{
    private const string Extension = ".pkg";
    private const string TypeName = "PSMultiTools.Package";
    private const string MimeType = "application/x-playstation-package";
    private const string DesktopFile = "ps-multi-tools-files.desktop";

    public static bool IsSupported => OperatingSystem.IsWindows() || OperatingSystem.IsLinux();

    public static bool IsActive => OperatingSystem.IsWindows() ? IsActiveOnWindows(Registry.CurrentUser) : OperatingSystem.IsLinux() && File.Exists(Path.Combine(DataHome, "applications", DesktopFile));

    /// <summary>Turns the association on or off. Runs on a worker thread.</summary>
    public static async Task SetAsync(bool active)
    {
        string program = Environment.ProcessPath ?? throw new UserException(T("The path of the program is unknown."));
        if (OperatingSystem.IsWindows())
        {
            if (active) RegisterOnWindows(Registry.CurrentUser, program);
            else UnregisterOnWindows(Registry.CurrentUser);
            SHChangeNotify(0x08000000, 0, 0, 0);
        }
        else if (OperatingSystem.IsLinux())
        {
            if (active) RegisterOnLinux(DataHome, program);
            else UnregisterOnLinux(DataHome);
            await RefreshLinuxAsync(active).ConfigureAwait(false);
        }
    }

    [SupportedOSPlatform("windows")]
    internal static bool IsActiveOnWindows(RegistryKey user)
    {
        using var key = user.OpenSubKey($@"Software\Classes\{TypeName}\shell\open\command");
        return key?.GetValue(null) is string command && command.Contains(Environment.ProcessPath ?? "?", StringComparison.OrdinalIgnoreCase);
    }

    [SupportedOSPlatform("windows")]
    internal static void RegisterOnWindows(RegistryKey user, string program)
    {
        using (var type = user.CreateSubKey($@"Software\Classes\{TypeName}"))
        {
            type.SetValue(null, T("PlayStation package"));
            using var icon = type.CreateSubKey("DefaultIcon");
            icon.SetValue(null, $"\"{program}\",0");
            using var command = type.CreateSubKey(@"shell\open\command");
            command.SetValue(null, $"\"{program}\" \"%1\"");
        }
        using var extension = user.CreateSubKey($@"Software\Classes\{Extension}");
        extension.SetValue(null, TypeName);
        // Without this entry Windows does not offer the program when the user has chosen another one before.
        using var offered = extension.CreateSubKey("OpenWithProgids");
        offered.SetValue(TypeName, "");
    }

    [SupportedOSPlatform("windows")]
    internal static void UnregisterOnWindows(RegistryKey user)
    {
        using (var extension = user.OpenSubKey($@"Software\Classes\{Extension}", writable: true))
        {
            if (extension?.GetValue(null) as string == TypeName) extension.DeleteValue("", throwOnMissingValue: false);
            using var offered = extension?.OpenSubKey("OpenWithProgids", writable: true);
            offered?.DeleteValue(TypeName, throwOnMissingValue: false);
        }
        user.DeleteSubKeyTree($@"Software\Classes\{TypeName}", throwOnMissingSubKey: false);
    }

    internal static void RegisterOnLinux(string dataHome, string program)
    {
        OutputFile.WriteAllText(Path.Combine(dataHome, "mime", "packages", "ps-multi-tools.xml"), $"""
            <?xml version="1.0" encoding="UTF-8"?>
            <mime-info xmlns="http://www.freedesktop.org/standards/shared-mime-info">
              <mime-type type="{MimeType}">
                <comment>{SecurityElement.Escape(T("PlayStation package"))}</comment>
                <glob pattern="*{Extension}" weight="60"/>
              </mime-type>
            </mime-info>

            """);
        OutputFile.WriteAllText(Path.Combine(dataHome, "applications", DesktopFile), $"""
            [Desktop Entry]
            Type=Application
            Name=PS Multi Tools
            Exec="{program}" %F
            Icon=ps-multi-tools
            Terminal=false
            NoDisplay=true
            MimeType={MimeType};

            """);
    }

    internal static void UnregisterOnLinux(string dataHome)
    {
        File.Delete(Path.Combine(dataHome, "mime", "packages", "ps-multi-tools.xml"));
        File.Delete(Path.Combine(dataHome, "applications", DesktopFile));
    }

    private static string DataHome => Environment.GetEnvironmentVariable("XDG_DATA_HOME") is { Length: > 0 } folder && Path.IsPathRooted(folder) ? folder
        : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".local", "share");

    /// <summary>The databases of the desktop are renewed by small programs that every desktop has. A missing one is no error.</summary>
    private static async Task RefreshLinuxAsync(bool active)
    {
        (string Program, string[] Arguments)[] steps =
        [
            ("update-mime-database", [Path.Combine(DataHome, "mime")]),
            ("update-desktop-database", [Path.Combine(DataHome, "applications")]),
            ("xdg-mime", ["default", DesktopFile, MimeType]),
        ];
        foreach (var (program, arguments) in active ? steps : steps[..2])
            if (ExternalTool.OnSystem(program) is { } tool) await tool.RunAsync(arguments, Operation.None, new ToolRunOptions { WorkingDirectory = DataHome }).ConfigureAwait(false);
    }

    [LibraryImport("shell32.dll")]
    private static partial void SHChangeNotify(int eventId, uint flags, nint item1, nint item2);
}
