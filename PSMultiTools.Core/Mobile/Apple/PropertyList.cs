using System.Buffers.Binary;
using System.Globalization;
using System.Text;
using System.Xml;

namespace PSMultiTools.Core.Mobile.Apple;

/// <summary>
/// The dictionary of a property list, the format in which the programs and servers of Apple exchange data. The values are texts, <see cref="long"/>, <see cref="double"/>, <see cref="bool"/>,
/// <see cref="DateTime"/>, byte arrays, dictionaries and lists.
/// </summary>
public sealed class PlistDictionary : Dictionary<string, object>
{
    public PlistDictionary() : base(StringComparer.Ordinal) { }

    public string? Text(string key) => this.GetValueOrDefault(key) as string;

    public long? Number(string key) => this.GetValueOrDefault(key) as long?;

    public byte[]? Data(string key) => this.GetValueOrDefault(key) as byte[];

    public DateTime? Date(string key) => this.GetValueOrDefault(key) as DateTime?;

    public bool Flag(string key) => this.GetValueOrDefault(key) is true;

    public PlistDictionary? Dictionary(string key) => this.GetValueOrDefault(key) as PlistDictionary;

    public IReadOnlyList<object> List(string key) => this.GetValueOrDefault(key) as List<object> ?? [];
}

/// <summary>Reads property lists in both forms and writes them as XML.</summary>
public static class PropertyList
{
    private const int MaxDepth = 64;

    public static PlistDictionary ReadDictionary(ReadOnlySpan<byte> data) => Read(data) as PlistDictionary ?? throw Damaged();

    public static object Read(ReadOnlySpan<byte> data)
    {
        try { return data.StartsWith("bplist0"u8) ? new BinaryReader(data.ToArray()).Read() : ReadXml(data); }
        catch (Exception ex) when (ex is XmlException or FormatException or OverflowException or ArgumentException or IndexOutOfRangeException) { throw Damaged(ex); }
    }

    private static InvalidDataException Damaged(Exception? inner = null) => new(T("The answer has an unknown format."), inner);

    // ----- XML

    private static object ReadXml(ReadOnlySpan<byte> data)
    {
        using var reader = XmlReader.Create(new MemoryStream(data.ToArray()), new XmlReaderSettings { DtdProcessing = DtdProcessing.Ignore, IgnoreComments = true, IgnoreWhitespace = true, XmlResolver = null });
        reader.MoveToContent();
        if (reader.Name == "plist")
        {
            if (reader.IsEmptyElement) throw Damaged();
            reader.Read();
        }
        return ReadValue(reader, 0);
    }

    /// <summary>Reads the element at the reader and moves behind it.</summary>
    private static object ReadValue(XmlReader reader, int depth)
    {
        if (depth > MaxDepth || reader.NodeType != XmlNodeType.Element) throw Damaged();
        string name = reader.Name;
        bool isEmpty = reader.IsEmptyElement;
        switch (name)
        {
            case "dict":
                var dictionary = new PlistDictionary();
                reader.Read();
                if (isEmpty) return dictionary;
                while (reader.NodeType != XmlNodeType.EndElement)
                {
                    if (reader.Name != "key") throw Damaged();
                    string key = reader.ReadElementContentAsString();
                    dictionary[key] = ReadValue(reader, depth + 1);
                }
                reader.ReadEndElement();
                return dictionary;
            case "array":
                var list = new List<object>();
                reader.Read();
                if (isEmpty) return list;
                while (reader.NodeType != XmlNodeType.EndElement) list.Add(ReadValue(reader, depth + 1));
                reader.ReadEndElement();
                return list;
            case "true" or "false":
                reader.Skip();
                return name == "true";
        }
        string text = reader.ReadElementContentAsString();
        return name switch
        {
            "string" => text,
            "integer" => ReadInteger(text.Trim()),
            "real" => double.Parse(text.Trim(), CultureInfo.InvariantCulture),
            "data" => Convert.FromBase64String(text),
            "date" => DateTime.Parse(text.Trim(), CultureInfo.InvariantCulture, DateTimeStyles.AdjustToUniversal | DateTimeStyles.AssumeUniversal),
            _ => throw Damaged(),
        };
    }

    /// <summary>Identifiers of chips are larger than the range of a signed number.</summary>
    private static object ReadInteger(string text)
        => long.TryParse(text, NumberStyles.AllowLeadingSign, CultureInfo.InvariantCulture, out long number) ? number : unchecked((long)ulong.Parse(text, CultureInfo.InvariantCulture));

    public static byte[] Write(PlistDictionary value)
    {
        var text = new StringBuilder("""
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
            <plist version="1.0">

            """.ReplaceLineEndings("\n"));
        Write(text, value, 0);
        return Encoding.UTF8.GetBytes(text.Append("</plist>\n").ToString());
    }

