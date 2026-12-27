using System.Text;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Classics;

/// <summary>
/// An emulator for PS1, PS2 or PSP games in the form of an unpacked PS4 application. These files are not part of PS Multi Tools.
/// </summary>
public sealed class ClassicEmulator
{
    public const string Ps1Name = "ps1hd", PspName = "psphd", JakName = "Jak v2", RogueName = "Rogue v1";
    private const string Ps2Compiler = "ps2-emu-compiler.self", Ps1Bios = "assets/PS1HD/bios";
    private readonly Lazy<byte[]> program;

    private ClassicEmulator(ClassicConsole console, string folder)
    {
        (Console, Folder) = (console, folder);
        program = new Lazy<byte[]>(() => File.ReadAllBytes(Path.Combine(folder, "eboot.bin")));
    }

    public ClassicConsole Console { get; }

    public string Folder { get; }

    /// <summary>Name of the folder, for example "Jak v2".</summary>
    public string Name => Path.GetFileName(Path.TrimEndingDirectorySeparator(Folder));

    /// <summary>The place for the emulators in the Tools folder.</summary>
    public static string DefaultFolder => AppPaths.Tool("PS4", "emus");

    /// <summary>Folder names the program looks for.</summary>
    public static string NamesOf(ClassicConsole console) => console switch { ClassicConsole.Ps1 => Ps1Name, ClassicConsole.Psp => PspName, _ => AnyOf([JakName, RogueName]) };

    /// <summary>
    /// The emulators for a console. <paramref name="folder"/> may be the folder of one emulator, the folder that contains them, or a Tools folder of an earlier version.
    /// </summary>
    public static IReadOnlyList<ClassicEmulator> Find(ClassicConsole console, string? folder = null)
    {
        folder = string.IsNullOrWhiteSpace(folder) ? DefaultFolder : folder;
        foreach (string place in new[] { folder, Path.Combine(folder, "emus"), Path.Combine(folder, "PS4", "emus"), Path.Combine(folder, "Tools", "PS4", "emus") })
        {
            if (!Directory.Exists(place)) continue;
            if (Matches(console, place)) return [new ClassicEmulator(console, place)];
            string[] order = [JakName, RogueName];
            var found = Directory.EnumerateDirectories(place, "*", FileNames.TopFiles).Where(f => Matches(console, f)).Select(f => new ClassicEmulator(console, f))
                .OrderBy(e => Array.IndexOf(order, e.Name) is >= 0 and var i ? i : order.Length).ThenBy(e => e.Name, StringComparer.OrdinalIgnoreCase).ToList();
            if (found.Count > 0) return found;
        }
        return [];
    }

    /// <summary>True when the program of the emulator contains the option, for example "--switch-disc-reset". Unknown options stop the emulator at the start.</summary>
    public bool Knows(string option)
    {
        byte[] wanted = Encoding.ASCII.GetBytes(option);
        var data = program.Value.AsSpan();
        for (int at; (at = data.IndexOf(wanted)) >= 0; data = data[(at + wanted.Length)..])
            if (at + wanted.Length == data.Length || !(char.IsAsciiLetterOrDigit((char)data[at + wanted.Length]) || data[at + wanted.Length] == '-')) return true;
        return false;
    }

    /// <summary>A picture of the emulator application, for example "icon0.png", or null.</summary>
    public byte[]? ReadPicture(string name)
    {
        string path = Path.Combine(Folder, "sce_sys", name);
        return File.Exists(path) ? File.ReadAllBytes(path) : null;
    }

    private static bool Matches(ClassicConsole console, string folder)
    {
        if (!File.Exists(Path.Combine(folder, "eboot.bin"))) return false;
        return console switch
        {
            ClassicConsole.Ps1 => Directory.Exists(Path.Combine(folder, Ps1Bios)),
            ClassicConsole.Ps2 => File.Exists(Path.Combine(folder, Ps2Compiler)),
            _ => Directory.Exists(Path.Combine(folder, "assets", "PSPHD")),
        };
    }
}
