using DiscUtils.Udf;

namespace PSMultiTools.Core.Discs;

/// <summary>Reads UDF, for images without ISO 9660.</summary>
internal sealed class UdfFiles : IDiscFiles
{
    private readonly UdfReader reader;

    private UdfFiles(UdfReader reader) => this.reader = reader;

    public string VolumeLabel => reader.VolumeLabel ?? "";

    /// <summary>Null when there is no UDF file system.</summary>
    public static UdfFiles? Read(Stream data)
    {
        try { return UdfReader.Detect(data) ? new UdfFiles(new UdfReader(data, 2048)) : null; }
        catch (Exception ex) when (IsDamage(ex)) { return null; }
    }

    public IReadOnlyList<DiscEntry>? List(string folder)
    {
        string path = folder.Replace('/', '\\');
        if (path.Length > 0 && !reader.DirectoryExists(path)) return null;
        var folders = reader.GetDirectories(path).Select(d => new DiscEntry(ToEntryPath(d), true, 0, -1));
        return [.. folders, .. reader.GetFiles(path).Select(f => new DiscEntry(ToEntryPath(f), false, reader.GetFileLength(f), -1))];
    }

    public Stream Open(DiscEntry file) => reader.OpenFile(file.Path.Replace('/', '\\'), FileMode.Open, FileAccess.Read);

    /// <summary>The reader uses the separator of the system it runs on.</summary>
    private static string ToEntryPath(string path) => path.Replace('\\', '/').Trim('/');

    /// <summary>The reader checks little, so a damaged disc leads to all kinds of errors.</summary>
    private static bool IsDamage(Exception ex)
        => ex is IOException or InvalidDataException or ArgumentException or IndexOutOfRangeException or NullReferenceException or NotSupportedException or NotImplementedException;
}
