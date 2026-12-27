using System.Text;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Ps3;

/// <summary>Writes the bytes of a file as text: position, 16 bytes in hex and as letters.</summary>
public static class HexDump
{
    private const int LineLength = 16;

    /// <returns>Number of lines.</returns>
    public static long Write(string source, string target, Operation operation)
    {
        using var input = new FileStream(source, FileMode.Open, FileAccess.Read, FileShare.ReadWrite, 1 << 16);
        using var output = new OutputFile(target, input.Length / LineLength * 79);
        byte[] block = new byte[1 << 16];
        char[] line = new char[90];
        long position = 0, lines = 0;
        using (var writer = new StreamWriter(output.Stream, new UTF8Encoding(false), 1 << 16, leaveOpen: true) { NewLine = "\n" })
            for (int read; (read = input.ReadAtLeast(block, block.Length, throwOnEndOfStream: false)) > 0;)
            {
                for (int i = 0; i < read; i += LineLength)
                {
                    writer.WriteLine(line.AsSpan(0, Format(position + i, block.AsSpan(i, Math.Min(LineLength, read - i)), line)));
                    lines++;
                }
                position += read;
                operation.Report(position, input.Length, T("Writing the hex dump"));
            }
        output.Commit();
        return lines;
    }

    /// <summary>One line: "00000010  48 65 6c 6c 6f ...  |Hello...|".</summary>
    internal static int Format(long position, ReadOnlySpan<byte> bytes, Span<char> line)
    {
        const string digits = "0123456789abcdef";
        line.Fill(' ');
        int width = position > uint.MaxValue ? 10 : 8;
        for (int i = 0; i < width; i++) line[i] = digits[(int)(position >> ((width - 1 - i) * 4)) & 15];
        int hex = width + 2, text = hex + (LineLength * 3) + 3;
        line[text - 1] = '|';
        for (int i = 0; i < bytes.Length; i++)
        {
            // A gap after eight bytes makes the columns readable.
            int column = hex + (i * 3) + (i >= 8 ? 1 : 0);
            line[column] = digits[bytes[i] >> 4];
            line[column + 1] = digits[bytes[i] & 15];
            line[text + i] = bytes[i] is >= 32 and < 127 ? (char)bytes[i] : '.';
        }
        line[text + bytes.Length] = '|';
        return text + bytes.Length + 1;
    }
}
