using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Discs;
using PSMultiTools.Core.External;

namespace PSMultiTools.Features.Emulators;

/// <summary>What an emulator needs besides its program before it can start a backup.</summary>
public enum EmulatorNeeds
{
    Nothing,
    Bios,
    Ps3Firmware,
    VitaFirmware,
}

/// <summary>An emulator that can start backups. The program itself is not part of PS Multi Tools.</summary>
public sealed class Emulator
{
    /// <summary>All known emulators. For consoles with more than one, the first that is installed is used until the user chooses.</summary>
    public static IReadOnlyList<Emulator> All { get; } =
    [
        new("DuckStation", ConsoleId.PS1, "https://www.duckstation.org")
        {
            Description = Mark("Plays BIN/CUE, ISO and CHD."), Needs = EmulatorNeeds.Bios, OldFolder = "DuckStation", MacApp = "DuckStation",
            WindowsPrograms = ["duckstation-qt-x64-ReleaseLTCG.exe", "duckstation-qt-x64-ReleaseLTCG-SSE2.exe", "duckstation-qt.exe"],
            LinuxPrograms = ["duckstation-qt", "duckstation", "org.duckstation.DuckStation"],
            Arguments = (_, file, more) => ["-batch", .. more, "--", file],
        },
        new("ePSXe", ConsoleId.PS1, "https://www.epsxe.com")
        {
            Description = Mark("Plays BIN and ISO."), Needs = EmulatorNeeds.Bios, OldFolder = "ePSXe", MacApp = "ePSXe",
            WindowsPrograms = ["ePSXe.exe"], LinuxPrograms = ["epsxe", "epsxe_x64"],
            Arguments = (_, file, more) => ["-nogui", .. more, "-loadbin", DataFile(file)],
        },
        new("PCSX2", ConsoleId.PS2, "https://pcsx2.net")
        {
            Description = Mark("Plays ISO, CSO, ZSO and BIN/CUE."), Needs = EmulatorNeeds.Bios, OldFolder = "PCSX2", MacApp = "PCSX2",
            WindowsPrograms = ["pcsx2-qt.exe", "pcsx2-qtx64-avx2.exe", "pcsx2-qtx64.exe", "pcsx2x64-avx2.exe", "pcsx2x64.exe", "pcsx2.exe"],
            LinuxPrograms = ["pcsx2-qt", "net.pcsx2.PCSX2", "PCSX2"],
            Arguments = (program, file, more) => EmulatorFolders.IsOldPcsx2(program) ? [file, "--nogui", "--fullboot", "--portable", .. more] : ["-nogui", .. more, "--", file],
        },
        new("RPCS3", ConsoleId.PS3, "https://rpcs3.net")
        {
            Description = Mark("Plays game folders and installed packages."), Needs = EmulatorNeeds.Ps3Firmware, OldFolder = "rpcs3", MacApp = "RPCS3",
            WindowsPrograms = ["rpcs3.exe"], LinuxPrograms = ["rpcs3", "net.rpcs3.RPCS3"],
            Arguments = (_, file, more) => ["--no-gui", .. more, file],
        },
        new("shadPS4", ConsoleId.PS4, "https://shadps4.net")
        {
            Description = Mark("Plays extracted game folders."), OldFolder = "shadPS4", MacApp = "shadPS4",
            WindowsPrograms = ["shadPS4.exe", "shadPS4QtLauncher.exe"], LinuxPrograms = ["shadps4", "net.shadps4.shadPS4", "shadPS4QtLauncher"],
            Arguments = (_, file, more) => [.. more, "-g", BootFile(file)],
        },
        new("psOff", ConsoleId.PS4, "https://github.com/SysRay/psOff_public")
        {
            Description = Mark("Plays extracted game folders. No longer developed, Windows only."), OldFolder = "psOff",
            WindowsPrograms = ["psoff.exe"], LinuxPrograms = [],
            Arguments = (_, file, more) => [.. more, "--file", BootFile(file)],
        },
        new("PPSSPP", ConsoleId.PSP, "https://www.ppsspp.org")
        {
            Description = Mark("Plays ISO, CSO, PBP and game folders."), OldFolder = "ppsspp", MacApp = "PPSSPPSDL",
            WindowsPrograms = ["PPSSPPWindows64.exe", "PPSSPPWindowsARM64.exe", "PPSSPPWindows.exe"], LinuxPrograms = ["ppsspp", "PPSSPPSDL", "PPSSPPQt", "org.ppsspp.PPSSPP"],
            Arguments = (_, file, more) => [.. more, file],
        },
        new("Vita3K", ConsoleId.Vita, "https://vita3k.org")
        {
            Description = Mark("Plays game folders and installed packages."), Needs = EmulatorNeeds.VitaFirmware, OldFolder = "vita3k", MacApp = "Vita3K",
            WindowsPrograms = ["Vita3K.exe"], LinuxPrograms = ["Vita3K", "vita3k", "org.vita3k.Vita3K"],
            Arguments = (_, file, more) => [.. more, file],
        },
    ];

    private Emulator(string name, ConsoleId console, string page) => (Name, Console, Page) = (name, console, page);

    /// <summary>Also the name in the settings.</summary>
    public string Name { get; }

    public ConsoleId Console { get; }

    /// <summary>Web page with the downloads.</summary>
    public string Page { get; }

    public required string Description { get => T(field); init; }

    public EmulatorNeeds Needs { get; init; }

