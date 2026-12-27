using System.Buffers.Binary;
using System.Globalization;
using System.Text;
using System.Text.Unicode;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;

namespace PSMultiTools.Core.Formats;

/// <summary>How a value is stored. The numbers are the format codes of the file.</summary>
public enum SfoType
{
    /// <summary>Text or data without a zero byte at the end. Save data uses it.</summary>
    TextUnterminated = 0x0004,

    /// <summary>UTF-8 text with a zero byte at the end.</summary>
    Text = 0x0204,

    /// <summary>32-bit number.</summary>
    Number = 0x0404,
}

/// <summary>One parameter of a PARAM.SFO. Entries never change, <see cref="SfoFile.Set(string, string, int?, SfoType?)"/> replaces them.</summary>
public sealed class SfoEntry
{
    private readonly byte[] bytes;

    internal SfoEntry(string key, SfoType type, byte[] bytes, int length) => (Key, Type, this.bytes, Length) = (key, type, bytes, length);

    public string Key { get; }

    public SfoType Type { get; }

    /// <summary>Size of the field in bytes, including the zero byte of a text.</summary>
    public int MaxLength => bytes.Length;

    /// <summary>Used bytes, including the zero byte of a text.</summary>
    public int Length { get; }

    public bool IsNumber => Type == SfoType.Number;

    /// <summary>True for values that are no text, for example the PARAMS block of save data.</summary>
    public bool IsData => !IsNumber && Type != SfoType.Text && IsBinary(Data.TrimEnd((byte)0));

    /// <summary>The used bytes as they are in the file.</summary>
    public ReadOnlySpan<byte> Data => bytes.AsSpan(0, Length);

    /// <summary>The value as text. Numbers are decimal.</summary>
    public string Text => IsNumber ? Number.ToString(CultureInfo.InvariantCulture)
        : Type == SfoType.Text ? Data.ZeroTerminated(0, Length) : Encoding.UTF8.GetString(Data.TrimEnd((byte)0));

    /// <summary>The value of a number, 0 for texts.</summary>
    public long Number => IsNumber ? BinaryPrimitives.ReadUInt32LittleEndian(bytes) : 0;

    /// <summary>The complete field. Bytes behind the value stay as they were.</summary>
    internal ReadOnlySpan<byte> Field => bytes;

    public override string ToString() => $"{Key} = {Text}";

    /// <summary>Control characters other than tabs and line breaks, or bytes that are no UTF-8, show that a value is no text.</summary>
    private static bool IsBinary(ReadOnlySpan<byte> data)
    {
        foreach (byte b in data) if (b < ' ' && b is not (9 or 10 or 13)) return true;
        return !Utf8.IsValid(data);
    }
}

/// <summary>
/// PARAM.SFO of PS3, PS4, PSP and PS Vita. Unknown parameters, their order and the field sizes stay as they are,
/// so an unchanged file is written back byte for byte.
/// </summary>
public sealed class SfoFile
{
    private const uint Magic = 0x46535000;
    private const uint CurrentVersion = 0x0101;
    private const int HeaderSize = 20;
    private const int IndexSize = 16;
    private const int MaxFileSize = 4 << 20;
    private readonly List<SfoEntry> entries = [];
    private uint version = CurrentVersion;

    public IReadOnlyList<SfoEntry> Entries => entries;

    /// <summary>The console the parameters belong to, or null when nothing tells it.</summary>
    public ConsoleId? Console => SfoKeys.ConsoleOf(this);

    public static SfoFile Load(string path)
    {
        var file = new FileInfo(path);
        if (!file.Exists) throw new FileNotFoundException(null, path);
        if (file.Size > MaxFileSize) throw new UserException(T($"{file.Name} is too large for a PARAM.SFO file."));
        return Parse(File.ReadAllBytes(path));
    }

    public static SfoFile Parse(ReadOnlySpan<byte> data)
    {
        if (data.Length < HeaderSize || data.U32Le(0) != Magic) throw new UserException(T("This is not a PARAM.SFO file."));
        long keys = data.U32Le(8), values = data.U32Le(12), count = data.U32Le(16);
        if (HeaderSize + (count * IndexSize) > data.Length || keys > data.Length || values > data.Length) throw Damaged();

        var sfo = new SfoFile { version = data.U32Le(4) };
        for (int i = 0; i < count; i++)
        {
            var index = data.Slice(HeaderSize + (i * IndexSize), IndexSize);
            long keyOffset = keys + index.U16Le(0), used = index.U32Le(4), size = index.U32Le(8), offset = values + index.U32Le(12);
            var type = (SfoType)index.U16Le(2);
            if (type == SfoType.Number) size = Math.Max(size, 4);
            if (keyOffset >= data.Length || used > size || size > MaxFileSize || offset + used > data.Length || (type == SfoType.Number && offset + 4 > data.Length)) throw Damaged();

            byte[] field = new byte[size];
            data.Slice((int)offset, (int)Math.Min(size, data.Length - offset)).CopyTo(field);
            sfo.entries.Add(new SfoEntry(data.ZeroTerminated((int)keyOffset, data.Length), type, field, (int)used));
        }
        return sfo;
    }

    /// <summary>Like <see cref="Parse"/>, but null for data that is no PARAM.SFO.</summary>
    public static SfoFile? TryParse(ReadOnlySpan<byte> data)
    {
        try { return Parse(data); }
        catch (UserException) { return null; }
    }

    public SfoEntry? Find(string key) => entries.Find(e => e.Key == key);

    /// <summary>The value as text, "" when the key is missing.</summary>
    public string Text(string key) => Find(key)?.Text ?? "";

