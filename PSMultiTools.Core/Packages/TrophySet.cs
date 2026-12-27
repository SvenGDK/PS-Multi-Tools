using System.Globalization;
using System.Text;
using System.Text.Json;
using System.Xml;
using System.Xml.Linq;
using LibProsperoPkg.Content;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Packages;

public enum TrophyGrade
{
    Unknown,
    Platinum,
    Gold,
    Silver,
    Bronze,
}

public sealed record Trophy(int Id, string Name, string Detail, TrophyGrade Grade, bool IsHidden, byte[]? Picture);

/// <summary>
/// The trophies of a game: TROPHY.TRP of PS3, PS4 and PS Vita or trophy00.ucp of the PS5.
/// PS4 files hold the names encrypted, so only the pictures are listed.
/// </summary>
public sealed class TrophySet
{
    private const uint TrpMagic = 0xDCA24D00;
    private const int TrpEntrySize = 0x40;

    private TrophySet() { }

    /// <summary>NP communication id such as NPWR00001_00, "" when unknown.</summary>
    public string Id { get; private init; } = "";

    public string Title { get; private init; } = "";

    public string Version { get; private init; } = "";

    public byte[]? Icon { get; private init; }

    public IReadOnlyList<Trophy> Trophies { get; private init; } = [];

    /// <summary>Says why the names are missing, or null.</summary>
    public string? Problem { get; private init; }

    public int Count(TrophyGrade grade) => Trophies.Count(t => t.Grade == grade);

    /// <summary>Reads a trophy file. Null when the data is something else, for example an encrypted file.</summary>
    public static TrophySet? TryRead(byte[] data)
    {
        try
        {
            if (data.Length > TrpEntrySize && data.Bytes.U32Be(0) == TrpMagic) return FromTrp(ReadTrp(data));
            return ProsperoUcp.IsUcp(data) ? FromUcp(ProsperoUcp.Read(data).DistinctBy(e => e.Name).ToDictionary(e => e.Name, e => e.Data, StringComparer.OrdinalIgnoreCase)) : null;
        }
        catch (Exception ex) when (ex is InvalidDataException or XmlException or JsonException or FormatException or InvalidOperationException or ArgumentException) { return null; }
    }

    private static Dictionary<string, byte[]> ReadTrp(byte[] data)
    {
        var span = data.Bytes;
        int start = span.U32Be(4) >= 3 ? 0x60 : 0x40;
        uint count = span.U32Be(16);
        var files = new Dictionary<string, byte[]>(StringComparer.OrdinalIgnoreCase);
        for (int i = 0; i < count && start + TrpEntrySize <= data.Length; i++, start += TrpEntrySize)
        {
            ulong offset = span.U64Be(start + 32), size = span.U64Be(start + 40);
            if (offset > (ulong)data.Length || size > (ulong)data.Length - offset) throw new InvalidDataException(T("The trophy file is damaged."));
            files[span.ZeroTerminated(start, 32, Encoding.ASCII)] = data.AsSpan((int)offset, (int)size).ToArray();
        }
        return files;
    }

    private static TrophySet FromTrp(Dictionary<string, byte[]> files)
    {
        // TROP.SFM holds the names in the default language, TROPCONF.SFM only grades.
        if ((files.GetValueOrDefault("TROP.SFM") ?? files.GetValueOrDefault("TROPCONF.SFM")) is not { } text)
        {
            var pictures = files.Where(f => f.Key.StartsWith("TROP", StringComparison.OrdinalIgnoreCase) && f.Key.EndsWith(".PNG", StringComparison.OrdinalIgnoreCase)).OrderBy(f => f.Key, StringComparer.OrdinalIgnoreCase);
            return new TrophySet
            {
                Icon = files.GetValueOrDefault("ICON0.PNG"),
                Trophies = [.. pictures.Select(p => new Trophy(ToId(p.Key[4..^4]), "", "", TrophyGrade.Unknown, false, p.Value))],
                Problem = T("The names and grades are encrypted."),
            };
        }

        using var reader = XmlReader.Create(new StringReader(Encoding.UTF8.GetString(text).TrimEnd('\0')), new XmlReaderSettings { DtdProcessing = DtdProcessing.Prohibit, XmlResolver = null });
        var root = XDocument.Load(reader).Root!;
        return new TrophySet
        {
            Id = root.Element("npcommid")?.Value ?? "",
            Title = root.Element("title-name")?.Value ?? "",
            Version = root.Element("trophyset-version")?.Value ?? "",
            Icon = files.GetValueOrDefault("ICON0.PNG"),
            Trophies = [.. root.Descendants("trophy").Select(t => new Trophy(ToId(t.Attribute("id")?.Value), t.Element("name")?.Value.Trim() ?? "", t.Element("detail")?.Value.Trim() ?? "", ToGrade(t.Attribute("ttype")?.Value),
                t.Attribute("hidden")?.Value == "yes", files.GetValueOrDefault($"TROP{t.Attribute("id")?.Value}.PNG")))],
        };
    }

    private static TrophySet? FromUcp(Dictionary<string, byte[]> files)
    {
        if (!files.TryGetValue("tropconf.json", out byte[]? settings)) return null;
        using var conf = JsonDocument.Parse(settings);
        var root = conf.RootElement;
        string language = Text(root, "defaultLanguage");
        byte[]? texts = files.GetValueOrDefault($"tropmeta_{language}.json") ?? files.GetValueOrDefault("tropmeta_en-US.json") ?? files.FirstOrDefault(f => f.Key.StartsWith("tropmeta_", StringComparison.OrdinalIgnoreCase)).Value;
        using var meta = JsonDocument.Parse(texts ?? "{}"u8.ToArray());
        var names = new Dictionary<string, (string Name, string Detail)>();
        string title = "";
        if (meta.RootElement.TryGetProperty("metadata", out var metadata))
        {
            if (metadata.TryGetProperty("titleMetadata", out var game)) title = Text(game, "name");
            if (metadata.TryGetProperty("trophyMetadata", out var list)) foreach (var item in list.EnumerateArray()) names[Text(item, "id")] = (Text(item, "name"), Text(item, "detail"));
        }

        var trophies = new List<Trophy>();
        if (root.TryGetProperty("trophies", out var all))
        {
            foreach (var item in all.EnumerateArray())
            {
                string id = Text(item, "id");
                var (name, detail) = names.GetValueOrDefault(id, ("", ""));
                bool hidden = item.TryGetProperty("hidden", out var flag) && flag.ValueKind == JsonValueKind.True;
                trophies.Add(new Trophy(ToId(id), name.Trim(), detail.Trim(), ToGrade(Text(item, "grade")), hidden, files.GetValueOrDefault($"trop{id}.png")));
            }
        }
        return new TrophySet { Id = Text(root, "trophyNpCommId"), Title = title, Version = Text(root, "trophySetVersion"), Icon = files.GetValueOrDefault($"icon0_{language}.png") ?? files.GetValueOrDefault("icon0.png"), Trophies = trophies };
    }

    private static string Text(JsonElement element, string key) => element.TryGetProperty(key, out var value) && value.ValueKind == JsonValueKind.String ? value.GetString()! : "";

    private static int ToId(string? text) => int.TryParse(text, NumberStyles.None, CultureInfo.InvariantCulture, out int id) ? id : 0;

    private static TrophyGrade ToGrade(string? letter) => letter?.ToUpperInvariant() switch
    {
        "P" => TrophyGrade.Platinum,
        "G" => TrophyGrade.Gold,
        "S" => TrophyGrade.Silver,
        "B" => TrophyGrade.Bronze,
        _ => TrophyGrade.Unknown,
    };
}
