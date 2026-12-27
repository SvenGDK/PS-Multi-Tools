namespace PSMultiTools.Core.Common;

/// <summary>Creates folders on every system.</summary>
public static class Folders
{
    /// <summary>
    /// Creates a folder with all folders above it when it does not exist. The Linux layer of FreeBSD denies the access to an existing folder
    /// like /tmp, or to a drive that is mounted as /games, when it should be created again.
    /// </summary>
    public static void Create(string path)
    {
        if (!Directory.Exists(path)) Directory.CreateDirectory(path);
    }
}
