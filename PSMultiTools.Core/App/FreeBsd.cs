using System.Runtime.InteropServices;
using System.Text;

namespace PSMultiTools.Core.App;

/// <summary>
/// FreeBSD runs the Linux version of this program in its Linux layer. .NET then reports Linux, although drives, sound and network
/// connections are only known to the programs of FreeBSD.
/// </summary>
public static partial class FreeBsd
{
    private const int FieldSize = 65;
    private const int FieldCount = 6;
    private const int VersionField = 3;

    /// <summary>For example "FreeBSD 15.0-RELEASE". Null on every other system.</summary>
    public static string? Version { get; } = ReadVersion();

    /// <summary>True when the program runs on FreeBSD.</summary>
    public static bool IsHost => Version is not null;

    /// <summary>Name and version of the system for the log and for error reports.</summary>
    public static string SystemText => Version is null ? RuntimeInformation.OSDescription : T($"{Version} with {RuntimeInformation.OSDescription}");

    private static string? ReadVersion()
    {
        if (!OperatingSystem.IsLinux()) return null;
        byte[] names = new byte[FieldSize * FieldCount];
        return uname(names) == 0 ? Parse(names) : null;
    }

    /// <summary>The Linux layer still answers with the version text of FreeBSD: "FreeBSD 15.0-RELEASE releng/15.0-n280995 GENERIC".</summary>
    internal static string? Parse(ReadOnlySpan<byte> names)
    {
        var field = names.Slice(VersionField * FieldSize, FieldSize);
        int end = field.IndexOf((byte)0);
        string text = Encoding.ASCII.GetString(end < 0 ? field : field[..end]);
        return text.StartsWith("FreeBSD ", StringComparison.Ordinal) ? string.Join(' ', text.Split(' ', 3).Take(2)) : null;
    }

    [LibraryImport("libc")]
    private static partial int uname(byte[] names);
}
