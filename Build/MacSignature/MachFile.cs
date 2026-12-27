using System.Buffers.Binary;
using System.Security.Cryptography;
using System.Text;

namespace MacSignature;

/// <summary>Programs and libraries of macOS.</summary>
public static class MachFile
{
    public const uint Arm64 = 0x0100000C;
    public const uint X64 = 0x01000007;

    /// <summary>Length of the hash that names a signed file.</summary>
    public const int CodeHashSize = 20;

    private const uint FatMagic = 0xCAFEBABE;
    private const uint Magic = 0xFEEDFACF;
    private const uint ExecutableType = 2;
    private const uint SegmentCommand = 0x19;
    private const uint SignatureCommand = 0x1D;
    private const int SignatureCommandSize = 16;
    private const int HeaderSize = 32;
    private const int SegmentSize = 72;
    private const int SectionSize = 80;
    private const int HashSize = 32;
    private const int DirectorySize = 88;

    // Marks of the parts of a signature.
    private const uint SignatureMark = 0xFADE0CC0;
    private const uint DirectoryMark = 0xFADE0C02;
    private const uint RequirementsMark = 0xFADE0C01;
    private const uint CertificateMark = 0xFADE0B01;

    /// <summary>True for files with the parts of one or more processors.</summary>
    public static bool IsMachFile(ReadOnlySpan<byte> head)
        => head.Length >= 4 && (BinaryPrimitives.ReadUInt32LittleEndian(head) == Magic || BinaryPrimitives.ReadUInt32BigEndian(head) == FatMagic);

    /// <summary>Returns only the part for one processor. A file that has nothing else stays as it is.</summary>
    /// <param name="name">Name of the file for messages.</param>
    public static byte[] Thin(byte[] file, uint processor, string name = "The file")
    {
        if (BinaryPrimitives.ReadUInt32BigEndian(file) != FatMagic)
        {
            if (Read(file, 4) != processor) throw new InvalidDataException($"{name} is for another processor.");
            return file;
        }
        int count = BinaryPrimitives.ReadInt32BigEndian(file.AsSpan(4));
        for (int at = 8; at < 8 + (count * 20); at += 20)
        {
            if (BinaryPrimitives.ReadUInt32BigEndian(file.AsSpan(at)) != processor) continue;
            int offset = BinaryPrimitives.ReadInt32BigEndian(file.AsSpan(at + 8)), size = BinaryPrimitives.ReadInt32BigEndian(file.AsSpan(at + 12));
            return file[offset..(offset + size)];
        }
        throw new InvalidDataException($"{name} has no part for this processor.");
    }

