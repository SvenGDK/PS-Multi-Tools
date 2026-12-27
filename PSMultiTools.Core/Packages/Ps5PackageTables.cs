using System.Globalization;
using System.Xml;
using System.Xml.Linq;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Packages;

/// <summary>A table with details of a package.</summary>
/// <param name="Rows">One text for each column.</param>
public sealed record Ps5PackageTable(string Title, IReadOnlyList<string> Columns, IReadOnlyList<IReadOnlyList<string>> Rows);

/// <summary>
/// The tables of a package. The entries come from the package itself. All others are in the configuration of the publishing tools
/// (pfsimage.xml), which only packages for debug mode have in a readable form.
/// </summary>
public static class Ps5PackageTables
{
    public const string ConfigurationPath = "common/etc/pfsimage.xml";
    private static readonly (string Title, string Attribute)[] FileColumns = [(Mark("Size"), "size"), (Mark("Unpacked"), "plain"), (Mark("Compression"), "comp"), (Mark("Mode"), "imode"),
        (Mark("Index"), "index"), (Mark("Node"), "inode"), (Mark("Name"), "name")];
    private static readonly (string Title, string Attribute)[] FolderColumns = [(Mark("Size"), "size"), (Mark("Links"), "links"), (Mark("Mode"), "imode"), (Mark("Index"), "index"),
        (Mark("Node"), "inode"), (Mark("Name"), "name")];

    /// <summary>The text of the configuration, null when the package has none.</summary>
    public static string? ReadConfiguration(Ps5Package package)
        => package.ReadSupplement(ConfigurationPath) is { } data ? System.Text.Encoding.UTF8.GetString(data).TrimStart('\uFEFF') : null;

    /// <summary>All tables that have content. The entries are always the first one.</summary>
    public static IReadOnlyList<Ps5PackageTable> Read(Ps5Package package, string? configuration)
    {
        var tables = new List<Ps5PackageTable>
        {
            new(Mark("Entries"), [Mark("Offset"), Mark("Size"), Mark("Encrypted"), Mark("Name")],
                [.. package.Entries.Select(e => (IReadOnlyList<string>)[Hex(e.Offset), e.Size.ToString(CultureInfo.InvariantCulture), e.IsEncrypted ? T("Yes") : "", e.Name])]),
        };
        if (configuration is not null) tables.AddRange(Parse(configuration));
        return tables;
    }

    /// <summary>Reads the configuration. Missing parts and values are left out, they never stop the others.</summary>
    public static IReadOnlyList<Ps5PackageTable> Parse(string configuration)
    {
        XElement root;
        try
        {
            using var reader = XmlReader.Create(new StringReader(configuration), new XmlReaderSettings { DtdProcessing = DtdProcessing.Prohibit, XmlResolver = null });
            root = XDocument.Load(reader).Root!;
        }
        catch (XmlException ex) { throw new UserException(Sentences(T("The configuration in the package is damaged."), UserException.PlaceOf(ex)), ex); }

        var info = root.Element("chunkinfo");
        Ps5PackageTable[] tables =
        [
            Table(Mark("Scenarios"), info?.Element("scenarios")?.Elements("scenario"), [(Mark("ID"), "id"), (Mark("Type"), "type"), (Mark("Name"), "name")]),
            Table(Mark("Chunks"), info?.Element("chunks")?.Elements("chunk"), [(Mark("ID"), "id"), (Mark("Flag"), "flag"), ("Locus", "locus"), (Mark("Language"), "language"),
                ("Disps", "disps"), (Mark("Count"), "num"), (Mark("Size"), "size"), (Mark("Name"), "name"), (Mark("Value"), "")]),
            Table("Outers", info?.Element("outers")?.Elements("outer"), [(Mark("ID"), "id"), (Mark("Image"), "image"), (Mark("Offset"), "offset"), (Mark("Size"), "size"), (Mark("Chunks"), "chunks")]),
            Table(Mark("Files in the image"), Below(root, "pfs-image", "file"), FileColumns),
            Table(Mark("Folders in the image"), Below(root, "pfs-image", "dir"), FolderColumns),
            Table(Mark("Files in the nested image"), Below(root, "nested-image", "file"), FileColumns),
            Table(Mark("Folders in the nested image"), Below(root, "nested-image", "dir"), FolderColumns),
            Details(root),
        ];
        return [.. tables.Where(t => t.Rows.Count > 0)];
    }

    private static IEnumerable<XElement>? Below(XElement root, string image, string kind) => root.Element(image)?.Element("root")?.Descendants(kind);

    private static Ps5PackageTable Table(string title, IEnumerable<XElement>? elements, (string Title, string Attribute)[] columns)
    {
        return new Ps5PackageTable(title, [.. columns.Select(c => c.Title)], [.. (elements ?? []).Select(e => (IReadOnlyList<string>)[.. columns.Select(c => ValueOf(e, c.Attribute))])]);

        static string ValueOf(XElement element, string attribute) => attribute switch { "" => element.Value.Trim(), "name" => PathOf(element), _ => (string?)element.Attribute(attribute) ?? "" };
    }

    /// <summary>Name with all folders above it.</summary>
    private static string PathOf(XElement element)
    {
        string name = (string?)element.Attribute("name") ?? "";
        for (var parent = element.Parent; parent?.Name.LocalName == "dir"; parent = parent.Parent) name = $"{(string?)parent.Attribute("name")}/{name}";
        return name;
    }

    /// <summary>The simple values of all other parts as name and value.</summary>
    private static Ps5PackageTable Details(XElement root)
    {
        var rows = new List<IReadOnlyList<string>>();
        foreach (var part in new[] { "config", "params", "digests", "container", "mount-image" }.Select(name => root.Element(name)))
            foreach (var value in part?.Elements().Where(e => !e.HasElements) ?? [])
                rows.Add([part!.Name.LocalName, value.Name.LocalName, Compact(value.Value)]);
        return new Ps5PackageTable(Mark("Details"), [Mark("Part"), Mark("Name"), Mark("Value")], rows);
    }

    /// <summary>Checksums are written as "0x8e 0xcf ..." over two lines.</summary>
    private static string Compact(string value)
    {
        string[] parts = value.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries);
        return parts.Length > 4 && parts.All(p => p.Length == 4 && p.StartsWith("0x", StringComparison.Ordinal))
            ? string.Concat(parts.Select(p => p[2..])).ToUpperInvariant() : string.Join(' ', parts);
    }

    private static string Hex(long value) => "0x" + value.ToString("X8", CultureInfo.InvariantCulture);
}
