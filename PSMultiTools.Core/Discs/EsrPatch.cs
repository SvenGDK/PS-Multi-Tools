using System.Buffers.Binary;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Discs;

/// <summary>State of an image for <see cref="EsrPatch"/>.</summary>
/// <param name="IsPatched">True when the image contains the patch.</param>
/// <param name="IsAreaFree">False when the sectors that the patch uses contain data. Removing the patch cannot bring this data back.</param>
public sealed record EsrState(bool IsPatched, bool IsAreaFree);

/// <summary>
/// Adds the DVD video structure that ESR needs to a PS2 DVD image, and removes it. A few sectors at the start of the image change.
/// The result is the same as that of esrpatch and esrunpatch.
/// </summary>
public static class EsrPatch
{
    private const int SectorSize = 2048;

    // UDF describes the disc twice: the partition is in sector 34 and in its copy in sector 50. Both originals are kept in free sectors.
    private const int Partition = 34;
    private const int PartitionCopy = 50;
    private const int Backup = 14;
    private const int BackupCopy = 15;

    /// <summary>Sector of the video structure. The patched partition starts here.</summary>
    private const int Video = 128;
    private const int VideoSectors = 12;

    /// <summary>Checks whether an image can be patched and whether it is.</summary>
    public static EsrState Check(string path)
    {
        using var image = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read);
        string name = Path.GetFileName(path);
        if (image.Length < (Video + VideoSectors) * SectorSize) throw new UserException(T($"{name} is too small for a PS2 DVD image."));
        if (!HasUdf(image)) throw new UserException(T($"{name} has no UDF part. Only images of PS2 DVDs with 2048 bytes per sector can be patched, not CD games."));
        bool isPatched = IsPartition(Read(image, Backup));
        foreach (int sector in new[] { Partition, PartitionCopy })
            if (!IsPartition(Read(image, sector))) throw new UserException(T($"The UDF part of {name} is not built like that of a PS2 DVD. The image was not changed."));
        return new EsrState(isPatched, isPatched || (IsEmpty(image, Backup, 2) && IsEmpty(image, Video, VideoSectors)));
    }

    /// <summary>Adds the patch to the file itself.</summary>
    public static void Apply(string path)
    {
        if (Check(path).IsPatched) throw new UserException(T($"{Path.GetFileName(path)} is already patched."));
        byte[] video = VideoStructure();
        using var image = OpenForWriting(path);
        byte[] first = Read(image, Partition), second = Read(image, PartitionCopy);
        // The originals are stored first. When something goes wrong after that, removing the patch brings them back.
        Write(image, Backup, first);
        Write(image, BackupCopy, second);
        Write(image, Video, video);
        Write(image, Partition, Redirect(first));
        Write(image, PartitionCopy, Redirect(second));
        image.Flush(flushToDisk: true);
    }

    /// <summary>Removes the patch from the file itself.</summary>
    public static void Remove(string path)
    {
        if (!Check(path).IsPatched) throw new UserException(T($"{Path.GetFileName(path)} is not patched."));
        using var image = OpenForWriting(path);
        Write(image, Partition, Read(image, Backup));
        Write(image, PartitionCopy, Read(image, BackupCopy));
        Write(image, Backup, new byte[2 * SectorSize]);
        Write(image, Video, new byte[VideoSectors * SectorSize]);
        image.Flush(flushToDisk: true);
    }

    /// <summary>Lets the partition start at the video structure.</summary>
    private static byte[] Redirect(byte[] descriptor)
    {
        byte[] changed = [.. descriptor];
        BinaryPrimitives.WriteUInt16LittleEndian(changed.AsSpan(188), Video);
        int length = Math.Min((int)changed.Bytes.U16Le(10), SectorSize - 16);
        BinaryPrimitives.WriteUInt16LittleEndian(changed.AsSpan(8), Crc16(changed.AsSpan(16, length)));
        // The fifth byte is the sum of the other 15 bytes of the tag.
        byte sum = 0;
        for (int i = 0; i < 16; i++) if (i != 4) sum += changed[i];
        changed[4] = sum;
        return changed;
    }

    /// <summary>CRC-16 with the polynomial 0x1021, as UDF uses it.</summary>
    private static ushort Crc16(ReadOnlySpan<byte> data)
    {
        ushort crc = 0;
        foreach (byte value in data)
        {
            crc ^= (ushort)(value << 8);
            for (int bit = 0; bit < 8; bit++) crc = (ushort)((crc & 0x8000) != 0 ? (crc << 1) ^ 0x1021 : crc << 1);
        }
        return crc;
    }

    /// <summary>The marks of the file systems are in the sectors from 17 on.</summary>
    private static bool HasUdf(Stream image)
    {
        for (int sector = 17; sector < 80; sector++) if (Read(image, sector).AsSpan(1, 3).SequenceEqual("NSR"u8)) return true;
        return false;
    }

    /// <summary>Partition descriptor of UDF: tag 5 with the content "+NSR02" or "+NSR03".</summary>
    private static bool IsPartition(byte[] sector) => sector.Bytes.U16Le(0) == 5 && sector.AsSpan(25, 4).SequenceEqual("+NSR"u8);

    private static bool IsEmpty(Stream image, int sector, int count) => image.ReadAt((long)sector * SectorSize, count * SectorSize).AsSpan().IndexOfAnyExcept((byte)0) < 0;

    private static byte[] Read(Stream image, int sector) => image.ReadAt((long)sector * SectorSize, SectorSize);

    private static void Write(Stream image, int sector, byte[] data)
    {
        image.Position = (long)sector * SectorSize;
        image.Write(data);
    }

    private static FileStream OpenForWriting(string path) => new(path, FileMode.Open, FileAccess.ReadWrite, FileShare.Read);

    /// <summary>A folder VIDEO_TS with an empty video, starting with its UDF structures.</summary>
    private static byte[] VideoStructure()
    {
        using var stream = typeof(EsrPatch).Assembly.GetManifestResourceStream("PSMultiTools.Core.Data.Ps2.esr-dvd-video.bin")!;
        byte[] data = new byte[VideoSectors * SectorSize];
        stream.ReadExactly(data);
        return data;
    }
}
