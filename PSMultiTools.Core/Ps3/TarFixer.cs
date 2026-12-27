using System.Globalization;
using System.Text;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Ps3;

/// <summary>
/// Gives the entries of a TAR archive the owner and the checksums that PS3 firmware archives have, so the archive can go back into a firmware file.
/// </summary>
public static class TarFixer
{
    private const int BlockSize = 512;

    /// <summary>Changes the archive in place.</summary>
    /// <returns>Names of all entries.</returns>
    public static IReadOnlyList<string> Fix(string path, Operation operation)
    {
        using var file = new FileStream(path, FileMode.Open, FileAccess.ReadWrite, FileShare.None);
        var headers = ReadHeaders(file, operation);
        if (headers.Count == 0) throw new UserException(T($"{Path.GetFileName(path)} is not a TAR archive."));

        var names = new List<string>();
        foreach (var (position, header) in headers)
        {
            operation.ThrowIfCancelled();
            string name = header.Bytes.ZeroTerminated(0, 100), owner = Owner(header);
            FixHeader(header);
            file.Position = position;
            file.Write(header);
            operation.Log(owner == Owner(header) ? name : T($"{name}: {owner} becomes {Owner(header)}"));
            names.Add(name);
        }
        return names;
    }

    /// <summary>All headers are checked before the first one is written.</summary>
    private static List<(long Position, byte[] Header)> ReadHeaders(Stream file, Operation operation)
    {
        var headers = new List<(long, byte[])>();
        for (long position = 0; position + BlockSize <= file.Length;)
        {
            operation.Report(position, file.Length, T("Reading the archive"));
            byte[] header = file.ReadAt(position, BlockSize);
            if (header[0] == 0) break;
            // A wrong checksum is repaired, but without the word "ustar" as well this is no entry of an archive.
            if (ReadOctal(header.AsSpan(0x7C, 12)) is not { } size || (ReadOctal(header.AsSpan(0x94, 8)) != Checksum(header) && !header.AsSpan(0x101, 5).SequenceEqual("ustar"u8)))
            {
                if (headers.Count == 0) return headers;
                throw new UserException(T($"The archive is damaged: there is no valid entry at position {position}. Nothing was changed."));
            }
            headers.Add((position, header));
            position += BlockSize + ((size + BlockSize - 1) / BlockSize * BlockSize);
        }
        return headers;
    }

    private static void FixHeader(Span<byte> header)
    {
        "0000644"u8.CopyTo(header[0x6C..]);
        "0001274"u8.CopyTo(header[0x74..]);
        "ustar  \0"u8.CopyTo(header[0x101..]);
        Put(header.Slice(0x109, 32), "make_pup2"u8);
        Put(header.Slice(0x129, 32), "psnes"u8);
        header.Slice(0x149, 16).Clear();
        header.Slice(0x94, 8).Fill((byte)' ');
        string sum = "0" + Convert.ToString(Checksum(header), 8);
        Encoding.ASCII.GetBytes(sum.AsSpan(0, Math.Min(7, sum.Length)), header[0x94..]);
        header[0x94 + Math.Min(7, sum.Length)] = 0;
    }

    private static void Put(Span<byte> field, ReadOnlySpan<byte> text)
    {
        field.Clear();
        text.CopyTo(field);
    }

    private static string Owner(ReadOnlySpan<byte> header) => $"{header.ZeroTerminated(0x109, 32)}({Id(header, 0x6C)}):{header.ZeroTerminated(0x129, 32)}({Id(header, 0x74)})";

    private static string Id(ReadOnlySpan<byte> header, int offset) => (ReadOctal(header.Slice(offset, 8)) ?? 0).ToString(CultureInfo.InvariantCulture);

    /// <summary>Sum of all bytes, with spaces in the place of the checksum.</summary>
    private static int Checksum(ReadOnlySpan<byte> header)
    {
        int sum = 8 * ' ';
        for (int i = 0; i < BlockSize; i++) if (i is < 0x94 or >= 0x9C) sum += header[i];
        return sum;
    }

    private static long? ReadOctal(ReadOnlySpan<byte> field)
    {
        long value = 0;
        bool any = false;
        foreach (byte b in field)
        {
            if (b is >= (byte)'0' and <= (byte)'7') { value = (value * 8) + b - '0'; any = true; }
            else if (b is 0 or (byte)' ') { if (any) break; }
            else return null;
        }
        return any ? value : null;
    }
}
