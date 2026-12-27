using System.Text.RegularExpressions;

namespace PSMultiTools.Core.Psx.Xmb;

public enum XmbTokenKind
{
    /// <summary>Name of an XML element.</summary>
    Tag,

    /// <summary>Name of an attribute, or a key of a dictionary.</summary>
    Name,

    /// <summary>A text between quotation marks.</summary>
    Text,
    Number,
    Comment,
}

/// <summary>A part of the file with its own color.</summary>
public readonly record struct XmbToken(int Start, int Length, XmbTokenKind Kind);

/// <summary>Finds the parts of a file that the editor shows in colors.</summary>
public static partial class XmbTokens
{
    /// <summary>All colored parts, sorted by position. Unfinished parts, for example while the user types, end with the file.</summary>
    public static IReadOnlyList<XmbToken> Find(string text, XmbSyntax syntax)
    {
        var tokens = new List<XmbToken>();
        foreach (Match match in (syntax == XmbSyntax.Xml ? Xml() : Dictionary()).Matches(text))
        {
            foreach (string name in (string[])["tag", "name", "text", "number", "comment"])
                if (match.Groups[name] is { Success: true } group)
                    foreach (Capture part in group.Captures) if (part.Length > 0) tokens.Add(new XmbToken(part.Index, part.Length, Enum.Parse<XmbTokenKind>(name, ignoreCase: true)));
        }
        tokens.Sort((a, b) => a.Start.CompareTo(b.Start));
        return tokens;
    }

    [GeneratedRegex("""(?<comment><!--.*?(?:-->|\z))|<[?!/]?(?<tag>[\w:.\-]+)(?:\s+(?<name>[\w:.\-]+)(?:\s*=\s*(?<text>"[^"<]*"?|'[^'<]*'?))?)*""", RegexOptions.Singleline)]
    private static partial Regex Xml();

    [GeneratedRegex("""(?<name>\{(?:\\.|[^\\}])*\}?)|(?<text>"(?:\\.|[^\\"])*"?)|(?<number>(?<![\w.])-?\d+(?:\.\d+)?(?![\w.]))""", RegexOptions.Singleline)]
    private static partial Regex Dictionary();
}
