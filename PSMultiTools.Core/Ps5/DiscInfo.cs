using System.Globalization;
using System.Text.Json;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Net;

namespace PSMultiTools.Core.Ps5;

/// <summary>Data of the disc in the drive of a PS5.</summary>
public sealed record DiscInfo(string MasterDataId, string Role, string Number, string Total, string MasterVersion, string PubToolsVersion, string RequiredSoftware)
{
    /// <summary>Where the console shows the game disc.</summary>
    public const string RemotePath = "/mnt/disc/bd/param.json";

    /// <summary>So many bytes are read in search of the object. In a damaged file every brace could start a new search up to the end of the file.</summary>
    private const int MaxWork = 256 << 20;

    /// <summary>Reads the file from the console. Fails when no PS5 disc is inserted.</summary>
    public static async Task<DiscInfo> ReadAsync(ConsoleFtp ftp, CancellationToken token)
        => Parse(await ftp.ReadAsync(RemotePath, token, 4 << 20).ConfigureAwait(false) ?? throw new UserException(T("There is no PS5 game disc in the drive, or the console has not read it yet.")));

    /// <summary>The file starts with binary data. The JSON object begins at the first brace that can be read.</summary>
    public static DiscInfo Parse(ReadOnlySpan<byte> data)
    {
        int work = 0;
        for (int start = data.IndexOf((byte)'{'); start >= 0 && work < MaxWork;)
        {
            // Behind the brace the first name has to follow. Only a few other braces are in front of one.
            int first = data[(start + 1)..].IndexOfAnyExcept(" \t\r\n"u8);
            if (first >= 0 && data[start + 1 + first] is (byte)'"' or (byte)'/')
            {
                if (Read(data[start..], out int size) is { } info) return info;
                work += size;
            }
            int next = data[(start + 1)..].IndexOf((byte)'{');
            start = next < 0 ? -1 : start + 1 + next;
        }
        // Older dumps of the file have lost the opening brace, only its members are left.
        int member = data.IndexOf("\"disc\""u8);
        if (member > 0 && Read([(byte)'{', .. data[member..]], out _) is { } repaired) return repaired;
        throw new UserException(T("The disc has no readable disc information."));
    }

    /// <summary>The object at the start of the data. Null when it cannot be read or belongs to something else. What follows behind it does not matter.</summary>
    /// <param name="size">Size of the object, or of all data when it has no end.</param>
    private static DiscInfo? Read(ReadOnlySpan<byte> data, out int size)
    {
        size = data.Length;
        var reader = new Utf8JsonReader(data, new JsonReaderOptions { AllowTrailingCommas = true, CommentHandling = JsonCommentHandling.Skip });
        try
        {
            using var json = JsonDocument.ParseValue(ref reader);
            size = (int)reader.BytesConsumed;
            return Read(json.RootElement);
        }
        catch (JsonException) { return null; }
    }

    private static DiscInfo? Read(JsonElement root)
    {
        if (root.ValueKind != JsonValueKind.Object || !root.TryGetProperty("disc", out var discs) || discs.ValueKind != JsonValueKind.Array || discs.GetArrayLength() == 0) return null;
        var disc = discs[0];
        return new DiscInfo(Text(disc, "masterDataId"), Text(disc, "role"), Text(root, "discNumber"), Text(root, "discTotal"),
            Text(root, "masterVersion"), Text(root, "pubtoolsVersion"), Text(root, "requiredSystemSoftwareVersion"));
    }

    private static string Text(JsonElement element, string name) => element.ValueKind == JsonValueKind.Object && element.TryGetProperty(name, out var value) ? value.ValueKind switch
    {
        JsonValueKind.String => value.GetString() ?? "",
        JsonValueKind.Number => value.TryGetInt64(out long number) ? number.ToString(CultureInfo.InvariantCulture) : value.GetRawText(),
        _ => "",
    } : "";
}
