using System.Buffers.Binary;
using System.Globalization;
using System.Text;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Discs;
using PSMultiTools.Core.Formats;

namespace PSMultiTools.Core.Ps3;

/// <summary>What <see cref="Ps3IsoTools.Patch"/> has changed.</summary>
public sealed record Ps3PatchResult(bool ParametersChanged, IReadOnlyList<string> Programs);

/// <summary>Extracts PS3 disc images and changes the firmware they ask for.</summary>
public static class Ps3IsoTools
{
    /// <summary>Firmware versions a disc can be changed to.</summary>
    public static IReadOnlyList<string> PatchVersions { get; } = ["4.21", "4.25", "4.30", "4.31", "4.40", "4.41", "4.46", "4.50", "4.53", "4.55", "4.60"];

    /// <summary>Programs up to this version can be changed.</summary>
    private const ulong HighestVersion = 49000;

    /// <summary>Extracts all files.</summary>
    /// <param name="iso">The image.</param>
    /// <param name="targetFolder">Folder for the content, it is created when missing.</param>
    /// <param name="splitLargeFiles">Writes files over 4 GB in parts (.66600, .66601 ...) for FAT32 drives. Backup managers read such games.</param>
    /// <param name="operation">Progress, log and cancellation.</param>
    /// <param name="largeFile">Files from this size on are split.</param>
    /// <param name="partSize">Size of a part.</param>
    /// <returns>Number of files.</returns>
    public static int Extract(Ps3Iso iso, string targetFolder, bool splitLargeFiles, Operation operation, long largeFile = SplitFiles.GameFileLimit, long partSize = SplitFiles.GameFilePartSize)
    {
        operation.Begin(T("Reading the file list"));
        var entries = iso.AllEntries();
        long total = entries.Sum(e => e.Size), done = 0;
        Folders.Create(targetFolder);
        DiskSpace.Require(targetFolder, total);
        var oldParts = FindOldParts(targetFolder, entries);
        foreach (var folder in entries.Where(e => e.IsFolder)) Folders.Create(FileNames.CombineInside(targetFolder, folder.Path));

        int count = 0;
        // Reading in the order of the disc is faster than in the order of the names.
        foreach (var entry in entries.Where(e => !e.IsFolder).OrderBy(e => e.FirstSector))
        {
            string target = FileNames.CombineInside(targetFolder, entry.Path);
            using var source = iso.OpenFile(entry);
            int parts = 0;
            if (splitLargeFiles && entry.Size >= largeFile)
            {
                parts = ExtractInParts(source, target, entry, partSize, operation, done, total);
                // An earlier extraction may have written the complete file.
                if (File.Exists(target)) File.Delete(target);
            }
            else
            {
                using var output = new OutputFile(target);
                source.CopyBytesTo(output.Stream, entry.Size, operation, done, Math.Max(1, total), T($"Extracting {entry.Name}"));
                output.Commit();
            }
            foreach (var (number, old) in oldParts[target]) if (number >= parts) File.Delete(old);
            operation.Log(ListOf([entry.Path, ByteSize.Format(entry.Size)]));
            done += entry.Size;
            count++;
        }
        operation.Report(1, 1);
        return count;
    }

    /// <summary>
    /// Changes the required firmware in PARAM.SFO and in the plain header of all programs when it is higher than <paramref name="version"/>.
    /// Nothing is written when one of the programs cannot be changed.
    /// </summary>
    /// <param name="iso">An image that was opened for writing.</param>
    /// <param name="version">One of <see cref="PatchVersions"/>, for example "4.21".</param>
    /// <param name="operation">Progress, log and cancellation.</param>
    public static Ps3PatchResult Patch(Ps3Iso iso, string version, Operation operation)
    {
        if (iso.IsEncrypted == true) throw new UserException(T("The image is encrypted. Decrypt it first, then change the firmware version."));
        var number = Version.Parse(version);
        ulong firmware = (ulong)((number.Major * 10000) + (number.Minor * 100));
        string text = string.Create(CultureInfo.InvariantCulture, $"{number.Major:00}.{number.Minor:00}00");

        operation.Begin(T("Reading the programs"));
        var changes = new List<(long Position, byte[] Data, string Message)>();
        var programs = new List<string>();
        bool parameters = false;
        var entries = iso.AllEntries().Where(e => !e.IsFolder).ToList();
        for (int i = 0; i < entries.Count; i++)
        {
            operation.Report(i, entries.Count, entries[i].Path);
            var entry = entries[i];
            if (entry.Name.Equals("PARAM.SFO", StringComparison.OrdinalIgnoreCase))
            {
                if (FindVersionField(iso, entry, text) is not { } field) continue;
                changes.Add((field.Position, field.Data, T($"{entry.Path}: {field.Old} becomes {text}")));
                parameters = true;
            }
            else if (IsProgram(entry.Name) && FindFirmware(iso, entry) is { } program && program.Firmware > firmware)
            {
                if (program.Firmware > HighestVersion) throw new UserException(T($"{entry.Path} needs firmware {program.Text}. Programs for firmware above 4.90 cannot be changed."));
                byte[] data = new byte[8];
                BinaryPrimitives.WriteUInt64BigEndian(data, firmware);
                changes.Add((program.Position, data, T($"{entry.Path}: {program.Text} becomes {version}")));
                programs.Add(entry.Path);
            }
        }

        operation.ThrowIfCancelled();
        foreach (var (position, data, message) in changes)
        {
            iso.Data.Position = position;
            iso.Data.Write(data);
            operation.Log(message);
        }
        iso.Data.Flush();
        operation.Report(1, 1);
        return new Ps3PatchResult(parameters, programs);
    }

