using System.Buffers.Binary;
using System.Text;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Discs;
using PSMultiTools.Core.External;

namespace PSMultiTools.Core.Classics;

/// <summary>
/// A PSP disc for the emulator, which only starts programs that are not encrypted. EBOOT.BIN is replaced while the image is read, the file of the user stays as it is.
/// </summary>
public sealed class PspDisc
{
    private const string ProgramFolder = "PSP_GAME/SYSDIR", ProgramName = "EBOOT.BIN";
    private const int Sector = DiscImage.SectorSize, MaxProgram = 64 << 20;
    private readonly long imageSize;
    private readonly long programStart;
    private readonly long programSize;
    private readonly long recordStart;
    private readonly uint volumeSectors;
    private readonly SortedList<long, byte[]> changes = [];
    private long addedSectors;

    private PspDisc(string path, DiscImage disc)
    {
        Path = path;
        imageSize = disc.Data.Length;
        volumeSectors = disc.Data.ReadAt((16L * Sector) + 80, 4).Bytes.U32Le(0);
        if (disc.Find($"{ProgramFolder}/{ProgramName}") is not { IsFolder: false, FirstSector: > 0 } program || program.Size is 0 or > MaxProgram) return;
        (programStart, programSize) = (program.FirstSector * Sector, program.Size);
        recordStart = FindRecord(disc.Data, disc.Find(ProgramFolder)!.FirstSector * Sector);
        Program = disc.Data.ReadAt(programStart, (int)programSize);
    }

    public string Path { get; }

    /// <summary>Size of the image as it goes into the package.</summary>
    public long Size => addedSectors == 0 ? imageSize : (((imageSize + Sector - 1) / Sector) + addedSectors) * Sector;

    /// <summary>EBOOT.BIN as it is on the disc, or null when there is none.</summary>
    public byte[]? Program { get; }

    /// <summary>True when EBOOT.BIN is encrypted and has to be replaced.</summary>
    public bool IsEncrypted => Program.AsSpan().StartsWith("~PSP"u8);

    public bool IsChanged => changes.Count > 0;

    public static PspDisc Open(string path)
    {
        using var disc = DiscImage.Open(path);
        return new PspDisc(path, disc);
    }

    /// <summary>The complete image with the changes. Compressed images are unpacked while reading.</summary>
    public Stream OpenRead()
    {
        var parts = new List<StreamPart>();
        long position = 0;
        foreach (var (offset, data) in changes)
        {
            if (offset > imageSize) { parts.Add(StreamPart.FromFile(Path, position, imageSize - position)); parts.Add(StreamPart.Zeros(offset - imageSize)); }
            else parts.Add(StreamPart.FromFile(Path, position, offset - position));
            parts.Add(StreamPart.FromBytes(data));
            position = offset + data.Length;
        }
        if (position < imageSize) parts.Add(StreamPart.FromFile(Path, position, imageSize - position));
        return new JoinedStream(parts, static file => DiscImage.OpenSectors(file).Data);
    }

    /// <summary>
    /// Replaces EBOOT.BIN. A program that needs more space than the old one goes to the end of the image, and the entry of the folder points to it.
    /// </summary>
    public void ReplaceProgram(ReadOnlySpan<byte> program)
    {
        if (Program is null) throw new UserException(T("The image has no EBOOT.BIN."));
        if (program.Length is 0 or > MaxProgram) throw new UserException(T("The new EBOOT.BIN has a size that is not possible."));
        changes.Clear();
        long space = Math.Min(Padded(programSize), imageSize - programStart), needed = Padded(program.Length), start = programStart;
        addedSectors = needed <= space ? 0 : needed / Sector;
        if (addedSectors > 0) start = Padded(imageSize);
        byte[] content = new byte[addedSectors > 0 ? needed : space];
        program.CopyTo(content);
        changes[start] = content;
        changes[recordStart + 2] = Both((uint)(start / Sector));
        changes[recordStart + 10] = Both((uint)program.Length);
        if (addedSectors > 0) changes[(16L * Sector) + 80] = Both((uint)Math.Max(volumeSectors, Size / Sector));
    }

    /// <summary>Decrypts EBOOT.BIN with the program pspdecrypt and puts the result into the image.</summary>
    public async Task DecryptProgramAsync(Operation operation)
    {
        if (!IsEncrypted) return;
        string folder = System.IO.Path.Combine(AppPaths.CacheFolder("Classics"), Guid.NewGuid().ToString("N")), file = System.IO.Path.Combine(folder, ProgramName), result = file + ".dec";
        try
        {
            OutputFile.WriteAllBytes(file, Program);
            operation.Begin(T("Decrypting EBOOT.BIN"));
            var run = await ExternalTool.Bundled("pspdecrypt").RunAsync([file], operation, new ToolRunOptions { WorkingDirectory = folder }).ConfigureAwait(false);
            byte[] program = File.Exists(result) ? await File.ReadAllBytesAsync(result, operation.Token).ConfigureAwait(false) : [];
            if (program.Bytes is not [0x7F, (byte)'E', (byte)'L', (byte)'F', ..])
                throw new UserException(Sentences(T("pspdecrypt could not decrypt the EBOOT.BIN of this game."), run.LastLine, T("Turn off \"Decrypt EBOOT.BIN\" to build the package without this step.")));
            ReplaceProgram(program);
        }
        finally
        {
            try { Directory.Delete(folder, recursive: true); }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { AppLog.Error($"{folder} could not be deleted", ex); }
        }
    }

    /// <summary>Position of the directory record of EBOOT.BIN.</summary>
    private static long FindRecord(Stream data, long folder)
    {
        // The first record describes the folder itself, with its size at byte 10.
        long size = data.ReadAt(folder, Sector).Bytes.U32Le(10);
        for (long start = folder; start < folder + size; start += Sector)
        {
            var content = data.ReadAt(start, Sector).Bytes;
            for (int position = 0; position < Sector && content[position] is >= 34 and var length && position + length <= Sector; position += length)
            {
                string name = Encoding.ASCII.GetString(content.Slice(position + 33, Math.Min(content[position + 32], length - 33)));
                if (name.Split(';')[0].Equals(ProgramName, StringComparison.OrdinalIgnoreCase)) return start + position;
            }
        }
        throw new UserException(T("The folder PSP_GAME/SYSDIR of the image is damaged."));
    }

    /// <summary>ISO 9660 stores numbers twice: little-endian and big-endian.</summary>
    private static byte[] Both(uint value)
    {
        byte[] data = new byte[8];
        BinaryPrimitives.WriteUInt32LittleEndian(data, value);
        BinaryPrimitives.WriteUInt32BigEndian(data.AsSpan(4), value);
        return data;
    }

    private static long Padded(long size) => (size + Sector - 1) / Sector * Sector;
}
