using System.Globalization;
using System.Text;
using System.Xml;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Formats;

/// <summary>Kinds of values in a binary XML document.</summary>
public enum RcoValue
{
    Number = 1,
    Fraction = 2,
    Text = 3,
    WideText = 4,
    Hash = 5,
    Numbers = 6,
    Fractions = 7,
    File = 8,
    Id = 9,
    IdLink = 10,
    HashId = 11,
    HashIdLink = 12,
}

/// <summary>A value of a node. Files have a position in the file area and an empty text.</summary>
public sealed record RcoAttribute(string Name, RcoValue Type, string Text, int Offset, int Size);

/// <summary>A node with its values.</summary>
public sealed class RcoNode(string name, IReadOnlyList<RcoAttribute> attributes)
{
    public string Name => name;
    public IReadOnlyList<RcoAttribute> Attributes => attributes;
    public List<RcoNode> Children { get; } = [];

    /// <summary>Text of a value, "" when the node does not have it.</summary>
    public string this[string attribute] => Attributes.FirstOrDefault(a => a.Name == attribute)?.Text ?? "";
}

/// <summary>
/// The binary form of XML that PS Vita, PS4 and PS5 use for resource containers ("RCOF") and string tables ("RCSF").
/// The header has nine pairs of position and size: tree, ids, hashed ids, text, wide text, hashes, whole numbers, fractions and files.
/// </summary>
public sealed class RcoDocument
{
    private const int HeaderSize = 0x50;
    private const int NodeSize = 28;
    private const int AttributeSize = 16;
    private const int MaxDepth = 100;
    private const uint None = 0xFFFFFFFF;
    private readonly byte[] data;
    private readonly (int Start, int Size)[] areas = new (int, int)[9];

    private RcoDocument(byte[] data)
    {
        this.data = data;
        for (int i = 0; i < areas.Length; i++)
        {
            uint start = data.Bytes.U32Le(8 + (i * 8)), size = data.Bytes.U32Le(12 + (i * 8));
            if (start > (uint)data.Length || size > (uint)data.Length - start) throw Damaged();
            areas[i] = ((int)start, (int)size);
        }
        Root = ReadNodes();
    }

    public RcoNode Root { get; }

    /// <summary>Start of the area with files.</summary>
    public int FilesStart => areas[8].Start;
    public int FilesSize => areas[8].Size;

    public static bool IsDocument(ReadOnlySpan<byte> data) => data.Length >= HeaderSize && (data.StartsWith("RCOF"u8) || data.StartsWith("RCSF"u8));

    public static RcoDocument Parse(byte[] data)
    {
        if (!IsDocument(data)) throw new UserException(T("This is not a PS Vita, PS4 or PS5 resource file."));
        return new RcoDocument(data);
    }

    /// <summary>The document as normal XML.</summary>
    /// <param name="nameOfFile">Text for values that are files.</param>
    public string ToXml(Func<RcoAttribute, string>? nameOfFile = null)
    {
        var text = new StringBuilder();
        using (var writer = XmlWriter.Create(text, new XmlWriterSettings { Indent = true, OmitXmlDeclaration = true, CheckCharacters = false })) Write(writer, Root);
        return text.ToString();

        void Write(XmlWriter writer, RcoNode node)
        {
            writer.WriteStartElement(NameOf(node.Name));
            foreach (var item in node.Attributes.DistinctBy(a => NameOf(a.Name)))
                writer.WriteAttributeString(NameOf(item.Name), item.Type == RcoValue.File ? nameOfFile?.Invoke(item) ?? $"{item.Offset}+{item.Size}" : Printable(item.Text));
            foreach (var child in node.Children) Write(writer, child);
            writer.WriteEndElement();
        }
    }

    private static string NameOf(string name) => name.Length == 0 ? "_" : XmlConvert.EncodeLocalName(name);

    private static string Printable(string text) => text.All(c => XmlConvert.IsXmlChar(c) || char.IsSurrogate(c)) ? text
        : string.Concat(text.Select(c => XmlConvert.IsXmlChar(c) ? c : '\uFFFD'));

