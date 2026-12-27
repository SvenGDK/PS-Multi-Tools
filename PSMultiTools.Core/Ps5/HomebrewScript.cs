using System.Text;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Ps5;

/// <summary>
/// The file homebrew.js that websrv reads for each homebrew. It is a small JavaScript program. The known values are found in the text and only
/// these places change, so code, comments and indentation stay as they are.
/// </summary>
public sealed class HomebrewScript
{
    private string text;

    private HomebrewScript(string text) => this.text = text;

    public static HomebrewScript Parse(string text) => new(text.TrimStart('\uFEFF'));

    public static HomebrewScript Parse(ReadOnlySpan<byte> data) => Parse(Encoding.UTF8.GetString(data));

    /// <summary>Name in the menu. Null when the script calculates it.</summary>
    public string? Name { get => MenuText("mainText") is { } r ? Decode(r) : null; set => SetText(MenuText("mainText"), value); }

    public string? Description { get => MenuText("secondaryText") is { } r ? Decode(r) : null; set => SetText(MenuText("secondaryText"), value); }

    /// <summary>Path of the program below the homebrew folder, for example "/emulator.elf".</summary>
    public string? Payload { get => PathOf("PAYLOAD"); set => SetPath("PAYLOAD", value); }

    /// <summary>Folder with the ROM files below the homebrew folder.</summary>
    public string? RomFolder { get => PathOf("ROMDIR"); set => SetPath("ROMDIR", value); }

    public string? MediaFolder { get => PathOf("MEDIADIR"); set => SetPath("MEDIADIR", value); }

    /// <summary>JavaScript list of the arguments without the outer brackets, for example "'-fullscreen', '-joy'".</summary>
    public string? Arguments
    {
        get => Constant("ARGS") is { } r && text[r.Start] == '[' && text[r.End - 1] == ']' ? text[(r.Start + 1)..(r.End - 1)].Trim() : null;
        set
        {
            if (value is null || value.Trim() == Arguments || Constant("ARGS") is not { } r) return;
            Check(value, T("Arguments"));
            text = $"{text[..r.Start]}[{value.Trim()}]{text[r.End..]}";
        }
    }

    /// <summary>JavaScript object with the environment variables, with its braces.</summary>
    public string? Environment
    {
        get => Constant("ENVVARS") is { } r ? text[r.Start..r.End] : null;
        set
        {
            if (value is null || value.Trim() == Environment || Constant("ENVVARS") is not { } r) return;
            string code = value.Trim();
            if (code.Length == 0) code = "{}";
            if (code[0] != '{' || code[^1] != '}') throw new UserException(T("The environment variables have to be in braces, for example {HOME: '/data'}."));
            Check(code, T("Environment variables"));
            text = text[..r.Start] + code + text[r.End..];
        }
    }

    /// <summary>File extension of the ROM pictures this script looks for.</summary>
    public string PictureExtension => new[] { ".png'", ".png\"", ".png`" }.Any(end => text.Contains(end, StringComparison.OrdinalIgnoreCase)) ? ".png" : ".jpg";

    public override string ToString() => text;

    public byte[] ToBytes() => Encoding.UTF8.GetBytes(text);

    private readonly record struct Place(int Start, int End);

    /// <summary>The value of "const NAME = value;". Values can go over several lines.</summary>
    private Place? Constant(string name)
    {
        foreach (var (token, depth) in Words())
        {
            if (text.AsSpan(token.Start, token.End - token.Start) is not ("const" or "let" or "var")) continue;
            int i = SkipSpace(token.End);
            if (string.CompareOrdinal(text, i, name, 0, name.Length) != 0 || (i + name.Length < text.Length && IsWord(text[i + name.Length]))) continue;
            i = SkipSpace(i + name.Length);
            if (i >= text.Length || text[i] != '=') continue;
            i = SkipSpace(i + 1);
            int end = EndOfValue(i, statement: true);
            if (end > i) return new Place(i, end);
        }
        return null;
    }

    /// <summary>
    /// The text literal behind "mainText:" or "secondaryText:". Scripts can have more menu entries inside of functions, so the one with the lowest nesting counts.
    /// </summary>
    private Place? MenuText(string name)
    {
        Place? best = null;
        int bestDepth = int.MaxValue;
        foreach (var (token, depth) in Words())
        {
            if (depth >= bestDepth || !text.AsSpan(token.Start, token.End - token.Start).SequenceEqual(name)) continue;
            int i = SkipSpace(token.End);
            if (i >= text.Length || text[i] != ':') continue;
            i = SkipSpace(i + 1);
            if (i >= text.Length || text[i] is not ('\'' or '"' or '`')) continue;
            int end = SkipLiteral(i);
            // "text" + variable is calculated and cannot be edited as text.
            if (SkipSpace(end) is var next && next < text.Length && text[next] is not (',' or '}')) continue;
            (best, bestDepth) = (new Place(i, end), depth);
        }
        return best;
    }

    /// <summary>The last text literal in "window.workingDir + '/roms/'".</summary>
    private Place? PathLiteral(string name)
    {
        if (Constant(name) is not { } value) return null;
        Place? last = null;
        for (int i = value.Start; i < value.End;)
        {
            if (text[i] is '\'' or '"' or '`') { int end = SkipLiteral(i); last = new Place(i, end); i = end; }
            else i++;
        }
        return last;
    }

    private string? PathOf(string name) => PathLiteral(name) is { } place ? Decode(place) : null;

