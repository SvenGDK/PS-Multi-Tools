using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;

namespace PSMultiTools.Features.Emulators;

/// <summary>Folders of the user in which emulators keep their data.</summary>
internal sealed record SystemFolders(string Home, string Documents, string LocalData, string RoamingData, bool IsWindows, bool IsMac)
{
    public static SystemFolders Current { get; } = new(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments),
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
        OperatingSystem.IsWindows(), OperatingSystem.IsMacOS());

    public string MacData => Path.Combine(Home, "Library", "Application Support");

    public string LinuxConfig => Environment.GetEnvironmentVariable("XDG_CONFIG_HOME") is { Length: > 0 } own ? own : Path.Combine(Home, ".config");

    public string LinuxData => Environment.GetEnvironmentVariable("XDG_DATA_HOME") is { Length: > 0 } own ? own : Path.Combine(Home, ".local", "share");
}

/// <summary>Finds the settings, BIOS files and installed games of an emulator. The rules are those of the emulators themselves.</summary>
internal static class EmulatorFolders
{
    private const int Ps1BiosSize = 512 << 10;
    private const int Ps2BiosMinimum = 4 << 20;
    private const int Ps2BiosMaximum = 8 << 20;

    /// <summary>PCSX2 up to version 1.6 has other options and keeps its files next to the program when it is started with "--portable".</summary>
    public static bool IsOldPcsx2(string program)
        => Path.GetFileNameWithoutExtension(program).ToLowerInvariant() is "pcsx2" or "pcsx2x64" or "pcsx2x64-avx2" && !program.Contains(".app", StringComparison.OrdinalIgnoreCase);

    /// <summary>Folder with the settings.</summary>
    public static string Data(string emulator, string program, SystemFolders system)
    {
        string own = Path.GetDirectoryName(program)!;
        bool HasFile(string name) => File.Exists(Path.Combine(own, name));
        switch (emulator)
        {
            case "PCSX2":
                if (IsOldPcsx2(program)) return own;
                if (HasFile("portable.txt")) return Path.GetFullPath(Path.Combine(own, File.ReadAllText(Path.Combine(own, "portable.txt")).Trim()));
                if (HasFile("portable.ini")) return own;
                return Path.Combine(system.IsWindows ? system.Documents : system.IsMac ? system.MacData : system.LinuxConfig, "PCSX2");
            case "DuckStation":
                if (HasFile("portable.txt") || HasFile("settings.ini")) return own;
                if (system.IsWindows) return Path.Combine(system.Documents, "DuckStation") is var old && Directory.Exists(old) ? old : Path.Combine(system.LocalData, "DuckStation");
                return system.IsMac ? Path.Combine(system.MacData, "DuckStation") : Path.Combine(system.LinuxData, "duckstation");
            case "RPCS3":
                if (Directory.Exists(Path.Combine(own, "portable"))) return Path.Combine(own, "portable");
                return system.IsWindows ? own : Path.Combine(system.IsMac ? system.MacData : system.LinuxConfig, "rpcs3");
            case "Vita3K":
                if (Directory.Exists(Path.Combine(own, "portable"))) return Path.Combine(own, "portable");
                if (system.IsWindows || HasFile("config.yml")) return own;
                return system.IsMac ? Path.Combine(system.MacData, "Vita3K", "Vita3K") : Path.Combine(system.LinuxConfig, "Vita3K");
            default: return own;
        }
    }

    public static string Bios(string emulator, string program, SystemFolders system)
    {
        string data = Data(emulator, program, system);
        var (file, section, key) = emulator == "DuckStation" ? ("settings.ini", "BIOS", "SearchDirectory") : (Path.Combine("inis", "PCSX2.ini"), "Folders", "Bios");
        string? chosen = emulator == "ePSXe" ? null : ReadIni(Path.Combine(data, file), section, key);
        return Path.GetFullPath(Path.Combine(data, chosen is { Length: > 0 } ? chosen : "bios"));
    }

    /// <summary>Where installed games are: dev_hdd0 of RPCS3 or ux0 of Vita3K are in this folder.</summary>
    public static string Storage(string emulator, string program, SystemFolders system)
    {
        string data = Data(emulator, program, system);
        if (emulator != "Vita3K") return data;
        if (ReadYaml(Path.Combine(data, "config.yml"), "pref-path") is { Length: > 0 } chosen) return chosen;
        if (Path.GetFileName(data) == "portable") return Path.Combine(data, "fs");
        return system.IsWindows ? Path.Combine(system.RoamingData, "Vita3K", "Vita3K") : system.IsMac ? data : Path.Combine(system.LinuxData, "Vita3K", "Vita3K");
    }

    /// <summary>BIOS files of a folder.</summary>
    public static IReadOnlyList<string> BiosFiles(string folder, ConsoleId console)
    {
        if (!Directory.Exists(folder)) return [];
        var files = new DirectoryInfo(folder).EnumerateFiles("*", FileNames.TopFiles);
        return [.. files.Where(f => FileNames.HasExtension(f.Name, ".bin", ".rom", ".rom0") || LooksLikeBios(f.Size, console)).Select(f => f.FullName)];
    }

    /// <summary>The size tells whether a file can be a BIOS. DuckStation also takes the PS1 part of a PS2 BIOS.</summary>
    public static bool LooksLikeBios(long size, ConsoleId console) => console == ConsoleId.PS1 ? size is Ps1BiosSize or Ps2BiosMinimum : size is >= Ps2BiosMinimum and <= Ps2BiosMaximum;

    /// <summary>False when RPCS3 has no PS3 firmware yet.</summary>
    public static bool HasPs3Firmware(string storage) => Directory.Exists(Path.Combine(storage, "dev_flash", "sys", "external"));

    public static bool HasVitaFirmware(string storage) => File.Exists(Path.Combine(storage, "os0", "kd", "registry.db0"));

    /// <summary>The fonts are a separate package. Many games need them.</summary>
    public static bool HasVitaFonts(string storage) => File.Exists(Path.Combine(storage, "sa0", "data", "font", "pvf", "ltn0.pvf"));

    /// <summary>True when the first start of Vita3K with its questions is done.</summary>
    public static bool IsVitaSetUp(string data) => ReadYaml(Path.Combine(data, "config.yml"), "initial-setup") == "true";

    private static string? ReadIni(string file, string section, string key)
    {
        try { return File.Exists(file) ? IniFile.Load(file)[section, key] : null; }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { return null; }
    }

    /// <summary>A value of a simple "key: value" file, without quotes.</summary>
    private static string? ReadYaml(string file, string key)
    {
        try
        {
            string start = key + ":";
            return !File.Exists(file) ? null : File.ReadLines(file).FirstOrDefault(l => l.StartsWith(start, StringComparison.Ordinal))?[start.Length..].Trim().Trim('"', '\'');
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { return null; }
    }
}
