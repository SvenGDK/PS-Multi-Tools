using System.Security;
using System.Text;
using System.Text.RegularExpressions;

namespace PSMultiTools.Core.Psx.Xmb;

public enum XmbSyntax
{
    Xml,
    Dictionary,
}

/// <summary>A text between quotation marks.</summary>
/// <param name="Start">Position of the first letter behind the quotation mark.</param>
/// <param name="Length">Length in the file, which is longer than the text when it has escape signs.</param>
public sealed record XmbString(int Start, int Length, string Text);

/// <summary>
/// Finds the texts of the menu in its files. XML files keep them in the attribute "str". Dictionaries have them between quotation
/// marks, beside keys in braces.
/// </summary>
public static partial class XmbStrings
{
    public static XmbSyntax SyntaxOf(string path) => Path.GetExtension(path).Equals(".dic", StringComparison.OrdinalIgnoreCase) ? XmbSyntax.Dictionary : XmbSyntax.Xml;

    /// <summary>All texts that people read, in the order of the file.</summary>
    public static IReadOnlyList<XmbString> Find(string text, XmbSyntax syntax) => syntax == XmbSyntax.Xml
        ? [.. TextAttribute().Matches(text).Select(m => m.Groups["text"]).Select(g => new XmbString(g.Index, g.Length, UnescapeXml(g.Value))).Where(s => !s.Text.Contains("::", StringComparison.Ordinal) && IsText(s.Text))]
        // The version and the language code of a dictionary look like texts and must not change.
        : [.. FindQuoted(text).Where(s => !s.Text.Contains("1.0", StringComparison.Ordinal) && !s.Text.Contains("jp", StringComparison.Ordinal) && IsText(s.Text))];

    /// <summary>Puts a new text into the place of an old one, with the escape signs of the format.</summary>
    public static string Replace(string text, XmbString old, string value, XmbSyntax syntax) => string.Concat(text.AsSpan(0, old.Start), Escape(value, syntax), text.AsSpan(old.Start + old.Length));

    public static string Escape(string value, XmbSyntax syntax) => syntax == XmbSyntax.Xml
        ? SecurityElement.Escape(value).Replace("\n", "&#10;", StringComparison.Ordinal)
        : value.Replace("\\", "\\\\", StringComparison.Ordinal).Replace("\"", "\\\"", StringComparison.Ordinal).Replace("\n", "\\n", StringComparison.Ordinal);

    private static bool IsText(string text) => text.Any(char.IsLetter);

    /// <summary>Quoted texts outside of braces. They can have several lines and escape signs such as \" and \n.</summary>
    private static IEnumerable<XmbString> FindQuoted(string text)
    {
        bool inKey = false;
        for (int i = 0; i < text.Length; i++)
        {
            char c = text[i];
            if (c == '\\') { i++; continue; }
            if (inKey) { inKey = c != '}'; continue; }
            if (c == '{') { inKey = true; continue; }
            if (c != '"') continue;
            int start = i + 1;
            var value = new StringBuilder();
            for (i = start; i < text.Length && text[i] != '"'; i++)
            {
                if (text[i] != '\\' || i + 1 >= text.Length) { value.Append(text[i]); continue; }
                i++;
                if (text[i] == 'n') value.Append('\n');
                else if (text[i] is '"' or '\\') value.Append(text[i]);
                else value.Append('\\').Append(text[i]);
            }
            if (i < text.Length) yield return new XmbString(start, i - start, value.ToString());
        }
    }

    private static string UnescapeXml(string value) => value.Contains('&') ? System.Net.WebUtility.HtmlDecode(value) : value;

    [GeneratedRegex("(?<![\\w:.\\-])str\\s*=\\s*(?:\"(?<text>[^\"<]*)\"|'(?<text>[^'<]*)')")]
    private static partial Regex TextAttribute();
}
