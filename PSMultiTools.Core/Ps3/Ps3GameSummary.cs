using PSMultiTools.Core.Common;
using PSMultiTools.Core.Formats;

namespace PSMultiTools.Core.Ps3;

/// <summary>What a page shows about a chosen game before it works with it.</summary>
/// <param name="Title">Title of the game, or the name of the file.</param>
/// <param name="TitleId">Title ID such as BLES01234, or "".</param>
/// <param name="Firmware">Lowest firmware as "4.40", or "".</param>
/// <param name="Size">Size of the image or folder.</param>
/// <param name="IsEncrypted">State of a disc image, null when it is not known.</param>
/// <param name="Cover">ICON0.PNG, or null.</param>
public sealed record Ps3GameSummary(string Title, string TitleId, string Firmware, long Size, bool? IsEncrypted, byte[]? Cover)
{
    /// <summary>Reads a disc image, the first part of a split image or a game folder. Null when it is no PS3 disc.</summary>
    public static Ps3GameSummary? Read(string path, CancellationToken token = default)
    {
        if (Directory.Exists(path))
        {
            if (Ps3GameFolder.Find(path) is not { } folder) return null;
            var parameters = Ps3GameFolder.ReadSfo(folder);
            string icon = Path.Combine(folder, "PS3_GAME", "ICON0.PNG");
            return Create(Ps3GameFolder.ReadTitle(folder), parameters, ByteSize.OfFolder(folder, token), null, File.Exists(icon) ? File.ReadAllBytes(icon) : null, folder);
        }
        if (!File.Exists(path)) return null;
        using var iso = Ps3Iso.Open(path);
        return iso.IsPs3 ? Create(iso.ReadTitle(), iso.ReadSfo(), iso.Data.Length, iso.IsEncrypted, iso.ReadIcon(), path) : null;
    }

    /// <summary>Second line on the page: "BLES01234, 7.98 GB, needs firmware 4.40, encrypted".</summary>
    public string Description => ListOf([TitleId, ByteSize.Format(Size), Firmware.Length > 0 ? T($"needs firmware {Firmware}") : "",
        IsEncrypted switch { true => T("encrypted"), false => T("decrypted"), _ => "" }]);

    private static Ps3GameSummary Create(string title, SfoFile? sfo, long size, bool? encrypted, byte[]? cover, string path)
        => new(title.Length > 0 ? title : Path.GetFileName(path), sfo?.Text("TITLE_ID") ?? "", sfo is null ? "" : SfoKeys.Firmware(sfo), size, encrypted, cover);
}
