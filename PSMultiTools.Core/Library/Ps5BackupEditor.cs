using System.Text.Json.Nodes;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Imaging;
using PSMultiTools.Core.Ps5;
using SkiaSharp;

namespace PSMultiTools.Core.Library;

/// <summary>Changes title, type, versions, pictures and music of a backup. Everything else in param.json stays as it is.</summary>
public static class Ps5BackupEditor
{
    public const string ParamFile = "sce_sys/param.json";
    private const int IconSize = 512, BackgroundWidth = 3840, BackgroundHeight = 2160;

    /// <summary>Reads param.json, changes it and writes it back. Returns the new content.</summary>
    public static async Task<byte[]> EditParamAsync(Ps5Files files, Action<JsonObject> change, CancellationToken token)
    {
        byte[] data = await files.ReadAsync(ParamFile, token).ConfigureAwait(false) ?? throw new UserException(T($"The file {ParamFile} is missing."));
        var file = JsonFile.Read(data, "param.json");
        change(file.Root);
        byte[] changed = file.ToBytes();
        if (!changed.AsSpan().SequenceEqual(data)) await files.WriteAsync(ParamFile, changed, token).ConfigureAwait(false);
        return changed;
    }

    /// <summary>Sets the title in all languages the file has. A new default language is added when it is missing.</summary>
    public static void SetTitle(JsonObject root, string title, string? defaultLanguage = null)
    {
        const string Titles = "localizedParameters";
        if (root.Find(Titles) is JsonObject titles)
            foreach (string language in titles.Where(t => t.Value is JsonObject).Select(t => t.Key).ToList()) root.Put([Titles, language, JsonRegions.TitleName], title);
        string wanted = defaultLanguage is { Length: > 0 } ? defaultLanguage : root.Text(Titles, JsonRegions.DefaultLanguage) is { Length: > 0 } present ? present : "en-US";
        if (root.Text(Titles, JsonRegions.DefaultLanguage) != wanted) root.Put([Titles, JsonRegions.DefaultLanguage], wanted);
        if (!root.Has(Titles, wanted, JsonRegions.TitleName)) root.Put([Titles, wanted, JsonRegions.TitleName], title);
    }

    /// <summary>
    /// Replaces the icon by any picture. The console uses icon0.png and icon0.dds, so both are written when the backup has both.
    /// </summary>
    /// <returns>The new icon as PNG.</returns>
    public static async Task<byte[]> ReplaceIconAsync(Ps5Files files, byte[] picture, Operation operation)
    {
        operation.Begin(T("Converting the picture"));
        byte[] png = Fit(picture, IconSize, IconSize);
        if (await files.ReadAsync("sce_sys/icon0.dds", operation.Token).ConfigureAwait(false) is not null)
            await files.WriteAsync("sce_sys/icon0.dds", DdsImage.FromPicture(png, IconSize, IconSize), operation.Token).ConfigureAwait(false);
        await files.WriteAsync("sce_sys/icon0.png", png, operation.Token).ConfigureAwait(false);
        return png;
    }

    /// <summary>
    /// Replaces the background by any picture: pic0.png, pic0.dds, and pic1 and pic2 when they show the same picture as before. In some games they are layers with other content.
    /// </summary>
    /// <returns>The new background as PNG.</returns>
    public static async Task<byte[]> ReplaceBackgroundAsync(Ps5Files files, byte[] picture, Operation operation)
    {
        operation.Begin(T("Converting the picture"));
        byte[] png = Fit(picture, BackgroundWidth, BackgroundHeight);
        byte[]? before = await files.ReadAsync("sce_sys/pic0.png", operation.Token).ConfigureAwait(false) ?? await files.ReadAsync("sce_sys/pic0.dds", operation.Token).ConfigureAwait(false);
        byte[]? texture = null;
        foreach (string name in new[] { "pic0.dds", "pic1.png", "pic1.dds", "pic2.png", "pic2.dds" })
        {
            operation.ThrowIfCancelled();
            operation.Begin(T($"Checking {name}"));
            if (await files.ReadAsync($"sce_sys/{name}", operation.Token).ConfigureAwait(false) is not { } old) continue;
            if (name != "pic0.dds" && (before is null || !LooksSame(before, old))) { operation.Log(T($"{name} shows a different picture and is kept.")); continue; }
            bool isTexture = name.EndsWith(".dds", StringComparison.Ordinal);
            if (isTexture && texture is null)
            {
                operation.Begin(T("Compressing the background"));
                texture = DdsImage.FromPicture(png, BackgroundWidth, BackgroundHeight);
            }
            operation.Begin(T($"Writing {name}"));
            await files.WriteAsync($"sce_sys/{name}", isTexture ? texture! : png, operation.Token).ConfigureAwait(false);
        }
        operation.Begin(T("Writing pic0.png"));
        await files.WriteAsync("sce_sys/pic0.png", png, operation.Token).ConfigureAwait(false);
        return png;
    }

    /// <summary>Replaces the music. Only ATRAC9 files are accepted, because the console plays nothing else here.</summary>
    public static Task ReplaceSoundAsync(Ps5Files files, byte[] sound, CancellationToken token)
        => IsAtrac9(sound) ? files.WriteAsync("sce_sys/snd0.at9", sound, token) : throw new UserException(T("This is not an ATRAC9 file. Convert the sound to AT9 first."));

    /// <summary>A RIFF file with the sub-format of ATRAC9.</summary>
    public static bool IsAtrac9(ReadOnlySpan<byte> data) => data.Length > 0x3C && data.StartsWith("RIFF"u8) && data.U16Le(0x14) == 0xFFFE && data.U32Le(0x2C) == 0x47E142D2;

    /// <summary>A PNG that has the right size and no transparent parts is used as it is.</summary>
    private static byte[] Fit(byte[] picture, int width, int height)
    {
        if (Pictures.IsPng(picture) && Pictures.SizeOf(picture) == (width, height))
        {
            using var bitmap = Pictures.Decode(picture);
            if (bitmap.AlphaType == SKAlphaType.Opaque) return picture;
        }
        return Pictures.ToPng(picture, width, height, PictureMode.Fill, withoutTransparency: true);
    }

    /// <summary>Compares two pictures in a very small size, where only different content makes a difference.</summary>
    internal static bool LooksSame(byte[] first, byte[] second)
    {
        const int Width = 32, Height = 18, Tolerance = 10;
        try
        {
            using SKBitmap a = Small(first), b = Small(second);
            ReadOnlySpan<byte> left = a.GetPixelSpan(), right = b.GetPixelSpan();
            long difference = 0;
            for (int i = 0; i < left.Length; i++) difference += Math.Abs(left[i] - right[i]);
            return difference / left.Length < Tolerance;
        }
        catch (UserException) { return false; }

        static SKBitmap Small(byte[] picture)
        {
            using var full = Pictures.Decode(picture);
            return Pictures.Resize(full, Width, Height, PictureMode.Stretch, withoutTransparency: false);
        }
    }
}
