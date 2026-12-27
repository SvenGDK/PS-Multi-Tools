using System.IO.Hashing;
using System.Security.Cryptography;

namespace PSMultiTools.Core.Common;

/// <summary>CRC-32, MD5, SHA-1 and SHA-256 of a file.</summary>
public sealed record FileChecksums(uint Crc32, string Md5, string Sha1, string Sha256)
{
    public string Crc32Text => Crc32.ToString("X8", System.Globalization.CultureInfo.InvariantCulture);

    /// <summary>Calculates all four values in one pass.</summary>
    public static FileChecksums Of(string path, Operation operation)
    {
        using var file = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 20, FileOptions.SequentialScan);
        var crc = new Crc32();
        using var md5 = IncrementalHash.CreateHash(HashAlgorithmName.MD5);
        using var sha1 = IncrementalHash.CreateHash(HashAlgorithmName.SHA1);
        using var sha256 = IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
        byte[] buffer = new byte[1 << 20];
        long done = 0;
        for (int read; (read = file.Read(buffer)) > 0;)
        {
            var part = buffer.AsSpan(0, read);
            crc.Append(part); md5.AppendData(part); sha1.AppendData(part); sha256.AppendData(part);
            operation.Report(done += read, file.Length);
        }
        return new FileChecksums(crc.GetCurrentHashAsUInt32(), Convert.ToHexString(md5.GetHashAndReset()), Convert.ToHexString(sha1.GetHashAndReset()), Convert.ToHexString(sha256.GetHashAndReset()));
    }
}

/// <summary>Checksums of data in memory.</summary>
public static class Checksums
{
    public static uint Crc32(ReadOnlySpan<byte> data) => System.IO.Hashing.Crc32.HashToUInt32(data);
}