    private void SetPath(string name, string? value) => SetText(PathLiteral(name), value);

    private void SetText(Place? place, string? value)
    {
        if (place is not { } p || value is null || value == Decode(p)) return;
        char quote = text[p.Start];
        var literal = new StringBuilder().Append(quote);
        foreach (char c in value)
        {
            if (c == quote || c == '\\' || (quote == '`' && c == '$')) literal.Append('\\').Append(c);
            else if (c == '\n') literal.Append("\\n");
            else if (c >= ' ') literal.Append(c);
        }
        text = text[..p.Start] + literal.Append(quote) + text[p.End..];
    }

    private string Decode(Place place)
    {
        var result = new StringBuilder();
        for (int i = place.Start + 1; i < place.End - 1; i++)
        {
            char c = text[i];
            if (c != '\\' || i + 1 >= place.End - 1) { result.Append(c); continue; }
            c = text[++i];
            switch (c)
            {
                case 'n': result.Append('\n'); break;
                case 't': result.Append('\t'); break;
                case 'r': break;
                case 'u' when i + 4 < place.End && ushort.TryParse(text.AsSpan(i + 1, 4), System.Globalization.NumberStyles.HexNumber, null, out ushort code): result.Append((char)code); i += 4; break;
                case 'x' when i + 2 < place.End && byte.TryParse(text.AsSpan(i + 1, 2), System.Globalization.NumberStyles.HexNumber, null, out byte small): result.Append((char)small); i += 2; break;
                default: result.Append(c); break;
            }
        }
        return result.ToString();
    }

    /// <summary>All words of the code with their nesting depth. Comments and texts are skipped.</summary>
    private IEnumerable<(Place Token, int Depth)> Words()
    {
        int depth = 0;
        for (int i = 0; i < text.Length;)
        {
            int next = SkipComment(i);
            if (next > i) { i = next; continue; }
            char c = text[i];
            if (c is '\'' or '"' or '`') { i = SkipLiteral(i); continue; }
            if (c is '{' or '[' or '(') { depth++; i++; continue; }
            if (c is '}' or ']' or ')') { depth--; i++; continue; }
            if (!IsWord(c)) { i++; continue; }
            int start = i;
            while (i < text.Length && IsWord(text[i])) i++;
            yield return (new Place(start, i), depth);
        }
    }

    /// <summary>End of an expression: a semicolon or comma on the same level, or a line end where the expression is complete.</summary>
    private int EndOfValue(int start, bool statement)
    {
        int depth = 0, end = start;
        for (int i = start; i < text.Length;)
        {
            int next = SkipComment(i);
            if (next > i) { i = next; continue; }
            char c = text[i];
            if (c is '\'' or '"' or '`') { end = i = SkipLiteral(i); continue; }
            if (c is '{' or '[' or '(') depth++;
            else if (c is '}' or ']' or ')') { if (depth == 0) return end; depth--; }
            else if (depth == 0 && c is ';' or ',' && depth == 0) return end;
            else if (depth == 0 && statement && c == '\n' && end > start)
            {
                int following = SkipSpace(i);
                if (text[end - 1] is not ('+' or '=') && (following >= text.Length || text[following] is not ('+' or '.'))) return end;
            }
            i++;
            if (!char.IsWhiteSpace(c)) end = i;
        }
        return depth == 0 ? end : start;
    }

    private int SkipSpace(int i)
    {
        while (i < text.Length)
        {
            int next = SkipComment(i);
            if (next > i) i = next;
            else if (char.IsWhiteSpace(text[i])) i++;
            else break;
        }
        return i;
    }

    private int SkipComment(int i)
    {
        if (i + 1 >= text.Length || text[i] != '/') return i;
        if (text[i + 1] == '/') { int end = text.IndexOf('\n', i); return end < 0 ? text.Length : end; }
        if (text[i + 1] == '*') { int end = text.IndexOf("*/", i + 2, StringComparison.Ordinal); return end < 0 ? text.Length : end + 2; }
        return i;
    }

    private int SkipLiteral(int start)
    {
        char quote = text[start];
        for (int i = start + 1; i < text.Length; i++)
        {
            if (text[i] == '\\') i++;
            else if (text[i] == quote || (text[i] == '\n' && quote != '`')) return i + 1;
        }
        return text.Length;
    }

    private static bool IsWord(char c) => char.IsLetterOrDigit(c) || c is '_' or '$';

    /// <summary>An open bracket or quotation mark would break the whole script.</summary>
    private static void Check(string code, string what)
    {
        var open = new Stack<char>();
        for (int i = 0; i < code.Length; i++)
        {
            char c = code[i];
            if (c is '\'' or '"' or '`')
            {
                int end = i + 1;
                while (end < code.Length && code[end] != c) end += code[end] == '\\' ? 2 : 1;
                if (end >= code.Length) throw new UserException(T($"{what}: A quotation mark is not closed."));
                i = end;
            }
            else if (c is '(' or '[' or '{') open.Push(c);
            else if (c is ')' or ']' or '}')
            {
                if (open.Count == 0 || "([{".IndexOf(open.Pop()) != ")]}".IndexOf(c)) throw new UserException(T($"{what}: The brackets do not match."));
            }
            else if (c == ';') throw new UserException(T($"{what}: There is a semicolon outside of a text."));
        }
        if (open.Count > 0) throw new UserException(T($"{what}: A bracket is not closed."));
    }
}