    private static bool IsProgram(string name) => name.Equals("EBOOT.BIN", StringComparison.OrdinalIgnoreCase) || FileNames.HasExtension(name, ".self", ".sprx");

    /// <summary>The position of PS3_SYSTEM_VER in the image when its value is higher than the wanted one.</summary>
    private static (long Position, byte[] Data, string Old)? FindVersionField(Ps3Iso iso, DiscEntry entry, string wanted)
    {
        if (entry.Size > 1 << 20 || iso.ReadFile(entry.Path) is not { } data || SfoFile.TryParse(data)?.Find("PS3_SYSTEM_VER") is not { IsNumber: false } field) return null;
        if (string.CompareOrdinal(field.Text, wanted) <= 0 || field.MaxLength < wanted.Length) return null;
        // The value table is searched, so everything else in the file stays as it is.
        int offset = OffsetOf(data, "PS3_SYSTEM_VER");
        return (PositionOf(entry, offset), Encoding.ASCII.GetBytes(wanted), field.Text);
    }

    private static int OffsetOf(byte[] sfo, string key)
    {
        var data = sfo.Bytes;
        int keys = (int)data.U32Le(8), values = (int)data.U32Le(12), count = (int)data.U32Le(16);
        for (int i = 0; i < count; i++)
        {
            var index = data[(20 + (i * 16))..];
            if (data.ZeroTerminated(keys + index.U16Le(0), 64) == key) return values + (int)index.U32Le(12);
        }
        throw new UserException(T("The PARAM.SFO file is damaged."));
    }

    private static (long Position, ulong Firmware, string Text)? FindFirmware(Ps3Iso iso, DiscEntry entry)
    {
        using var stream = iso.OpenFile(entry);
        // Unsigned programs and other files with these names have nothing to change.
        if (entry.Size < 0x70 || stream.ReadAt(0, 4).Bytes.U32Be(0) != SelfFile.Magic) return null;
        stream.Position = 0;
        var self = SelfFile.Read(stream);
        return self is { Firmware: { } firmware, FirmwarePosition: { } position } ? (PositionOf(entry, position), firmware, self.FirmwareText) : null;
    }

    private static long PositionOf(DiscEntry entry, long offset)
    {
        foreach (var (start, length) in entry.Parts)
        {
            if (offset < length) return start + offset;
            offset -= length;
        }
        throw new EndOfStreamException();
    }

    /// <returns>Number of parts.</returns>
    private static int ExtractInParts(Stream source, string target, DiscEntry entry, long partSize, Operation operation, long done, long total)
    {
        int count = 0;
        for (long position = 0; position < entry.Size; position += partSize, count++)
        {
            long length = Math.Min(partSize, entry.Size - position);
            using var output = new OutputFile(string.Create(CultureInfo.InvariantCulture, $"{target}.666{count:00}"));
            source.CopyBytesTo(output.Stream, length, operation, done + position, total, T($"Extracting {entry.Name}, part {count + 1}"));
            output.Commit();
        }
        return count;
    }

    /// <summary>
    /// The parts of split files that an earlier extraction has left in a folder, by the path of the complete file. Backup managers would read them together with the new files.
    /// Files of the image itself can have such a name, too, and are no old parts.
    /// </summary>
    private static ILookup<string, (int Number, string Path)> FindOldParts(string targetFolder, IReadOnlyList<DiscEntry> entries)
    {
        var own = entries.Select(e => FileNames.CombineInside(targetFolder, e.Path)).ToHashSet(StringComparer.OrdinalIgnoreCase);
        // Nothing is written into other folders, so they do not matter.
        var folders = entries.Where(e => e.IsFolder).Select(e => FileNames.CombineInside(targetFolder, e.Path)).Prepend(Path.GetFullPath(targetFolder)).Where(Directory.Exists);
        return folders.SelectMany(f => Directory.EnumerateFiles(f, "*.666??", FileNames.TopFiles)).Where(f => !own.Contains(f))
            .Select(f => (Part: SplitFiles.GamePartOf(f), Path: f)).Where(f => f.Part is not null)
            .ToLookup(f => f.Part!.Value.Whole, f => (f.Part!.Value.Number, f.Path), StringComparer.OrdinalIgnoreCase);
    }
}
