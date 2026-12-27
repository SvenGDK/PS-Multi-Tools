using System.Globalization;

namespace PSMultiTools.Core.Common;

/// <summary>Sizes of files and folders, and readable texts for sizes and speeds.</summary>
public static class ByteSize
{
    /// <summary>1536 becomes "1.5 KB". Units are based on 1024, as in Windows Explorer.</summary>
    public static string Format(long bytes)
    {
        if (bytes < 0) return "-" + Format(-bytes);
        double value = bytes;
        int unit = 0;
        while (value >= 1024 && unit < 4) { value /= 1024; unit++; }
        string format = unit == 0 ? "0" : value >= 100 ? "0" : value >= 10 ? "0.0" : "0.00";
        string number = value.ToString(format, CultureInfo.CurrentCulture);
        return unit switch { 0 => T($"{number} B"), 1 => T($"{number} KB"), 2 => T($"{number} MB"), 3 => T($"{number} GB"), _ => T($"{number} TB") };
    }

    public static string FormatSpeed(double bytesPerSecond) => T($"{Format((long)bytesPerSecond)}/s");

    /// <summary>Remaining time as "12 s", "3 min 05 s" or "1 h 20 min".</summary>
    public static string FormatTime(TimeSpan time) => time.TotalSeconds < 60 ? T($"{Math.Max(1, (int)time.TotalSeconds)} s")
        : time.TotalHours < 1 ? T($"{(int)time.TotalMinutes} min {time.Seconds:00} s")
        : T($"{(int)time.TotalHours} h {time.Minutes:00} min");

    extension(FileInfo file)
    {
        /// <summary>
        /// Size of the content. <see cref="FileInfo.Length"/> of a link is that of the link itself, which is only some bytes. Zero when the
        /// link leads nowhere.
        /// </summary>
        public long Size
        {
            get
            {
                if (!file.Exists || !file.Attributes.HasFlag(FileAttributes.ReparsePoint)) return file.Length;
                try
                {
                    using var content = File.OpenHandle(file.FullName, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
                    return RandomAccess.GetLength(content);
                }
                catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { return 0; }
            }
        }
    }

    /// <summary>Size of a file, also when the path is a link to it.</summary>
    public static long OfFile(string path) => new FileInfo(path).Size;

    /// <summary>Total size of a folder. Folders without access count as empty.</summary>
    public static long OfFolder(string folder, CancellationToken token = default)
    {
        if (!Directory.Exists(folder)) return 0;
        long total = 0;
        foreach (var file in FolderTree.Files(folder))
        {
            token.ThrowIfCancellationRequested();
            total += file.Size;
        }
        return total;
    }
}
