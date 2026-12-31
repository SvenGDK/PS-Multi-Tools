using System.Text;
using System.Text.RegularExpressions;
using PSMultiTools.Core.Languages;

namespace Translations;

/// <summary>
/// The guides in the folder Docs and the README of the repository. Each heading, paragraph, line of a list and cell of a table is a text for the translators, so they only see texts. Lists, tables,
/// program code and pictures come from the English files. The translated guides are in Docs/de, Docs/es and so on.
/// </summary>
internal static partial class Guides
{
    /// <summary>The folder with the translations, one file per language.</summary>
    public const string Folder = "Translations/Guides";

    private const string Docs = "Docs", ReadMe = "README.md";

    /// <summary>A guide with its lines. The name is the same in every language.</summary>
    private sealed record Guide(string Name, string Path, string[] Lines);

    /// <summary>All texts of the guides, in the order of a reader.</summary>
    public static TextList Scan(string root)
    {
        var texts = new TextList();
        foreach (var guide in Read(root))
            foreach (string line in guide.Lines.Change(text => { texts.Add(new TextEntry(text, null, null, false), guide.Path); return text; })) { /* Only the texts matter here. */ }
        return texts;
    }

    /// <summary>The translated guides: their paths in the repository with their contents.</summary>
    /// <param name="translate">Gives the translation of a text, or null.</param>
    public static Dictionary<string, string> Create(string root, Language language, Func<string, string?> translate)
    {
        var english = Read(root);
        var own = english.ToDictionary(g => g.Name, g => g.Lines.Change(t => language.IsRightToLeft ? RightToLeft(translate(t) ?? t) : translate(t) ?? t).ToArray());
        var (start, end) = language.IsRightToLeft ? ("<div dir=\"rtl\">\n\n", "\n</div>\n") : ("", "");
        // A link to a heading contains the words of the heading.
        var headings = english.ToDictionary(g => g.Name, g => Headings(g.Lines).Zip(Headings(own[g.Name])).ToDictionary(p => p.First, p => p.Second));
        return english.ToDictionary(g => $"{Docs}/{language.Code}/{g.Name}", g =>
        {
            string head = $"<!-- This guide comes from {Folder}/{language.Code}.po. Change its texts there, see Docs/Translations.md. -->\n\n{start}";
            return head + string.Join('\n', own[g.Name].OutsideOfCode(line => Links().Replace(line, m => m.Groups["start"].Value + Address(m.Groups["address"].Value, g, headings) + m.Groups["end"].Value))) + end;
        });
    }

    /// <summary>
    /// GitHub takes the direction of a paragraph from its first letter, and a sign at the start or end of program code or of a name such as ".NET" would move to the other side. Invisible marks prevent both. The
    /// addresses of the headings do not have them.
    /// </summary>
    private static string RightToLeft(string text)
    {
        const char leftToRight = '\u200E', rightToLeft = '\u200F';
        text = CodeOrSign().Replace(text, m => m.Groups["code"].Success
            ? char.IsAsciiLetterOrDigit(m.Value[1]) && char.IsAsciiLetterOrDigit(m.Value[^2]) ? m.Value : leftToRight + m.Value + leftToRight
            : m.Groups["start"].Success ? leftToRight + m.Value : m.Value + leftToRight);
        return text.FirstOrDefault(c => char.IsLetter(c) || c == leftToRight) is > '\0' and (< '\u0590' or leftToRight) ? rightToLeft + text : text;
    }

    /// <summary>What a translation has different although it must be the same: links, program code and the marks for bold text.</summary>
    public static IEnumerable<string> Compare(string english, string own)
    {
        if (own.Length == 0) yield break;
        if (own != own.Trim() || own.Contains('\n')) yield return "a space or line break at the start or end";
        if (!Same(Links(), "address")) yield return "other links";
        if (!Same(Code(), null)) yield return "other program code";
        if (english.Split("**").Length != own.Split("**").Length) yield return "another number of bold texts";
        else foreach (string place in BrokenBold(own)) yield return $"a mark for bold text that Markdown does not recognize, change the signs next to it: {place}";
        if (own.Contains('|') && !english.Contains('|')) yield return "a line that ends the cell of a table";

        bool Same(Regex form, string? group)
        {
            IEnumerable<string> All(string text) => form.Matches(text).Select(m => group is null ? m.Value : m.Groups[group].Value).Order(StringComparer.Ordinal);
            return All(english).SequenceEqual(All(own));
        }
    }

    /// <summary>
    /// Markdown only takes ** as a mark when it touches the bold words in the right way. In "**file (RCO)**is" the second mark has a bracket on one side and a letter on the other, so it is not the end of the
    /// bold text. That happens easily in languages without spaces.
    /// </summary>
    private static IEnumerable<string> BrokenBold(string text)
    {
        text = Code().Replace(text, m => new string('x', m.Length));
        bool isStart = true;
        for (int at = text.IndexOf("**", StringComparison.Ordinal); at >= 0; at = text.IndexOf("**", at + 2, StringComparison.Ordinal), isStart = !isStart)
        {
            char before = at == 0 ? ' ' : text[at - 1], after = at + 2 == text.Length ? ' ' : text[at + 2];
            var (inside, outside) = isStart ? (after, before) : (before, after);
            if (char.IsWhiteSpace(inside) || (IsSign(inside) && !IsSign(outside) && !char.IsWhiteSpace(outside))) yield return text[Math.Max(0, at - 12)..Math.Min(text.Length, at + 8)];
        }

        static bool IsSign(char c) => char.IsPunctuation(c) || char.IsSymbol(c);
    }

