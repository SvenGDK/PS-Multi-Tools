namespace PSMultiTools.Core.Common;

/// <summary>
/// A file that only appears under its final name when it is complete. Without <see cref="Commit"/> the partial file is deleted.
/// </summary>
public sealed class OutputFile : IDisposable
{
    private readonly string temporary;
    private bool finished;

    public OutputFile(string path, long expectedSize = 0)
    {
        FinalPath = Path.GetFullPath(path);
        // The new file takes the place of the old one. With a link it has to be the file behind it, otherwise the link would be gone and its
        // file unchanged.
        if (File.Exists(FinalPath) && File.ResolveLinkTarget(FinalPath, returnFinalTarget: true) is { Exists: true } file) FinalPath = file.FullName;
        if (Directory.Exists(FinalPath)) throw new UserException(T($"{FinalPath} is a folder, not a file."));
        string folder = Path.GetDirectoryName(FinalPath)!;
        Folders.Create(folder);
        if (expectedSize > 0) DiskSpace.Require(folder, expectedSize);
        temporary = Path.Combine(folder, $".{Path.GetFileName(FinalPath)}.{Guid.NewGuid():N}.part");
        Stream = new FileStream(temporary, FileMode.CreateNew, FileAccess.ReadWrite, FileShare.Read, 1 << 20);
    }

    public string FinalPath { get; }

    public FileStream Stream { get; }

    /// <summary>Closes the file and gives it the final name. An existing file is replaced.</summary>
    public string Commit()
    {
        Stream.Dispose();
        File.Move(temporary, FinalPath, overwrite: true);
        finished = true;
        return FinalPath;
    }

    public void Dispose()
    {
        if (finished) return;
        finished = true;
        Stream.Dispose();
        try { File.Delete(temporary); }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { App.AppLog.Error($"Could not delete {temporary}", ex); }
    }

    /// <summary>Writes a small file in one step.</summary>
    public static void WriteAllBytes(string path, ReadOnlySpan<byte> data)
    {
        using var output = new OutputFile(path);
        output.Stream.Write(data);
        output.Commit();
    }

    /// <summary>Writes a UTF-8 text file without byte order mark.</summary>
    public static void WriteAllText(string path, string text) => WriteAllBytes(path, System.Text.Encoding.UTF8.GetBytes(text));
}