    /// <summary>The value of a number, null when the key is missing or holds a text.</summary>
    public long? Number(string key) => Find(key) is { IsNumber: true } entry ? entry.Number : null;

    /// <summary>
    /// Sets a text. Existing keys keep their place, type and field size, new keys are sorted in.
    /// Fails when the text does not fit into the field.
    /// </summary>
    /// <param name="maxLength">Field size in bytes. Without it the present size counts, or the usual size of the key.</param>
    public void Set(string key, string text, int? maxLength = null, SfoType? type = null)
    {
        var kind = type ?? (Find(key) is { IsNumber: false } present ? present.Type : SfoType.Text);
        if (kind == SfoType.Number) throw new ArgumentException("Numbers are set with the other method.", nameof(type));
        byte[] bytes = Encoding.UTF8.GetBytes(text);
        if (kind == SfoType.Text) bytes = [.. bytes, 0];
        SetData(key, bytes, maxLength, kind);
    }

    /// <summary>Sets a 32-bit number. Negative numbers are stored as their unsigned value.</summary>
    public void Set(string key, long number)
    {
        if (number is < int.MinValue or > uint.MaxValue) throw new UserException(T($"{key}: {number} is not a 32-bit number."));
        byte[] field = new byte[4];
        BinaryPrimitives.WriteUInt32LittleEndian(field, unchecked((uint)number));
        Put(new SfoEntry(key, SfoType.Number, field, 4));
    }

    /// <summary>Sets the bytes of a value, for data that is no text.</summary>
    public void SetData(string key, ReadOnlySpan<byte> data, int? maxLength = null, SfoType type = SfoType.TextUnterminated)
    {
        int size = maxLength ?? (Find(key) is { IsNumber: false } present ? present.MaxLength : Math.Max(SfoKeys.UsualLength(key, Console) ?? 0, Aligned(data.Length)));
        if (data.Length > size)
        {
            int zero = type == SfoType.Text ? 1 : 0;
            throw new UserException(T($"{key} is too long: {data.Length - zero} bytes, but the field holds only {size - zero}. Letters outside of A to Z need more than one byte."));
        }
        byte[] field = new byte[size];
        data.CopyTo(field);
        Put(new SfoEntry(key, type, field, data.Length));
    }

    /// <summary>Changes the name of a parameter and keeps its value.</summary>
    public void Rename(string key, string newKey)
    {
        if (key == newKey || Find(key) is not { } entry) return;
        CheckKey(newKey);
        if (Find(newKey) is not null) throw new UserException(T($"{newKey} already exists."));
        entries.Remove(entry);
        Put(new SfoEntry(newKey, entry.Type, entry.Field.ToArray(), entry.Length));
    }

    public bool Remove(string key) => entries.RemoveAll(e => e.Key == key) > 0;

    public byte[] ToBytes()
    {
        int keyTable = HeaderSize + (entries.Count * IndexSize);
        int valueTable = Aligned(keyTable + entries.Sum(e => Encoding.UTF8.GetByteCount(e.Key) + 1));
        byte[] data = new byte[valueTable + entries.Sum(e => Aligned(e.MaxLength))];
        var span = data.AsSpan();
        BinaryPrimitives.WriteUInt32LittleEndian(span, Magic);
        BinaryPrimitives.WriteUInt32LittleEndian(span[4..], version);
        BinaryPrimitives.WriteInt32LittleEndian(span[8..], keyTable);
        BinaryPrimitives.WriteInt32LittleEndian(span[12..], valueTable);
        BinaryPrimitives.WriteInt32LittleEndian(span[16..], entries.Count);
        int key = 0, value = 0;
        for (int i = 0; i < entries.Count; i++)
        {
            var entry = entries[i];
            var index = span[(HeaderSize + (i * IndexSize))..];
            BinaryPrimitives.WriteUInt16LittleEndian(index, checked((ushort)key));
            BinaryPrimitives.WriteUInt16LittleEndian(index[2..], (ushort)entry.Type);
            BinaryPrimitives.WriteInt32LittleEndian(index[4..], entry.Length);
            BinaryPrimitives.WriteInt32LittleEndian(index[8..], entry.MaxLength);
            BinaryPrimitives.WriteInt32LittleEndian(index[12..], value);
            key += Encoding.UTF8.GetBytes(entry.Key, span[(keyTable + key)..]) + 1;
            entry.Field.CopyTo(span[(valueTable + value)..]);
            value += Aligned(entry.MaxLength);
        }
        return data;
    }

    public void Save(string path) => OutputFile.WriteAllBytes(path, ToBytes());

    /// <summary>A copy that can be changed without touching this file.</summary>
    public SfoFile Clone()
    {
        var copy = new SfoFile { version = version };
        copy.entries.AddRange(entries);
        return copy;
    }

    private void Put(SfoEntry entry)
    {
        CheckKey(entry.Key);
        int index = entries.FindIndex(e => e.Key == entry.Key);
        if (index >= 0) { entries[index] = entry; return; }
        // The consoles expect the keys in alphabetical order.
        index = entries.FindIndex(e => string.CompareOrdinal(e.Key, entry.Key) > 0);
        entries.Insert(index < 0 ? entries.Count : index, entry);
    }

    private static void CheckKey(string key)
    {
        if (key.Length is 0 or > 255 || !key.All(c => char.IsAsciiLetterOrDigit(c) || c is '_' or '-' or '.')) throw new UserException(T($"\"{key}\" is not a valid parameter name. Use capital letters, digits and _."));
    }

    private static int Aligned(int size) => (size + 3) & ~3;

    private static UserException Damaged() => new(T("The PARAM.SFO file is damaged."));
}