    private static List<Guide> Read(string root)
        => [.. Directory.EnumerateFiles(Path.Combine(root, Docs), "*.md").Order(StringComparer.Ordinal).Select(f => $"{Docs}/{Path.GetFileName(f)}").Prepend(ReadMe)
            .Select(p => new Guide(Path.GetFileName(p), p, File.ReadAllText(Path.Combine(root, p)).ReplaceLineEndings("\n").Split('\n')))];

    /// <summary>Replaces the texts of a guide. Everything between them stays.</summary>
    private static IEnumerable<string> Change(this string[] lines, Func<string, string> change)
    {
        string Text(string text) => Words().Replace(text, "").Any(char.IsLetter) ? change(text) : text;
        return lines.OutsideOfCode(line =>
        {
            if (line.Length == 0 || line.TrimStart().StartsWith('<') || TableLine().IsMatch(line)) return line;
            if (line[0] == '|') return Cell().Replace(line, m => m.Groups[1].Value + Text(m.Groups[2].Value) + m.Groups[3].Value);
            int start = Mark().Match(line).Length;
            return line[..start] + Text(line[start..]);
        });
    }

    private static IEnumerable<string> OutsideOfCode(this IEnumerable<string> lines, Func<string, string> change)
    {
        bool isCode = false;
        foreach (string line in lines)
        {
            bool isFence = line.TrimStart().StartsWith("```", StringComparison.Ordinal);
            if (isFence) isCode = !isCode;
            yield return isFence || isCode ? line : change(line);
        }
    }

    /// <summary>The last parts of the addresses of all headings, as GitHub and the website make them.</summary>
    private static IEnumerable<string> Headings(string[] lines)
    {
        var used = new Dictionary<string, int>();
        var found = new List<string>();
        // Program code can have lines that start like a heading.
        foreach (string _ in lines.OutsideOfCode(l => { if (l.StartsWith('#')) found.Add(l); return l; })) { }
        foreach (string line in found)
        {
            string text = TextOnly().Replace(line.TrimStart('#').Trim(), "$1").Replace("*", "").Replace("`", "");
            // The Turkish capital İ becomes an i with a dot of its own. .NET would leave it as it is.
            string name = NoPart().Replace(text.Replace("\u0130", "i\u0307").ToLowerInvariant(), "").Replace(' ', '-');
            int count = used[name] = used.GetValueOrDefault(name, -1) + 1;
            yield return count == 0 ? name : $"{name}-{count}";
        }
    }

    /// <summary>The address of a link from the folder of a language.</summary>
    private static string Address(string address, Guide guide, Dictionary<string, Dictionary<string, string>> headings)
    {
        if (address.Contains("://") || address.StartsWith("mailto:", StringComparison.Ordinal)) return address;
        string[] parts = address.Split('#', 2);
        // The place in the repository.
        string folder = guide.Path == ReadMe ? "" : Docs, path = parts[0].Length == 0 ? guide.Path : Path.GetRelativePath("/", Path.GetFullPath(Path.Combine("/", folder, parts[0]))).Replace('\\', '/');
        string name = path == ReadMe || path.StartsWith($"{Docs}/", StringComparison.Ordinal) ? path[(path.LastIndexOf('/') + 1)..] : "";
        bool isGuide = headings.ContainsKey(name) && path.Count(c => c == '/') < 2;
        string file = parts[0].Length == 0 ? "" : isGuide ? name : path.StartsWith($"{Docs}/", StringComparison.Ordinal) ? $"../{path[(Docs.Length + 1)..]}" : $"../../{path}";
        if (parts.Length == 1) return file;
        return $"{file}#{(isGuide ? headings[name].GetValueOrDefault(parts[1]) ?? throw new InvalidOperationException($"{guide.Path}: {address} leads to no heading.") : parts[1])}";
    }

    /// <summary>What stands in front of a text: the signs of a heading or of a line in a list.</summary>
    [GeneratedRegex(@"^(?:#+ |\s*(?:[-*]|\d+\.) )?")]
    private static partial Regex Mark();

    [GeneratedRegex(@"(?<=\|)(\s*)([^|]*?)(\s*)(?=\|)")]
    private static partial Regex Cell();

    /// <summary>The line below the head of a table.</summary>
    [GeneratedRegex(@"^\|[\s:|-]+\|$")]
    private static partial Regex TableLine();

    /// <summary>Links and pictures in Markdown, and pictures in HTML.</summary>
    [GeneratedRegex("""(?<start>\]\(|<img src=")(?<address>[^)"\s]+)(?<end>\)|")""")]
    private static partial Regex Links();

    [GeneratedRegex("`[^`]+`")]
    private static partial Regex Code();

    /// <summary>Program code, the sign in front of a name such as ".NET", and the one behind a key such as "Cmd+[".</summary>
    [GeneratedRegex(@"(?<code>`[^`]+`)|(?<start>(?<![\p{L}\p{N}./(\]#-])\.(?=[A-Za-z]))|(?<end>(?<=[A-Za-z]\+)[\[\]])")]
    private static partial Regex CodeOrSign();

    /// <summary>Everything that is no word for a translator.</summary>
    [GeneratedRegex(@"`[^`]+`|\]\([^)]+\)")]
    private static partial Regex Words();

    [GeneratedRegex(@"\[([^\]]*)\]\([^)]*\)")]
    private static partial Regex TextOnly();

    [GeneratedRegex(@"[^\p{L}\p{M}\p{N}\p{Pc} -]")]
    private static partial Regex NoPart();
}