    /// <summary>
    /// Adds or replaces the signature by one without a certificate. macOS calls it "ad hoc". It proves that the file is complete, not who
    /// has made it.
    /// </summary>
    /// <param name="infoPlist">Info.plist of the bundle, only for its main program.</param>
    /// <param name="resources">List with the hashes of all other files of the bundle, only for its main program.</param>
    /// <param name="codeHash">Hash that names the signed file in the list of a bundle.</param>
    public static byte[] Sign(byte[] file, string identifier, byte[]? infoPlist, byte[]? resources, out byte[] codeHash)
    {
        if (Read(file, 0) != Magic) throw new InvalidDataException($"{identifier} is not a file for one processor, so it cannot be signed.");
        int signatureAt = -1, linkEditAt = -1, textAt = -1, contentAt = file.Length, headerEnd = HeaderSize;
        for (int i = 0; i < Read(file, 16); i++, headerEnd += (int)Read(file, headerEnd + 4))
        {
            uint command = Read(file, headerEnd);
            if (command == SignatureCommand) signatureAt = headerEnd;
            if (command != SegmentCommand) continue;
            string name = Encoding.ASCII.GetString(file, headerEnd + 8, 16).TrimEnd('\0');
            if (name == "__TEXT") textAt = headerEnd;
            if (name == "__LINKEDIT") linkEditAt = headerEnd;
            for (int section = 0; section < Read(file, headerEnd + 64); section++)
            {
                // Sections that only exist in memory have no place in the file.
                if (Read(file, headerEnd + SegmentSize + (section * SectionSize) + 48) is > 0 and var offset) contentAt = Math.Min(contentAt, (int)offset);
            }
        }
        if (linkEditAt < 0 || textAt < 0) throw new InvalidDataException($"{identifier} has no place for a signature.");
        if (signatureAt < 0)
        {
            if (contentAt - headerEnd < SignatureCommandSize) throw new InvalidDataException($"The header of {identifier} has no room for a signature.");
            file = WithSignatureCommand(file, headerEnd);
            signatureAt = headerEnd;
        }

        // Everything before the signature is divided into pages, and every page gets a hash.
        int end = (int)Read(file, signatureAt + 8), pageShift = Read(file, 4) == Arm64 ? 14 : 12, pageSize = 1 << pageShift, pages = (end + pageSize - 1) / pageSize;
        byte[] name0 = Encoding.UTF8.GetBytes(identifier + '\0');
        int specialCount = resources is null ? 2 : 3;
        int hashesAt = DirectorySize + name0.Length + (specialCount * HashSize), directorySize = hashesAt + (pages * HashSize);
        const int partsAt = 12 + (3 * 8), requirementsSize = 12, certificateSize = 8;
        int size = partsAt + directorySize + requirementsSize + certificateSize, room = (size + 15) & ~15;

        byte[] result = new byte[end + room];
        file.AsSpan(0, end).CopyTo(result);
        long linkEditSize = end + room - BinaryPrimitives.ReadInt64LittleEndian(file.AsSpan(linkEditAt + 40));
        BinaryPrimitives.WriteInt32LittleEndian(result.AsSpan(signatureAt + 12), room);
        BinaryPrimitives.WriteInt64LittleEndian(result.AsSpan(linkEditAt + 48), linkEditSize);
        BinaryPrimitives.WriteInt64LittleEndian(result.AsSpan(linkEditAt + 32), (linkEditSize + pageSize - 1) / pageSize * pageSize);

        var signature = result.AsSpan(end);
        Write(signature, SignatureMark, (uint)size, 3, 0, partsAt, 2, (uint)(partsAt + directorySize), 0x10000, (uint)(partsAt + directorySize + requirementsSize));
        var requirements = signature.Slice(partsAt + directorySize, requirementsSize);
        Write(requirements, RequirementsMark, requirementsSize, 0);
        Write(signature.Slice(partsAt + directorySize + requirementsSize, certificateSize), CertificateMark, certificateSize);

        const uint version = 0x20400, withoutCertificate = 2;
        var directory = signature.Slice(partsAt, directorySize);
        Write(directory, DirectoryMark, (uint)directorySize, version, withoutCertificate, (uint)hashesAt, DirectorySize, (uint)specialCount, (uint)pages, (uint)end);
        (directory[36], directory[37], directory[39]) = (HashSize, 2, (byte)pageShift);
        BinaryPrimitives.WriteInt64BigEndian(directory[64..], BinaryPrimitives.ReadInt64LittleEndian(file.AsSpan(textAt + 40)));
        BinaryPrimitives.WriteInt64BigEndian(directory[72..], BinaryPrimitives.ReadInt64LittleEndian(file.AsSpan(textAt + 48)));
        BinaryPrimitives.WriteInt64BigEndian(directory[80..], Read(file, 12) == ExecutableType ? 1 : 0);
        name0.CopyTo(directory[DirectorySize..]);
        // The hashes of other parts stand in front of those of the pages, in the opposite order.
        if (infoPlist is not null) SHA256.HashData(infoPlist, directory.Slice(hashesAt - HashSize, HashSize));
        SHA256.HashData(requirements, directory.Slice(hashesAt - (2 * HashSize), HashSize));
        if (resources is not null) SHA256.HashData(resources, directory.Slice(hashesAt - (3 * HashSize), HashSize));
        for (int i = 0; i < pages; i++) SHA256.HashData(result.AsSpan(i * pageSize, Math.Min(pageSize, end - (i * pageSize))), directory.Slice(hashesAt + (i * HashSize), HashSize));
        codeHash = SHA256.HashData(directory)[..CodeHashSize];
        return result;
    }

    /// <summary>Libraries for Intel processors can come without a signature. Their header has no entry for it.</summary>
    private static byte[] WithSignatureCommand(byte[] file, int headerEnd)
    {
        byte[] result = new byte[(file.Length + 15) & ~15];
        file.CopyTo(result);
        BinaryPrimitives.WriteUInt32LittleEndian(result.AsSpan(16), Read(file, 16) + 1);
        BinaryPrimitives.WriteUInt32LittleEndian(result.AsSpan(20), Read(file, 20) + SignatureCommandSize);
        BinaryPrimitives.WriteUInt32LittleEndian(result.AsSpan(headerEnd), SignatureCommand);
        BinaryPrimitives.WriteUInt32LittleEndian(result.AsSpan(headerEnd + 4), SignatureCommandSize);
        BinaryPrimitives.WriteInt32LittleEndian(result.AsSpan(headerEnd + 8), result.Length);
        return result;
    }

    private static uint Read(byte[] file, int at) => BinaryPrimitives.ReadUInt32LittleEndian(file.AsSpan(at));

    private static void Write(Span<byte> target, params ReadOnlySpan<uint> values)
    {
        for (int i = 0; i < values.Length; i++) BinaryPrimitives.WriteUInt32BigEndian(target[(i * 4)..], values[i]);
    }
}
