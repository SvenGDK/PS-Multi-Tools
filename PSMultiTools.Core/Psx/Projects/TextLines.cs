using System.Text;

namespace PSMultiTools.Core.Psx.Projects;

/// <summary>
/// A text file with "key=value" lines as all project files of the suite. Order and unknown lines stay as they are, so files that were
/// edited by hand or written by earlier versions keep their content.
/// </summary>
internal sealed class TextLines
{
    private readonly List<string> lines;
    private readonly string separator;

    private TextLines(List<string> lines, string separator) => (this.lines, this.separator) = (lines, separator);

    /// <param name="separator">"=" or " = ", used for new and changed lines.</param>
    public static TextLines Parse(string text, string separator) => new([.. text.TrimStart('\uFEFF').ReplaceLineEndings("\n").TrimEnd('\n').Split('\n')], separator);

    public IReadOnlyList<string> Lines => lines;

    /// <summary>Text after the first "=" of the line with this key, or null.</summary>
    public string? this[string key]
    {
        get => IndexOf(key) is >= 0 and var i ? lines[i][(lines[i].IndexOf('=') + 1)..].Trim() : null;
        set
        {
            int index = IndexOf(key);
            if (value is null) { if (index >= 0) lines.RemoveAt(index); return; }
            string line = $"{key}{separator}{Clean(value)}";
            if (index >= 0) lines[index] = line;
            else lines.Add(line);
        }
    }

    /// <summary>A line break would shift all lines behind it, and earlier versions read by line number.</summary>
    public static string Clean(string value) => value.ReplaceLineEndings(" ").Trim();

    /// <summary>UTF-8 without byte order mark, every line ends with CR and LF.</summary>
    public byte[] ToBytes() => Encoding.UTF8.GetBytes(string.Concat(lines.Select(l => l + "\r\n")));

    private int IndexOf(string key) => lines.FindIndex(l => l.IndexOf('=') is > 0 and var cut && l.AsSpan(0, cut).Trim().Equals(key, StringComparison.OrdinalIgnoreCase));
}
