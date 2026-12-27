using Avalonia.Media.Imaging;
using Avalonia.Platform;
using PSMultiTools.Core.Consoles;

namespace PSMultiTools.Tools;

/// <summary>Name and picture of a console.</summary>
public sealed class ConsoleInfo
{
    private readonly Lazy<Bitmap> picture;
    private readonly string description;

    private ConsoleInfo(ConsoleId id, string name, string fullName, string description, string file)
    {
        (Id, Name, FullName, this.description) = (id, name, fullName, description);
        picture = new Lazy<Bitmap>(() => new Bitmap(AssetLoader.Open(new Uri($"avares://PSMultiTools/Assets/Consoles/{file}.png"))));
    }

    public ConsoleId Id { get; }
    public string Name { get; }
    public string FullName { get; }
    public string Description => T(description);
    public Bitmap Picture => picture.Value;

    public static IReadOnlyList<ConsoleInfo> All { get; } =
    [
        new(ConsoleId.PS1, "PS1", "PlayStation", Mark("Backups, disc image tools and homebrew"), "ps1"),
        new(ConsoleId.PS2, "PS2", "PlayStation 2", Mark("Backups, disc image tools, memory cards and homebrew"), "ps2"),
        new(ConsoleId.PSX, "PSX DVR", "PSX (DESR)", Mark("Install games and homebrew on the internal drive"), "psx"),
        new(ConsoleId.PS3, "PS3", "PlayStation 3", Mark("Backups, ISO and package tools, webMAN MOD"), "ps3"),
        new(ConsoleId.PS4, "PS4", "PlayStation 4", Mark("Packages, payloads and homebrew"), "ps4"),
        new(ConsoleId.PS5, "PS5", "PlayStation 5", Mark("Backups, packages, payloads and console tools"), "ps5"),
        new(ConsoleId.PSP, "PSP", "PlayStation Portable", Mark("Backups, CSO and PBP tools, homebrew"), "psp"),
        new(ConsoleId.Vita, "PS Vita", "PlayStation Vita", Mark("Backups, packages and homebrew"), "psv"),
    ];

    public static ConsoleInfo Of(ConsoleId id) => All[(int)id];
}
