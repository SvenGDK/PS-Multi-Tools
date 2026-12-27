using Microsoft.Win32.SafeHandles;

namespace PSMultiTools.Core.Drives;

/// <summary>What Linux and macOS have in common.</summary>
internal static class UnixDrive
{
    public static void Read(SafeFileHandle drive, long position, Span<byte> data)
    {
        while (data.Length > 0)
        {
            int read = RandomAccess.Read(drive, data, position);
            if (read == 0) throw new EndOfStreamException();
            position += read;
            data = data[read..];
        }
    }
}
