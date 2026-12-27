using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Sound;

/// <summary>The parts of a WAV or AT9 file. Both are RIFF files.</summary>
/// <param name="Format">Content of the "fmt " part.</param>
/// <param name="Samples">Number of samples from the "fact" part, -1 when there is none.</param>
/// <param name="Delay">Samples at the start that belong to the encoder, only in AT9 files.</param>
/// <param name="Loop">First and last sample of the first loop as stored, or null.</param>
internal sealed record RiffFile(byte[] Format, long Samples, int Delay, (long First, long Last)? Loop, long DataStart, long DataSize)
{
    public static RiffFile Read(string path)
    {
        string name = Path.GetFileName(path);
        using var file = File.OpenRead(path);
        var head = file.ReadUpTo(0, 12).Bytes;
        if (head.Length < 12 || head.U32Be(0) != 0x52494646 || head.U32Be(8) != 0x57415645) throw new UserException(T($"{name} is not a WAV or AT9 file."));

        byte[] format = [];
        long samples = -1, dataStart = 0, dataSize = -1;
        int delay = 0;
        (long, long)? loop = null;
        for (long position = 12; position + 8 <= file.Length;)
        {
            var part = file.ReadAt(position, 8).Bytes;
            uint id = part.U32Be(0);
            long size = part.U32Le(4);
            position += 8;
            byte[] content = id is 0x666D7420 or 0x66616374 or 0x736D706C ? file.ReadUpTo(position, (int)Math.Min(size, 256)) : [];
            if (id == 0x666D7420) format = content;
            else if (id == 0x66616374 && content.Length >= 4)
                (samples, delay) = (content.Bytes.U32Le(0), content.Length >= 12 ? (int)Math.Min(content.Bytes.U32Le(8), 1 << 16) : 0);
            else if (id == 0x736D706C && content.Length >= 60 && content.Bytes.U32Le(28) > 0) loop = (content.Bytes.U32Le(44), content.Bytes.U32Le(48));
            // Recording programs write 0 or the maximum when they are stopped too early.
            else if (id == 0x64617461) (dataStart, dataSize) = (position, Math.Min(size, file.Length - position));
            position += size + (size & 1);
        }
        if (format.Length < 16 || dataSize < 0) throw new UserException(T($"{name} has no sound data."));
        return new RiffFile(format, samples, delay, loop, dataStart, dataSize);
    }
}