    private static void Write(StringBuilder text, object value, int depth)
    {
        text.Append('\t', depth);
        switch (value)
        {
            case PlistDictionary { Count: 0 }: text.Append("<dict/>"); break;
            case PlistDictionary dictionary:
                text.Append("<dict>\n");
                foreach (var (key, item) in dictionary)
                {
                    text.Append('\t', depth + 1).Append("<key>").Append(Escape(key)).Append("</key>\n");
                    Write(text, item, depth + 1);
                }
                text.Append('\t', depth).Append("</dict>");
                break;
            case string content: text.Append("<string>").Append(Escape(content)).Append("</string>"); break;
            case bool flag: text.Append(flag ? "<true/>" : "<false/>"); break;
            case int or long: text.Append(CultureInfo.InvariantCulture, $"<integer>{value}</integer>"); break;
            case double number: text.Append(CultureInfo.InvariantCulture, $"<real>{number:R}</real>"); break;
            case byte[] data: text.Append("<data>").Append(Convert.ToBase64String(data)).Append("</data>"); break;
            case DateTime date: text.Append(CultureInfo.InvariantCulture, $"<date>{date.ToUniversalTime():yyyy-MM-dd'T'HH:mm:ss'Z'}</date>"); break;
            case System.Collections.IList { Count: 0 }: text.Append("<array/>"); break;
            case System.Collections.IList list:
                text.Append("<array>\n");
                foreach (object item in list) Write(text, item, depth + 1);
                text.Append('\t', depth).Append("</array>");
                break;
            default: throw new ArgumentException($"A property list cannot contain {value.GetType()}.");
        }
        text.Append('\n');
    }

    private static string Escape(string text) => text.Replace("&", "&amp;", StringComparison.Ordinal).Replace("<", "&lt;", StringComparison.Ordinal).Replace(">", "&gt;", StringComparison.Ordinal);

    // ----- Binary

    private sealed class BinaryReader(byte[] data)
    {
        private const int TrailerSize = 32;
        private int offsetSize, referenceSize, tableStart;
        private long count;

        public object Read()
        {
            if (data.Length < 8 + TrailerSize) throw Damaged();
            var trailer = data.AsSpan(data.Length - TrailerSize);
            (offsetSize, referenceSize) = (trailer[6], trailer[7]);
            count = BinaryPrimitives.ReadInt64BigEndian(trailer[8..]);
            long top = BinaryPrimitives.ReadInt64BigEndian(trailer[16..]);
            tableStart = checked((int)BinaryPrimitives.ReadInt64BigEndian(trailer[24..]));
            if (offsetSize is < 1 or > 8 || referenceSize is < 1 or > 8 || count < 1 || count > data.Length) throw Damaged();
            return ReadObject(top, 0);
        }

        private long Number(int at, int size)
        {
            long value = 0;
            foreach (byte b in data.AsSpan(at, size)) value = (value << 8) | b;
            return value;
        }

        private object ReadObject(long index, int depth)
        {
            if (index < 0 || index >= count || depth > MaxDepth) throw Damaged();
            int at = checked((int)Number(tableStart + ((int)index * offsetSize), offsetSize));
            int kind = data[at] >> 4, size = data[at] & 15;
            at++;
            if (kind is 0) return size switch { 8 => false, 9 => true, _ => throw Damaged() };
            if (kind is 1) return size <= 3 ? Number(at, 1 << size) : Number(at + 8, 8);
            if (kind is 2) return size == 2 ? BinaryPrimitives.ReadSingleBigEndian(data.AsSpan(at)) : BinaryPrimitives.ReadDoubleBigEndian(data.AsSpan(at));
            if (kind is 3) return new DateTime(2001, 1, 1, 0, 0, 0, DateTimeKind.Utc).AddSeconds(BinaryPrimitives.ReadDoubleBigEndian(data.AsSpan(at)));
            if (kind is 8) return Number(at, size + 1);
            if (size == 15)
            {
                int bytes = 1 << (data[at] & 15);
                size = checked((int)Number(at + 1, bytes));
                at += 1 + bytes;
            }
            switch (kind)
            {
                case 4: return data.AsSpan(at, size).ToArray();
                case 5: return Encoding.ASCII.GetString(data, at, size);
                case 6: return Encoding.BigEndianUnicode.GetString(data, at, size * 2);
                case 10 or 11 or 12:
                    var list = new List<object>();
                    for (int i = 0; i < size; i++) list.Add(ReadObject(Number(at + (i * referenceSize), referenceSize), depth + 1));
                    return list;
                case 13:
                    var dictionary = new PlistDictionary();
                    for (int i = 0; i < size; i++)
                    {
                        if (ReadObject(Number(at + (i * referenceSize), referenceSize), depth + 1) is not string key) throw Damaged();
                        dictionary[key] = ReadObject(Number(at + ((size + i) * referenceSize), referenceSize), depth + 1);
                    }
                    return dictionary;
                default: throw Damaged();
            }
        }
    }
}
