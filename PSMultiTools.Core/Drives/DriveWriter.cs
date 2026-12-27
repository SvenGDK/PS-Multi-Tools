using System.Buffers;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Drives;

/// <summary>Writes a disk image to a USB drive and compares the drive with the image afterwards.</summary>
public static class DriveWriter
{
    private const int BlockSize = 4 << 20;

    /// <summary>Finds everything that speaks against writing, without touching the drive. Null when nothing does.</summary>
    public static string? FindProblem(string image, UsbDrive drive)
    {
        var file = new FileInfo(image);
        if (!file.Exists) return T($"{image} does not exist or cannot be read.");
        if (file.Size == 0) return T($"{file.Name} is empty.");
        if (file.Size > drive.Size) return T($"{file.Name} has {ByteSize.Format(file.Size)}, but the drive holds only {ByteSize.Format(drive.Size)}.");
        return drive.Holds(image) ? T($"{file.Name} is on the drive that would be overwritten. Copy it to another drive first.") : null;
    }

    /// <summary>
    /// Writes the image. Directly before, the list of drives is read again. The chosen drive has to be in it with the same name, serial number and size.
    /// </summary>
    /// <param name="path">Path of the chosen drive.</param>
    /// <param name="identity">Its <see cref="UsbDrive.Identity"/> at the time of the confirmation.</param>
    /// <returns>The drive that was written.</returns>
    public static async Task<UsbDrive> WriteAsync(string image, string path, string identity, IDriveAccess access, Operation operation)
    {
        operation.Begin(T("Checking the drive"));
        var drive = (await access.ListAsync(operation.Token).ConfigureAwait(false)).FirstOrDefault(d => d.Path == path)
            ?? throw new UserException(T("The chosen drive is not connected anymore. Nothing was written."));
        if (drive.Identity != identity) throw new UserException(T($"A different drive is connected now: {drive.Description}. Nothing was written. Choose the drive again."));
        if (FindProblem(image, drive) is { } problem) throw new UserException(problem);

        using var source = new FileStream(image, FileMode.Open, FileAccess.Read, FileShare.Read, 1, FileOptions.SequentialScan);
        operation.Log(T($"Image: {image}, {ByteSize.Format(source.Length)}"));
        operation.Log(T($"Drive: {drive.Description}, {drive.Path}"));
        operation.Begin(T("Unmounting the drive"));
        using var target = await access.OpenAsync(drive, operation).ConfigureAwait(false);
        byte[] data = ArrayPool<byte>.Shared.Rent(BlockSize), read = ArrayPool<byte>.Shared.Rent(BlockSize);
        bool isChanged = false, isWritten = false;
        try
        {
            long size = source.Length, total = size * 2;
            operation.Report(0, total, T($"Writing to {drive.Name}"));
            foreach (var (position, count, filled) in Blocks(source, data, drive.SectorSize))
            {
                isChanged = true;
                target.Write(position, data.AsSpan(0, filled));
                operation.Report(position + count, total);
            }
            operation.Report(size, total, T("Waiting for the drive"));
            target.Flush();
            isWritten = true;
            operation.Log(T($"{ByteSize.Format(size)} was written."));

            operation.Report(size, total, T("Comparing the drive with the image"));
            foreach (var (position, count, filled) in Blocks(source, data, drive.SectorSize))
            {
                target.Read(position, read.AsSpan(0, filled));
                int same = data.AsSpan(0, count).CommonPrefixLength(read.AsSpan(0, count));
                if (same < count) throw new UserException(T($"The drive does not hold what was written. The first wrong byte is at {position + same:N0}. The drive is damaged or its real size is smaller than it says."));
                operation.Report(size + position + count, total);
            }
            operation.Log(T("The drive has the same content as the image."));
            target.Refresh();
        }
        catch (OperationCanceledException ex) when (isWritten) { throw new UserException(T("The image was written, but the comparison was stopped."), ex); }
        catch (Exception ex) when (isChanged && ex is OperationCanceledException or IOException or UnauthorizedAccessException)
        {
            string reason = ex is OperationCanceledException ? T("Writing was stopped.") : T($"Writing failed. {UserException.Describe(ex)}");
            throw new UserException(Sentences(reason, T("The content of the drive is incomplete now. Write the image again or format the drive.")), ex);
        }
        finally
        {
            ArrayPool<byte>.Shared.Return(data);
            ArrayPool<byte>.Shared.Return(read);
        }
        return drive;
    }

    /// <summary>Reads the image from the start in blocks. The last one is filled with zeros up to a whole sector.</summary>
    private static IEnumerable<(long Position, int Count, int Filled)> Blocks(Stream source, byte[] data, int sectorSize)
    {
        source.Position = 0;
        for (long position = 0; position < source.Length;)
        {
            int count = source.ReadAtLeast(data.AsSpan(0, BlockSize), BlockSize, throwOnEndOfStream: false);
            if (count == 0) throw new EndOfStreamException();
            int filled = (count + sectorSize - 1) / sectorSize * sectorSize;
            data.AsSpan(count, filled - count).Clear();
            yield return (position, count, filled);
            position += count;
        }
    }
}
