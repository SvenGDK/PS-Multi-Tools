using System.Globalization;
using System.Text;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Discs;

namespace PSMultiTools.Core.Classics;

/// <summary>Ready-made settings for one PS2 game. Everything that does not exist is null.</summary>
/// <param name="Options">Lines for config-emu-ps4.txt.</param>
/// <param name="Script">Lua script with corrections.</param>
/// <param name="Ps3Settings">Settings of the PS2 emulator of the PS3 (binary).</param>
/// <param name="Widescreen">Lua script with a widescreen patch.</param>
public sealed record Ps2GameConfig(string? Options, string? Script, byte[]? Ps3Settings, string? Widescreen)
{
    public static Ps2GameConfig None { get; } = new(null, null, null, null);

    public bool IsEmpty => this == None;
}

/// <summary>
/// The configuration database for PS2 games: four disc images (UDF) in Tools/PS4/ps2-configs. Single files in the folders ps3 and widescreen win over them.
/// </summary>
public static class Ps2Configs
{
    private const string OptionsFile = "configs_txt.dat", ScriptFile = "configs_lua.dat", Ps3File = "configs_ps3.dat", WidescreenFile = "widescreen.dat";
    private const int MaxEntry = 4 << 20;

    public static string Folder => AppPaths.Tool("PS4", "ps2-configs");

    /// <summary>Database files that do not exist.</summary>
    public static IReadOnlyList<string> MissingFiles => [.. new[] { OptionsFile, ScriptFile, Ps3File, WidescreenFile }.Where(f => !File.Exists(Path.Combine(Folder, f)))];

    /// <param name="bootName">Name of the program on the disc: "SLUS_200.02".</param>
    /// <param name="crc">Checksum of the program, see <see cref="ClassicGame.Crc"/>.</param>
    public static Ps2GameConfig Find(string bootName, uint? crc)
    {
        string patch = crc?.ToString("X8", CultureInfo.InvariantCulture) + ".lua";
        return new Ps2GameConfig(
            bootName.Length > 0 ? Text(Entry(OptionsFile, bootName)) : null,
            bootName.Length > 0 ? Text(Entry(ScriptFile, bootName)) : null,
            bootName.Length > 0 ? Loose("ps3", bootName + ".CONFIG") ?? Entry(Ps3File, bootName + ".CONFIG") : null,
            crc is null ? null : Text(Loose("widescreen", patch) ?? Entry(WidescreenFile, patch)));
    }

    private static byte[]? Loose(string folder, string name)
    {
        string path = Path.Combine(Folder, folder, name);
        return File.Exists(path) ? File.ReadAllBytes(path) : null;
    }

    private static byte[]? Entry(string database, string name)
    {
        string path = Path.Combine(Folder, database);
        if (!File.Exists(path)) return null;
        // The ISO 9660 part of these images cuts the names.
        using var image = DiscImage.Open(path, preferUdf: true);
        return image.ReadFile(name, MaxEntry);
    }

    /// <summary>Text without byte order mark. Some entries of the database are empty.</summary>
    private static string? Text(byte[]? data)
    {
        if (data is null) return null;
        string text = Encoding.UTF8.GetString(data).TrimStart('\uFEFF');
        return string.IsNullOrWhiteSpace(text) ? null : text;
    }
}
