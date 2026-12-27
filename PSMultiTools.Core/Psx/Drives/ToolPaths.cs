using System.Runtime.InteropServices;
using System.Text;
using PSMultiTools.Core.App;

namespace PSMultiTools.Core.Psx.Drives;

/// <summary>A folder for the files of one job. Programs that read and write in their working folder run here.</summary>
public sealed class WorkFolder : IDisposable
{
    public string Path { get; } = AppPaths.CacheFolder("PSX", Guid.NewGuid().ToString("N")[..12]);

    public string this[string name] => System.IO.Path.Combine(Path, name);

    public void Dispose()
    {
        try { Directory.Delete(Path, recursive: true); }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { AppLog.Error($"{Path} could not be deleted", ex); }
    }
}

/// <summary>Paths for programs that run with other rights or do not know all letters.</summary>
public static partial class ToolPaths
{
    /// <summary>
    /// The letters that older programs for Windows know. They depend on the language of Windows, not on the one of this program. Nothing means that there is no limit.
    /// </summary>
    public static Encoding? SystemLetters => OperatingSystem.IsWindows() ? CodePagesEncodingProvider.Instance.GetEncoding(0) : null;

    /// <summary>hdl_dump only knows <see cref="SystemLetters"/>. False means that a file needs a link with a simple name.</summary>
    public static bool IsReadable(string path) => Ascii.IsValid(path) || SystemLetters is not { } letters || letters.GetString(letters.GetBytes(path)) == path;

    /// <summary>
    /// The helper with administrator rights does not see the network drives of the user. "Z:\Games" becomes "\\server\share\Games".
    /// </summary>
    public static string WithoutDriveLetter(string path)
    {
        if (!OperatingSystem.IsWindows() || path.Length < 3 || path[1] != ':') return path;
        char[] share = new char[1024];
        int length = share.Length;
        return WNetGetConnection(path[..2], share, ref length) == 0 ? new string(share).Split('\0')[0] + path[2..] : path;
    }

    [LibraryImport("mpr.dll", EntryPoint = "WNetGetConnectionW", StringMarshalling = StringMarshalling.Utf16)]
    private static partial int WNetGetConnection(string drive, [Out] char[] share, ref int length);
}
