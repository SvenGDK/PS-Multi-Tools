using PSMultiTools.Core.Common;
using SharpCompress.Archives;
using SharpCompress.Common;
using SharpCompress.Readers;

namespace PSMultiTools.Core.Archives;

/// <summary>Reads ZIP, 7z, RAR, TAR and GZ archives without external programs.</summary>
public static class ArchiveExtractor
{
    private static readonly string[] Extensions = [".zip", ".7z", ".rar", ".tar", ".gz", ".tgz", ".xz", ".bz2"];

    public static bool IsArchive(string path) => FileNames.HasExtension(path, Extensions);

    /// <summary>Number of files inside.</summary>
    public static IReadOnlyList<string> List(string archivePath)
    {
        using var archive = Open(archivePath);
        return [.. archive.Entries.Where(e => !e.IsDirectory && e.Key is not null).Select(e => e.Key!)];
    }

    /// <summary>Extracts everything. Entries that point outside of the target folder are refused.</summary>
    /// <returns>Number of extracted files.</returns>
    public static int Extract(string archivePath, string targetFolder, Operation operation, Func<string, bool>? filter = null)
    {
        operation.Begin(T($"Opening {Path.GetFileName(archivePath)}"));
        using var archive = Open(archivePath);
        if (archive.Entries.Any(e => e.IsEncrypted)) throw new UserException(T("The archive is protected by a password. Extract it with an archive program."));
        long total = Math.Max(1, archive.TotalUncompressSize);
        Folders.Create(targetFolder);
        DiskSpace.Require(targetFolder, archive.TotalUncompressSize);

        int count = 0;
        long done = 0;
        try
        {
            if (archive.IsSolid || archive.Type == ArchiveType.SevenZip)
            {
                // One pass over all entries is the only fast way for solid archives.
                using var reader = archive.ExtractAllEntries();
                while (reader.MoveToNextEntry()) Save(reader.Entry, reader.OpenEntryStream);
            }
            else foreach (var entry in archive.Entries) Save(entry, entry.OpenEntryStream);
        }
        catch (Exception ex) when (ex is SharpCompressException or InvalidOperationException or IndexOutOfRangeException or InvalidDataException)
        {
            throw new UserException(T($"{Path.GetFileName(archivePath)} is damaged or uses an unknown compression method."), ex);
        }
        operation.Report(total, total);
        return count;

        void Save(IEntry entry, Func<Stream> open)
        {
            operation.ThrowIfCancelled();
            if (entry.Key is not { Length: > 0 } key || (filter is not null && !filter(key))) return;
            string target = FileNames.CombineInside(targetFolder, key);
            if (entry.IsDirectory) { Folders.Create(target); return; }

            operation.Report(done, total, T($"Extracting {Path.GetFileName(target)}"));
            using var output = new OutputFile(target);
            using (var source = open())
            {
                byte[] buffer = new byte[1 << 17];
                for (int read; (read = source.Read(buffer)) > 0;)
                {
                    output.Stream.Write(buffer, 0, read);
                    operation.Report(done += read, total);
                }
            }
            output.Commit();
            if (entry.LastModifiedTime is { } time && time.Year > 1980) File.SetLastWriteTime(target, time);
            count++;
        }
    }

    private static IArchive Open(string path)
    {
        try { return ArchiveFactory.Open(path, new ReaderOptions { LeaveStreamOpen = false }); }
        catch (Exception ex) when (ex is SharpCompressException or InvalidOperationException or InvalidDataException) { throw new UserException(T($"{Path.GetFileName(path)} is not a readable archive."), ex); }
    }
}
