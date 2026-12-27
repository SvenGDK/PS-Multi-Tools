namespace PSMultiTools.Core.Common;

/// <summary>Checks free space before large files are written.</summary>
public static class DiskSpace
{
    /// <summary>Free bytes for a folder, or null when the system cannot tell.</summary>
    public static long? Free(string folder)
    {
        try
        {
            string full = Path.GetFullPath(folder);
            var drive = DriveInfo.GetDrives()
                .Where(d => d.IsReady && full.StartsWith(d.RootDirectory.FullName, OperatingSystem.IsWindows() ? StringComparison.OrdinalIgnoreCase : StringComparison.Ordinal))
                .MaxBy(d => d.RootDirectory.FullName.Length);
            return drive?.AvailableFreeSpace;
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or ArgumentException) { return null; }
    }

    /// <summary>Stops with a clear message when the folder has not enough space.</summary>
    public static void Require(string folder, long bytes)
    {
        if (Free(folder) is { } free && free < bytes)
            throw new UserException(T($"Not enough space in {folder}. Needed: {ByteSize.Format(bytes)}, free: {ByteSize.Format(free)}."));
    }
}