    private RcoNode ReadNodes()
    {
        var (start, size) = areas[0];
        var seen = new HashSet<uint>();
        var root = ReadNode(0, out _, out uint firstChild);
        var open = new Stack<(RcoNode Parent, uint First, int Depth)>();
        open.Push((root, firstChild, 1));
        while (open.TryPop(out var level))
            for (uint position = level.First; position != None;)
            {
                var node = ReadNode(position, out uint next, out uint child);
                level.Parent.Children.Add(node);
                if (child != None) open.Push((node, child, level.Depth < MaxDepth ? level.Depth + 1 : throw Damaged()));
                position = next;
            }
        return root;

        RcoNode ReadNode(uint position, out uint next, out uint child)
        {
            if (!seen.Add(position) || position > (uint)size || size - (int)position < NodeSize) throw Damaged();
            var node = data.AsSpan(start + (int)position, size - (int)position);
            uint count = node.U32Le(4);
            if (count > (uint)(node.Length - NodeSize) / AttributeSize) throw Damaged();
            (next, child) = (node.U32Le(16), node.U32Le(20));
            var attributes = new RcoAttribute[count];
            for (int i = 0; i < attributes.Length; i++)
            {
                var item = node[(NodeSize + (i * AttributeSize))..];
                attributes[i] = ReadAttribute(TextAt(3, item.U32Le(0)), (RcoValue)item.U32Le(4), item.U32Le(8), item.U32Le(12));
            }
            return new RcoNode(TextAt(3, node.U32Le(0)), attributes);
        }
    }

    private RcoAttribute ReadAttribute(string name, RcoValue type, uint first, uint second)
    {
        string text = type switch
        {
            RcoValue.Number => ((int)first).ToString(CultureInfo.InvariantCulture),
            RcoValue.Fraction => BitConverter.UInt32BitsToSingle(first).ToString(CultureInfo.InvariantCulture),
            RcoValue.Text => TextAt(3, first),
            RcoValue.WideText => Encoding.Unicode.GetString(Part(4, first * 2L, second)),
            RcoValue.Hash => Convert.ToHexString(Part(5, first, second)),
            RcoValue.Numbers => string.Join(',', Values(6, first, second).Select(v => ((int)v).ToString(CultureInfo.InvariantCulture))),
            RcoValue.Fractions => string.Join(',', Values(7, first, second).Select(v => BitConverter.UInt32BitsToSingle(v).ToString(CultureInfo.InvariantCulture))),
            // Lists of ids start with the position of the node that has the id.
            RcoValue.Id or RcoValue.IdLink => TextAt(1, first + 4L),
            RcoValue.HashId or RcoValue.HashIdLink => "0x" + Part(2, first + 4L, 4).U32Le(0).ToString("X8", CultureInfo.InvariantCulture),
            _ => "",
        };
        if (type != RcoValue.File) return new RcoAttribute(name, type, text, 0, 0);
        if (first > (uint)FilesSize || second > (uint)FilesSize - first) throw Damaged();
        return new RcoAttribute(name, type, "", (int)first, (int)second);
    }

    private List<uint> Values(int area, uint first, uint count)
    {
        var part = Part(area, first * 4L, count * 4L);
        var values = new List<uint>();
        for (int i = 0; i < part.Length; i += 4) values.Add(part.U32Le(i));
        return values;
    }

    private ReadOnlySpan<byte> Part(int area, long offset, long size)
    {
        var (start, length) = areas[area];
        if (offset < 0 || size < 0 || offset + size > length) throw Damaged();
        return data.AsSpan(start + (int)offset, (int)size);
    }

    private string TextAt(int area, long offset)
    {
        var (start, length) = areas[area];
        if (offset < 0 || offset >= length) throw Damaged();
        return data.AsSpan(start + (int)offset, length - (int)offset).ZeroTerminated(0, length - (int)offset);
    }

    private static UserException Damaged() => new(T("The resource file is damaged. It points outside of the file."));
}
