using System.Globalization;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Sound;

/// <summary>Format of a WAV or AT9 file.</summary>
/// <param name="Bits">Bits of a sample, 0 for ATRAC9.</param>
/// <param name="Loop">First and last sample of the part that is repeated, or null.</param>
public sealed record SoundInfo(string Codec, int Channels, int SampleRate, int Bits, long Samples, (long First, long Last)? Loop = null)
{
    public bool IsAtrac9 => Codec == "ATRAC9";
    public TimeSpan Duration => SampleRate > 0 ? TimeSpan.FromSeconds((double)Samples / SampleRate) : TimeSpan.Zero;

    public static SoundInfo Read(string path) => Read(RiffFile.Read(path), path);

    internal static SoundInfo Read(RiffFile file, string path)
    {
        var format = file.Format.Bytes;
        int tag = format.U16Le(0), channels = format.U16Le(2), rate = (int)Math.Min(format.U32Le(4), int.MaxValue), align = format.U16Le(12), bits = format.U16Le(14);
        if (channels == 0 || rate == 0) throw new UserException(T($"{Path.GetFileName(path)} has an invalid sound format."));
        // 0xFFFE = the format is in the extension: 1 = PCM, 3 = fractions, 47E142D2 = ATRAC9.
        uint codec = tag == 0xFFFE && format.Length >= 40 ? format.U32Le(24) : (uint)tag;
        if (codec == 0x47E142D2)
            return new SoundInfo("ATRAC9", channels, rate, 0, Math.Max(0, file.Samples),
                file.Loop is var (first, last) && last >= first && first >= file.Delay ? (first - file.Delay, last - file.Delay) : null);
        string name = codec switch { 1 => T($"{bits}-bit PCM"), 3 => T($"{bits}-bit float"), _ => T($"Format {codec:X4}") };
        return new SoundInfo(name, channels, rate, bits, align > 0 ? file.DataSize / align : 0, file.Loop);
    }

    /// <summary>For example "ATRAC9, 2 channels, 48000 Hz, 1:24, loop from 0:03 to 1:20".</summary>
    public override string ToString()
    {
        string[] parts = [Codec, T(Channels, $"{Channels} channel", $"{Channels} channels"), T($"{SampleRate} Hz"), Clock(Samples)];
        return ListOf(Loop is var (first, last) ? [.. parts, T($"loop from {Clock(first)} to {Clock(last + 1)}")] : parts);
    }

    private string Clock(long samples)
    {
        var time = TimeSpan.FromSeconds(SampleRate > 0 ? (double)samples / SampleRate : 0);
        return string.Create(CultureInfo.InvariantCulture, $"{(int)time.TotalMinutes}:{time.Seconds:00}");
    }
}
