using System.Text;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.App;

/// <summary>
/// A small INI reader and writer that keeps comments, order and unknown lines. When a key appears twice, the last value counts.
/// </summary>
public sealed class IniFile
{
    private readonly List<string> lines = [];

    /// <summary>Written between key and value: "key=value" or "key = value".</summary>
    public string Separator { get; init; } = "=";

    public string? this[string section, string key]
    {
        get => Find(section, key) is >= 0 and var i ? ValueOf(lines[i]) : null;
        set => Set(section, key, value);
    }

    public IEnumerable<string> Sections => lines.Select(SectionOf).OfType<string>().Distinct(StringComparer.OrdinalIgnoreCase);

    public static IniFile Parse(string text, string separator = "=")
    {
        var ini = new IniFile { Separator = separator };
        using var reader = new StringReader(text);
        while (reader.ReadLine() is { } line) ini.lines.Add(line);
        return ini;
    }

    public static IniFile Load(string path, string separator = "=") => Parse(File.ReadAllText(path, Encoding.UTF8), separator);

    public void Save(string path) => OutputFile.WriteAllText(path, ToString());

    /// <summary>All keys and values of a section in file order.</summary>
    public IEnumerable<KeyValuePair<string, string>> Entries(string section)
    {
        string? current = "";
        foreach (string line in lines)
        {
            if (SectionOf(line) is { } name) { current = name; continue; }
            if (string.Equals(current, section, StringComparison.OrdinalIgnoreCase) && KeyOf(line) is { } key) yield return new(key, ValueOf(line));
        }
    }

    public override string ToString() => string.Concat(lines.Select(l => l + Environment.NewLine));

    private void Set(string section, string key, string? value)
    {
        int index = Find(section, key);
        if (value is null) { if (index >= 0) lines.RemoveAt(index); return; }
        string line = key + Separator + value;
        if (index >= 0) { lines[index] = line; return; }

        int insert = -1;
        string? current = "";
        for (int i = 0; i < lines.Count; i++)
        {
            if (SectionOf(lines[i]) is { } name) current = name;
            if (string.Equals(current, section, StringComparison.OrdinalIgnoreCase) && lines[i].Trim().Length > 0) insert = i + 1;
        }
        if (insert < 0)
        {
            if (section.Length > 0)
            {
                if (lines.Count > 0 && lines[^1].Trim().Length > 0) lines.Add("");
                lines.Add($"[{section}]");
            }
            insert = lines.Count;
        }
        lines.Insert(insert, line);
    }

    private int Find(string section, string key)
    {
        int found = -1;
        string? current = "";
        for (int i = 0; i < lines.Count; i++)
        {
            if (SectionOf(lines[i]) is { } name) current = name;
            else if (string.Equals(current, section, StringComparison.OrdinalIgnoreCase) && string.Equals(KeyOf(lines[i]), key, StringComparison.OrdinalIgnoreCase)) found = i;
        }
        return found;
    }

    private static string? SectionOf(string line)
    {
        string text = line.Trim();
        return text.Length > 2 && text[0] == '[' && text[^1] == ']' ? text[1..^1].Trim() : null;
    }

    private static string? KeyOf(string line)
    {
        string text = line.TrimStart();
        int equals = text.IndexOf('=');
        return equals <= 0 || text[0] is ';' or '#' ? null : text[..equals].Trim();
    }

    private static string ValueOf(string line) => line[(line.IndexOf('=') + 1)..].Trim();
}
