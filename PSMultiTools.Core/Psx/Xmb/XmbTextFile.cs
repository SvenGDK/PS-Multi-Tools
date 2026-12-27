using System.Text;
using System.Text.RegularExpressions;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Psx.Xmb;

/// <summary>
/// A text file of the console. Japanese files are not always UTF-8, so encoding, byte order mark and line ends are recognized and kept.
/// </summary>
public sealed partial class XmbTextFile
{
    private const int ShiftJis = 932, EucJp = 51932;
    private bool hasMark;
    private string lineEnd = "\n";

    public XmbTextFile(string text = "") => Text = text;

    /// <summary>The text with "\n" as line end.</summary>
    public string Text { get; set; }

    public Encoding Encoding { get; private set; } = new UTF8Encoding(false);

    public string EncodingName => Encoding.CodePage switch { 65001 => hasMark ? Mark("UTF-8 with BOM") : "UTF-8", ShiftJis => "Shift-JIS", EucJp => "EUC-JP", 1200 => "UTF-16", 1201 => "UTF-16 BE", _ => Encoding.WebName };

    public static XmbTextFile Load(string path) => Parse(File.ReadAllBytes(path));

    public static XmbTextFile Parse(byte[] data)
    {
        var file = new XmbTextFile();
        (file.Encoding, file.hasMark) = Detect(data);
        int start = file.hasMark ? file.Encoding.CodePage == 65001 ? 3 : 2 : 0;
        string text = file.Encoding.GetString(data, start, data.Length - start);
        file.lineEnd = text.Contains("\r\n", StringComparison.Ordinal) ? "\r\n" : text.Contains('\r') && !text.Contains('\n') ? "\r" : "\n";
        file.Text = text.ReplaceLineEndings("\n");
        return file;
    }

    /// <summary>The first letter that the encoding of the file does not have, or null.</summary>
    public string? FindUnsupported()
    {
        if (Encoding.CodePage is 65001 or 1200 or 1201) return null;
        var strict = (Encoding)Encoding.Clone();
        strict.EncoderFallback = new EncoderExceptionFallback();
        try { strict.GetByteCount(Text); return null; }
        catch (EncoderFallbackException ex) { return ex.CharUnknown != '\0' ? ex.CharUnknown.ToString() : $"{ex.CharUnknownHigh}{ex.CharUnknownLow}"; }
    }

    /// <summary>Changes to UTF-8, which knows all letters. An XML declaration gets the new name.</summary>
    public void UseUtf8()
    {
        (Encoding, hasMark) = (new UTF8Encoding(false), false);
        if (Declaration().Match(Text) is { Success: true } match) Text = string.Concat(Text.AsSpan(0, match.Groups[1].Index), "UTF-8", Text.AsSpan(match.Groups[1].Index + match.Groups[1].Length));
    }

    public byte[] ToBytes()
    {
        byte[] text = Encoding.GetBytes(Text.ReplaceLineEndings(lineEnd));
        return hasMark ? [.. Encoding.CodePage switch { 65001 => (byte[])[0xEF, 0xBB, 0xBF], 1200 => [0xFF, 0xFE], _ => [0xFE, 0xFF] }, .. text] : text;
    }

    public void Save(string path) => OutputFile.WriteAllBytes(path, ToBytes());

    private static (Encoding Encoding, bool HasMark) Detect(byte[] data)
    {
        if (data.AsSpan().StartsWith((ReadOnlySpan<byte>)[0xEF, 0xBB, 0xBF])) return (new UTF8Encoding(false), true);
        if (data.AsSpan().StartsWith((ReadOnlySpan<byte>)[0xFF, 0xFE])) return (new UnicodeEncoding(false, false), true);
        if (data.AsSpan().StartsWith((ReadOnlySpan<byte>)[0xFE, 0xFF])) return (new UnicodeEncoding(true, false), true);
        if (Decodes(data, new UTF8Encoding(false, true))) return (new UTF8Encoding(false), false);
        var provider = CodePagesEncodingProvider.Instance;
        string head = Encoding.Latin1.GetString(data, 0, Math.Min(data.Length, 200));
        if (Declaration().Match(head) is { Success: true } named && provider.GetEncoding(named.Groups[1].Value) is { } declared) return (declared, false);
        // Shift-JIS and EUC-JP use the same bytes for different letters. Real text rarely decodes in the wrong one.
        foreach (int page in (int[])[EucJp, ShiftJis])
            if (Decodes(data, provider.GetEncoding(page, new EncoderExceptionFallback(), new DecoderExceptionFallback())!)) return (provider.GetEncoding(page)!, false);
        return (Encoding.Latin1, false);
    }

    private static bool Decodes(byte[] data, Encoding strict)
    {
        try { strict.GetCharCount(data); return true; }
        catch (DecoderFallbackException) { return false; }
    }

    [GeneratedRegex("<\\?xml[^>]*encoding=[\"']([A-Za-z0-9_\\-]+)[\"']")]
    private static partial Regex Declaration();
}
