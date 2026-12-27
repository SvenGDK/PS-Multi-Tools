using System.ComponentModel;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

namespace PSMultiTools.Core.Psx.Drives;

/// <summary>
/// Raw access to a drive of Windows with the functions of the system. The file classes of .NET are made for files: they ask devices for
/// things such as a length, and it is not documented how they treat positions on a device.
/// </summary>
public sealed partial class WindowsRawDrive : IRawDrive
{
    private const uint GenericRead = 0x80000000, GenericWrite = 0x40000000, ShareReadWrite = 3, OpenExisting = 3, WriteThrough = 0x80000000;
    private readonly SafeFileHandle handle;
    private readonly string path;

    public WindowsRawDrive(string path, bool writable)
    {
        this.path = path;
        handle = CreateFile(path, GenericRead | (writable ? GenericWrite : 0), ShareReadWrite, 0, OpenExisting, writable ? WriteThrough : 0, 0);
        if (handle.IsInvalid) throw Error(T($"{path} could not be opened."));
    }

    public byte[] Read(long sector, int count)
    {
        ArgumentOutOfRangeException.ThrowIfNegative(sector);
        byte[] data = new byte[checked(count * RawDrive.SectorSize)];
        Seek(sector);
        for (int done = 0; done < data.Length;)
        {
            if (!ReadFile(handle, ref data[done], (uint)(data.Length - done), out uint read, 0)) throw Error(T($"{path} could not be read."));
            if (read == 0) throw new EndOfStreamException();
            done += (int)read;
        }
        return data;
    }

    public void Write(long sector, ReadOnlySpan<byte> data)
    {
        ArgumentOutOfRangeException.ThrowIfNegative(sector);
        if (data.Length == 0 || data.Length % RawDrive.SectorSize != 0) throw new ArgumentException("Drives are written in whole sectors.", nameof(data));
        Seek(sector);
        if (!WriteFile(handle, in MemoryMarshal.GetReference(data), (uint)data.Length, out uint written, 0) || written != data.Length) throw Error(T($"{path} could not be written."));
    }

    public void Flush()
    {
        if (!FlushFileBuffers(handle)) throw Error(T($"{path} could not be written."));
    }

    public void Dispose() => handle.Dispose();

    private void Seek(long sector)
    {
        long wanted = sector * RawDrive.SectorSize;
        if (!SetFilePointerEx(handle, wanted, out long position, 0) || position != wanted) throw Error(T($"{path} could not be read."));
    }

    private static IOException Error(string problem)
    {
        int code = Marshal.GetLastPInvokeError();
        string text = Sentences(problem, new Win32Exception(code).Message);
        return code == 5 ? new IOException(text, new UnauthorizedAccessException(text)) : new IOException(text);
    }

    [LibraryImport("kernel32.dll", EntryPoint = "CreateFileW", SetLastError = true, StringMarshalling = StringMarshalling.Utf16)]
    private static partial SafeFileHandle CreateFile(string path, uint access, uint share, nint security, uint disposition, uint flags, nint template);

    [LibraryImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool SetFilePointerEx(SafeFileHandle file, long distance, out long position, uint origin);

    [LibraryImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool ReadFile(SafeFileHandle file, ref byte buffer, uint size, out uint read, nint overlapped);

    [LibraryImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool WriteFile(SafeFileHandle file, in byte buffer, uint size, out uint written, nint overlapped);

    [LibraryImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool FlushFileBuffers(SafeFileHandle file);
}
