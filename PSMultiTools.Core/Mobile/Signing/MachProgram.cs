using System.Buffers.Binary;

namespace PSMultiTools.Core.Mobile.Signing;

/// <summary>A program for iPhone and iPad in the format Mach-O, as far as a signature needs it.</summary>
internal sealed class MachProgram
{
    private const uint Magic = 0xFEEDFACF, Arm64 = 0x0100000C, Segment = 0x19, Signature = 0x1D;
    private const int HeaderSize = 32, SegmentSize = 72, SectionSize = 80, SignatureCommandSize = 16, MemoryPage = 0x4000, Alignment = 16;
    private readonly byte[] data;
    private readonly int linkEdit, signatureCommand;

    /// <summary>The part of the file that the signature covers. The signature itself begins behind it.</summary>
    public int CodeLength { get; }

    /// <summary>Place and size of the part that the processor runs.</summary>
    public (long Start, long Size) Code { get; }

    private MachProgram(byte[] data, int linkEdit, int signatureCommand, int codeLength, (long, long) code)
        => (this.data, this.linkEdit, this.signatureCommand, CodeLength, Code) = (data, linkEdit, signatureCommand, codeLength, code);

    public static bool IsProgram(ReadOnlySpan<byte> start) => start.Length >= 4 && BinaryPrimitives.ReadUInt32LittleEndian(start) == Magic;

    /// <summary>Reads the program and makes room for the entry of a signature when it has none.</summary>
    public static MachProgram Read(byte[] file)
    {
        try
        {
            if (!IsProgram(file) || Number(file, 4) != Arm64) throw Unknown();
            int commands = (int)Number(file, 16), end = HeaderSize + (int)Number(file, 20), linkEdit = 0, signature = 0, firstData = int.MaxValue;
            (long, long) code = default;
            for (int i = 0, at = HeaderSize; i < commands; i++)
            {
                uint kind = Number(file, at);
                if (kind == Signature) signature = at;
                if (kind == Segment)
                {
                    var name = file.AsSpan(at + 8, 16).TrimEnd((byte)0);
                    if (name.SequenceEqual("__LINKEDIT"u8)) linkEdit = at;
                    if (name.SequenceEqual("__TEXT"u8)) code = (Long(file, at + 40), Long(file, at + 48));
                    for (int section = 0; section < Number(file, at + 64); section++)
                        if ((int)Number(file, at + SegmentSize + (section * SectionSize) + 48) is > 0 and var offset) firstData = Math.Min(firstData, offset);
                }
                at += (int)Number(file, at + 4);
            }
            if (linkEdit == 0 || code.Item2 == 0) throw Unknown();
            if (signature != 0) return new MachProgram(file, linkEdit, signature, (int)Number(file, signature + 8), code);

            if (end + SignatureCommandSize > firstData || file.AsSpan(end, SignatureCommandSize).ContainsAnyExcept((byte)0)) throw Unknown();
            BinaryPrimitives.WriteUInt32LittleEndian(file.AsSpan(end), Signature);
            BinaryPrimitives.WriteInt32LittleEndian(file.AsSpan(end + 4), SignatureCommandSize);
            BinaryPrimitives.WriteInt32LittleEndian(file.AsSpan(16), commands + 1);
            BinaryPrimitives.WriteInt32LittleEndian(file.AsSpan(20), end - HeaderSize + SignatureCommandSize);
            return new MachProgram(file, linkEdit, end, (file.Length + Alignment - 1) / Alignment * Alignment, code);
        }
        catch (Exception ex) when (ex is ArgumentException or IndexOutOfRangeException or OverflowException) { throw Unknown(ex); }
    }

    private static InvalidDataException Unknown(Exception? inner = null) => new(T("The program file of the app has an unknown format."), inner);

    private static uint Number(byte[] data, int at) => BinaryPrimitives.ReadUInt32LittleEndian(data.AsSpan(at));

    private static long Long(byte[] data, int at) => BinaryPrimitives.ReadInt64LittleEndian(data.AsSpan(at));

    /// <summary>The whole file with empty space for a signature of this size.</summary>
    public byte[] MakeRoom(int size)
    {
        size = (size + Alignment - 1) / Alignment * Alignment;
        byte[] result = new byte[CodeLength + size];
        data.AsSpan(0, Math.Min(data.Length, CodeLength)).CopyTo(result);
        BinaryPrimitives.WriteInt32LittleEndian(result.AsSpan(signatureCommand + 8), CodeLength);
        BinaryPrimitives.WriteInt32LittleEndian(result.AsSpan(signatureCommand + 12), size);
        long length = result.Length - Long(result, linkEdit + 40);
        BinaryPrimitives.WriteInt64LittleEndian(result.AsSpan(linkEdit + 32), (length + MemoryPage - 1) / MemoryPage * MemoryPage);
        BinaryPrimitives.WriteInt64LittleEndian(result.AsSpan(linkEdit + 48), length);
        return result;
    }
}
