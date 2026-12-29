using System.Buffers.Binary;
using System.Runtime.CompilerServices;

namespace PSMultiTools.Core.Imaging;

/// <summary>
/// Reads a JPEG XR stream bit by bit, the highest bit of a byte first. The fast loops keep <see cref="Bits"/> and <see cref="Count"/> in local variables and write them back.
/// </summary>
internal sealed unsafe class JpegXrBitReader(byte* data, int length)
{
    private int position;

    /// <summary>The next bits, the first one is the highest. Bits below <see cref="Count"/> can be set already, they are the correct ones.</summary>
    internal ulong Bits;

    /// <summary>Number of usable bits in <see cref="Bits"/>, at least 56 after <see cref="Refill"/>.</summary>
    internal int Count;

    /// <summary>The next whole byte that was not used yet.</summary>
    public int Position => position - (Count >> 3);

    /// <summary>More bits were used than the file has. The reader itself goes on with zeros.</summary>
    public bool IsPastEnd => Position > length;

    public int Remaining => Math.Max(0, length - Position);

    /// <summary>Goes to a place in the file, false when it is outside.</summary>
    public bool TryStart(int offset)
    {
        if (offset < 0 || offset > length) return false;
        (position, Bits, Count) = (offset, 0, 0);
        return true;
    }

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    public void Refill()
    {
        if (position <= length - 8)
        {
            Bits |= BinaryPrimitives.ReverseEndianness(Unsafe.ReadUnaligned<ulong>(data + position)) >> Count;
            position += (63 - Count) >> 3;
            Count |= 56;
        }
        else RefillAtEnd();
    }

    /// <summary>Reads up to 32 bits.</summary>
    public int Read(int count)
    {
        if (Count < count) Refill();
        // Two shifts, because a shift by 64 does nothing.
        int value = (int)(Bits >> 1 >> (63 - count));
        Bits <<= count;
        Count -= count;
        return value;
    }

    public bool ReadFlag() => Read(1) != 0;

    /// <summary>Goes on with the next whole byte.</summary>
    public void Align() => Read(Count & 7);

    private void RefillAtEnd()
    {
        for (; Count <= 56; Count += 8, position++)
            if (position < length) Bits |= (ulong)data[position] << (56 - Count);
    }
}
