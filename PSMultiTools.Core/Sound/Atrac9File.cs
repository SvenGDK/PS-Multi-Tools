using System.Buffers.Binary;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Sound.Atrac9;

namespace PSMultiTools.Core.Sound;

/// <summary>Sample format of a WAV file.</summary>
public enum WaveFormat
{
    Pcm16,
    Pcm24,
    Float32,
}

/// <summary>ATRAC9 sound (.at9), for example the home screen music snd0.at9 of PS4 and PS5.</summary>
public sealed class Atrac9File
{
    private readonly string path;
    private readonly byte[] config;
    private readonly long dataStart;
    private readonly long dataSize;
    private readonly int delay;

    private Atrac9File(string path, SoundInfo info, byte[] config, long dataStart, long dataSize, int delay)
        => (this.path, Info, this.config, this.dataStart, this.dataSize, this.delay) = (path, info, config, dataStart, dataSize, delay);

    public SoundInfo Info { get; }

    public static Atrac9File Open(string path)
    {
        var parts = RiffFile.Read(path);
        var info = SoundInfo.Read(parts, path);
        if (!info.IsAtrac9 || parts.Format.Length < 48) throw new UserException(T($"{Path.GetFileName(path)} is not an AT9 file."));
        // The extension of the format has the version at 44 and four bytes of settings for the decoder at 44 + 4.
        return new Atrac9File(path, info, parts.Format.AsSpan(44, 4).ToArray(), parts.DataStart, parts.DataSize, parts.Delay);
    }

    /// <summary>Writes a WAV file. Loop points are kept.</summary>
    public void SaveWave(string target, WaveFormat format, Operation operation)
    {
        var decoder = new Atrac9Decoder();
        try { decoder.Initialize(config); }
        catch (Exception ex) when (ex is InvalidDataException or IndexOutOfRangeException) { throw Damaged(ex); }

        int channels = decoder.Config.ChannelCount, rate = decoder.Config.SampleRate, bytes = format switch { WaveFormat.Pcm16 => 2, WaveFormat.Pcm24 => 3, _ => 4 };
        int samples = decoder.Config.SuperframeSamples;
        byte[] packed = new byte[decoder.Config.SuperframeBytes];
        long frames = dataSize / packed.Length, count = Math.Min(Info.Samples, Math.Max(0, (frames * samples) - delay)), size = count * channels * bytes;
        if (count == 0) throw new UserException(T($"{Path.GetFileName(path)} has no sound data."));
        if (size > uint.MaxValue - 1024) throw new UserException(T("The sound is too long for a WAV file."));

        using var input = File.OpenRead(path);
        input.Position = dataStart;
        using var output = new OutputFile(target, size);
        output.Stream.Write(Header(channels, rate, bytes, format, (uint)size));

        double[][] pcm = [.. Enumerable.Range(0, channels).Select(_ => new double[samples])];
        byte[] block = new byte[samples * channels * bytes];
        long skip = delay, left = count;
        for (long frame = 0; frame < frames && left > 0; frame++)
        {
            input.ReadExactly(packed);
            try { decoder.Decode(packed, pcm); }
            catch (Exception ex) when (ex is InvalidDataException or IndexOutOfRangeException) { throw Damaged(ex); }
            int from = (int)Math.Min(skip, samples), take = (int)Math.Min(samples - from, left), at = 0;
            (skip, left) = (skip - from, left - take);
            for (int s = from; s < from + take; s++)
                foreach (double[] channel in pcm) at += Write(block.AsSpan(at), channel[s], format);
            output.Stream.Write(block, 0, at);
            operation.Report(frame + 1, frames);
        }
        if ((size & 1) != 0) output.Stream.WriteByte(0);
        output.Commit();
    }

    private UserException Damaged(Exception reason) => new(T($"{Path.GetFileName(path)} is damaged and cannot be decoded."), reason);

    private static int Write(Span<byte> target, double sample, WaveFormat format)
    {
        switch (format)
        {
            case WaveFormat.Pcm16:
                BinaryPrimitives.WriteInt16LittleEndian(target, (short)Math.Clamp(Math.Floor(sample + 0.5), short.MinValue, short.MaxValue));
                return 2;
            case WaveFormat.Pcm24:
                int value = (int)Math.Clamp(Math.Floor((sample * 256) + 0.5), -8388608, 8388607);
                (target[0], target[1], target[2]) = ((byte)value, (byte)(value >> 8), (byte)(value >> 16));
                return 3;
            default:
                BinaryPrimitives.WriteSingleLittleEndian(target, (float)(sample / 32768));
                return 4;
        }
    }

    private byte[] Header(int channels, int rate, int bytes, WaveFormat format, uint size)
    {
        var header = new MemoryStream();
        using var writer = new BinaryWriter(header);
        writer.Write("RIFF"u8);
        writer.Write(36 + (Info.Loop is null ? 0u : 68u) + size + (size & 1));
        writer.Write("WAVEfmt "u8);
        writer.Write(16);
        writer.Write((ushort)(format == WaveFormat.Float32 ? 3 : 1));
        writer.Write((ushort)channels);
        writer.Write(rate);
        writer.Write(rate * channels * bytes);
        writer.Write((ushort)(channels * bytes));
        writer.Write((ushort)(bytes * 8));
        if (Info.Loop is var (first, last))
        {
            // Sampler part with one loop: nine numbers, then id, type, first and last sample, fraction and count.
            writer.Write("smpl"u8);
            writer.Write(60);
            foreach (int value in (int[])[0, 0, 1_000_000_000 / rate, 60, 0, 0, 0, 1, 0, 0, 0, (int)first, (int)last, 0, 0]) writer.Write(value);
        }
        writer.Write("data"u8);
        writer.Write(size);
        return header.ToArray();
    }
}
