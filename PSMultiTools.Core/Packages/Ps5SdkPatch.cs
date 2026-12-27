using System.Buffers.Binary;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Packages;

/// <summary>Versions a program is made for.</summary>
/// <param name="Firmware">Main version, for example 7 for 7.xx.</param>
/// <param name="Ps5">SDK of the PS5 as it is stored in programs.</param>
/// <param name="Ps4">The matching SDK of the PS4, which is stored next to it.</param>
public sealed record Ps5Sdk(int Firmware, uint Ps5, uint Ps4)
{
    /// <summary>The first SDK of each main version.</summary>
    public static IReadOnlyList<Ps5Sdk> All { get; } =
    [
        new(1, 0x01000050, 0x07590001), new(2, 0x02000009, 0x08050001), new(3, 0x03000027, 0x08540001), new(4, 0x04000031, 0x09040001), new(5, 0x05000033, 0x09590001),
        new(6, 0x06000038, 0x10090001), new(7, 0x07000038, 0x10590001), new(8, 0x08000041, 0x11090001), new(9, 0x09000040, 0x11590001), new(10, 0x10000040, 0x12090001),
    ];
}

/// <summary>Result for one program.</summary>
public enum Ps5SdkChange
{
    /// <summary>The versions were changed.</summary>
    Changed,

    /// <summary>The program has the wanted versions already.</summary>
    Same,

    /// <summary>The program does not store a version.</summary>
    NoVersion,
}

/// <summary>Changes the SDK versions in decrypted programs and libraries, so an older firmware accepts them.</summary>
public static class Ps5SdkPatch
{
    private const uint ProgramSegment = 0x61000001;
    private const uint LibrarySegment = 0x61000002;
    private const uint ProgramMark = 0x4942524F;
    private const uint LibraryMark = 0x3C13F4BF;
    private const int HeaderSize = 0x40;
    private const int SegmentSize = 0x38;

    /// <summary>Changes a program in place. Only the two numbers are written.</summary>
    /// <param name="before">The versions found in the file.</param>
    public static Ps5SdkChange Apply(string path, Ps5Sdk target, out (uint Ps5, uint Ps4) before)
    {
        before = default;
        using var file = new FileStream(path, FileMode.Open, FileAccess.ReadWrite, FileShare.None);
        long place = FindVersions(file);
        if (place < 0) return Ps5SdkChange.NoVersion;
        var values = file.ReadAt(place, 8).Bytes;
        before = (values.U32Le(4), values.U32Le(0));
        if (before == (target.Ps5, target.Ps4)) return Ps5SdkChange.Same;
        Span<byte> changed = stackalloc byte[8];
        BinaryPrimitives.WriteUInt32LittleEndian(changed, target.Ps4);
        BinaryPrimitives.WriteUInt32LittleEndian(changed[4..], target.Ps5);
        file.Position = place;
        file.Write(changed);
        return Ps5SdkChange.Changed;
    }

    /// <summary>Position of the PS4 version, the PS5 version follows. -1 when the program has none.</summary>
    private static long FindVersions(FileStream file)
    {
        string name = Path.GetFileName(file.Name);
        var header = file.ReadUpTo(0, HeaderSize).Bytes;
        if (header.Length < HeaderSize) return -1;
        long table = (long)header.U64Le(0x20);
        int count = header.U16Le(0x38);
        if (table <= 0 || table > file.Length - ((long)count * SegmentSize)) throw new UserException(T($"{name} is damaged. Its list of segments is outside of the file."));
        var segments = file.ReadAt(table, count * SegmentSize).Bytes;
        for (int i = 0; i < count; i++)
        {
            uint type = segments.U32Le(i * SegmentSize);
            if (type is not (ProgramSegment or LibrarySegment)) continue;
            long offset = (long)segments.U64Le((i * SegmentSize) + 8);
            if (offset < 0 || offset > file.Length - 4) throw new UserException(T($"{name} is damaged. Its parameters are outside of the file."));
            var values = file.ReadUpTo(offset, 0x18).Bytes;
            uint size = values.U32Le(0);
            // Some libraries have an empty structure.
            if (size == 0 && type == LibrarySegment) return -1;
            if (size < 0x18 || values.Length < 0x18) throw new UserException(T($"{name} has parameters of an unknown size (0x{size:X})."));
            uint mark = values.U32Le(8);
            if (mark != (type == ProgramSegment ? ProgramMark : LibraryMark)) throw new UserException(T($"{name} has unknown parameters (0x{mark:X8})."));
            return offset + 0x10;
        }
        return -1;
    }
}