    /// <summary>Folder below "Emulators" next to the program, as in earlier versions.</summary>
    public required string OldFolder { get; init; }

    /// <summary>Known file names, newest first.</summary>
    public required string[] WindowsPrograms { get; init; }

    public required string[] LinuxPrograms { get; init; }

    public string? MacApp { get; init; }

    /// <summary>Program, backup and more options as argument list.</summary>
    public required Func<string, string, string[], IReadOnlyList<string>> Arguments { get; init; }

    /// <summary>The chosen program, or an installation that was found. Null when there is none.</summary>
    public string? Program => AppHost.Settings.Emulators.GetValueOrDefault(Name) is { Length: > 0 } chosen && ProgramFile(chosen) is not null ? chosen : FindInstalled();

    public bool IsAvailable => Program is not null;

    public static IReadOnlyList<Emulator> For(ConsoleId console) => [.. All.Where(e => e.Console == console)];

    /// <summary>The emulator that starts the backups of a console: the choice of the user, otherwise the first that is available.</summary>
    public static Emulator? InUse(ConsoleId console)
    {
        var available = For(console).Where(e => e.IsAvailable).ToList();
        string? wanted = AppHost.Settings.Values.GetValueOrDefault($"emulators.{console}");
        return available.FirstOrDefault(e => e.Name == wanted) ?? available.FirstOrDefault();
    }

    /// <summary>Remembers the program and uses this emulator from now on.</summary>
    public void Choose(string program) => AppHost.SettingsStore.Update(s =>
    {
        s.Emulators[Name] = program;
        s.Values[$"emulators.{Console}"] = Name;
    });

    /// <summary>Uses this emulator for its console.</summary>
    public void Use() => AppHost.SettingsStore.Update(s => s.Values[$"emulators.{Console}"] = Name);

    public void Forget() => AppHost.SettingsStore.Update(s => s.Emulators.Remove(Name));

    /// <summary>True when the name of a program belongs to this emulator.</summary>
    public bool Matches(string program) => Path.GetFileName(Path.TrimEndingDirectorySeparator(program)).Contains(Name, StringComparison.OrdinalIgnoreCase);

    /// <summary>The file to start: the path itself, or the program inside of a macOS app. Null when it does not exist.</summary>
    internal static string? ProgramFile(string path)
    {
        if (File.Exists(path)) return path;
        if (!Directory.Exists(path) || !FileNames.HasExtension(Path.TrimEndingDirectorySeparator(path), ".app")) return null;
        string folder = Path.Combine(path, "Contents", "MacOS"), name = Path.GetFileNameWithoutExtension(Path.TrimEndingDirectorySeparator(path));
        if (!Directory.Exists(folder)) return null;
        var files = Directory.GetFiles(folder);
        return files.FirstOrDefault(f => Path.GetFileName(f).Equals(name, StringComparison.OrdinalIgnoreCase)) ?? files.FirstOrDefault();
    }

    /// <summary>False in tests, so their result does not depend on the programs of the computer.</summary>
    internal static bool SearchSystem { get; set; } = true;

    private string? FindInstalled()
    {
        string old = Path.Combine(AppPaths.Emulators, OldFolder);
        if (!SearchSystem) return (OperatingSystem.IsWindows() ? WindowsPrograms : LinuxPrograms).Select(p => Path.Combine(old, p)).FirstOrDefault(File.Exists);
        if (OperatingSystem.IsWindows())
        {
            string[] roots = [old, .. new[] { Environment.SpecialFolder.ProgramFiles, Environment.SpecialFolder.ProgramFilesX86, Environment.SpecialFolder.LocalApplicationData }
                .Select(Environment.GetFolderPath).Where(f => f.Length > 0).SelectMany(f => new[] { Path.Combine(f, OldFolder), Path.Combine(f, "Programs", OldFolder) })];
            return roots.SelectMany(r => WindowsPrograms.Select(p => Path.Combine(r, p))).FirstOrDefault(File.Exists);
        }
        if (OperatingSystem.IsMacOS())
        {
            if (MacApp is null) return null;
            string[] roots = [old, "/Applications", Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Applications")];
            // Some projects offer a folder with a plain program instead of an app.
            return roots.Select(r => Path.Combine(r, MacApp + ".app")).FirstOrDefault(a => ProgramFile(a) is not null)
                ?? roots.Select(r => r == old ? r : Path.Combine(r, OldFolder)).SelectMany(r => LinuxPrograms.Select(p => Path.Combine(r, p))).FirstOrDefault(File.Exists);
        }
        return LinuxPrograms.Select(p => Path.Combine(old, p)).FirstOrDefault(File.Exists)
            ?? LinuxPrograms.Select(p => ExternalTool.OnSystem(p)?.Path).FirstOrDefault(p => p is not null)
            ?? LinuxPrograms.Select(p => Path.Combine("/var/lib/flatpak/exports/bin", p)).FirstOrDefault(File.Exists);
    }

    /// <summary>Emulators for the PS4 start the program of the game, not its folder.</summary>
    private static string BootFile(string path) => Directory.Exists(path) ? Path.Combine(path, "eboot.bin") : path;

    /// <summary>ePSXe opens the data file, not the sheet. It finds the sheet next to it.</summary>
    private static string DataFile(string path) => FileNames.HasExtension(path, ".cue") && CueSheet.Load(path).DataTrack is { } track ? track.File : path;
}
