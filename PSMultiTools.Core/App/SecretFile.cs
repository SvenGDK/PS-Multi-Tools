using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Runtime.Versioning;

namespace PSMultiTools.Core.App;

/// <summary>A file with keys that only the current user can read. Windows encrypts it for the account of the user, the other systems allow nobody else to open it.</summary>
public static partial class SecretFile
{
    public static void Write(string path, byte[] content)
    {
        if (OperatingSystem.IsWindows()) content = Convert(content, protect: true);
        string next = path + ".new";
        var options = new FileStreamOptions { Mode = FileMode.Create, Access = FileAccess.Write };
        if (!OperatingSystem.IsWindows())
        {
            File.Delete(next);
            options.UnixCreateMode = UnixFileMode.UserRead | UnixFileMode.UserWrite;
        }
        using (var file = new FileStream(next, options)) file.Write(content);
        File.Move(next, path, overwrite: true);
    }

    /// <summary>Null when the file is missing or belongs to another user.</summary>
    public static byte[]? Read(string path)
    {
        try
        {
            if (!File.Exists(path)) return null;
            byte[] content = File.ReadAllBytes(path);
            return OperatingSystem.IsWindows() ? Convert(content, protect: false) : content;
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or Win32Exception)
        {
            AppLog.Error($"{path} cannot be read", ex);
            return null;
        }
    }

    [SupportedOSPlatform("windows")]
    private static unsafe byte[] Convert(byte[] content, bool protect)
    {
        const int NoWindow = 1;
        Blob target = default;
        fixed (byte* data = content)
        {
            var source = new Blob { Size = content.Length, Data = data };
            if (!(protect ? CryptProtectData(&source, null, 0, 0, 0, NoWindow, &target) : CryptUnprotectData(&source, 0, 0, 0, 0, NoWindow, &target))) throw new Win32Exception();
        }
        try { return new ReadOnlySpan<byte>(target.Data, target.Size).ToArray(); }
        finally { Marshal.FreeHGlobal((nint)target.Data); }
    }

    private unsafe struct Blob
    {
        public int Size;
        public byte* Data;
    }

    [LibraryImport("crypt32.dll", StringMarshalling = StringMarshalling.Utf16, SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static unsafe partial bool CryptProtectData(Blob* source, string? description, nint salt, nint reserved, nint window, int flags, Blob* target);

    [LibraryImport("crypt32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static unsafe partial bool CryptUnprotectData(Blob* source, nint description, nint salt, nint reserved, nint window, int flags, Blob* target);
}
