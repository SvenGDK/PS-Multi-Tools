using System.Globalization;
using System.Text;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Ps3;

/// <summary>
/// Gives the entries of a TAR archive the owner and the checksums that PS3 firmware archives have, so the archive can go back into a firmware file.
/// </summary>
/// <remarks>
/// The owner depends on the version of the firmware. The first entry that still has one of Sony tells which one the archive needs. Without such an entry it is the one of firmware 3.55.
/// The rights and times stay. They differ inside the archives of Sony, too.
/// </remarks>
public static class TarFixer
{
    private const int BlockSize = 512;

    private static readonly byte[] Firmware355 = CreateHeader("0001752\00001274\0"u8, "pup_tool"u8, "psnes"u8);

    /// <summary>Changes the archive in place.</summary>
    /// <returns>Names of all entries.</returns>
    public static IReadOnlyList<string> Fix(string path, Operation operation)
    {
        using var file = new FileStream(path, FileMode.Open, FileAccess.ReadWrite, FileShare.None);
        var headers = ReadHeaders(file, operation);
        if (headers.Count == 0) throw new UserException(T($"{Path.GetFileName(path)} is not a TAR archive."));

        byte[] model = headers.Select(h => h.Header).FirstOrDefault(HasOwnerOfSony) ?? Firmware355;
        var names = new List<string>();
        foreach (var (position, header) in headers)
        {
            operation.ThrowIfCancelled();
            string name = header.Bytes.ZeroTerminated(0, 100), owner = Owner(header);
            FixHeader(header, model);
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

    /// <param name="model">A header with the owner that all entries get.</param>
    private static void FixHeader(Span<byte> header, ReadOnlySpan<byte> model)
    {
        // The IDs of user and group. Further behind follow the word "ustar", the names of both and the number of the device.
        model[0x6C..0x7C].CopyTo(header[0x6C..]);
        model[0x101..0x159].CopyTo(header[0x101..]);
        Encoding.ASCII.GetBytes(Convert.ToString(Checksum(header), 8).PadLeft(6, '0') + "\0 ", header[0x94..]);
    }

    private static byte[] CreateHeader(ReadOnlySpan<byte> ids, ReadOnlySpan<byte> user, ReadOnlySpan<byte> group)
    {
        byte[] header = new byte[BlockSize];
        ids.CopyTo(header.AsSpan(0x6C));
        "ustar  "u8.CopyTo(header.AsSpan(0x101));
        user.CopyTo(header.AsSpan(0x109));
        group.CopyTo(header.AsSpan(0x129));
        return header;
    }

    /// <summary>True for an owner from an archive of Sony.</summary>
    private static bool HasOwnerOfSony(byte[] header)
    {
        if (!header.AsSpan(0x101, 8).SequenceEqual("ustar  \0"u8)) return false;
        var owner = (User: header.ZeroTerminated(0x109, 32), UserId: ReadOctal(header.AsSpan(0x6C, 8)), Group: header.ZeroTerminated(0x129, 32), GroupId: ReadOctal(header.AsSpan(0x74, 8)));
        // Firmware 3.42, 3.55 and later. Older programs wrote the rights 0644 (420) in the place of the user ID.
        if (owner is { Group: "psnes", GroupId: 700 }) return owner.UserId is not (null or 420);
        // All other versions, vsh.tar of every version, and the archives inside of firmware 4.46. Their rights also tell what an entry is, which the programs of today leave out.
        return ReadOctal(header.AsSpan(0x64, 8)) >= 0x4000 && owner is ("root", 0, "root", 0) or ("tetsu", 500, "tetsu", 500);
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
