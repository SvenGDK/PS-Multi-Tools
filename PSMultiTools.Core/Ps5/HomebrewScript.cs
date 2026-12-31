using System.Buffers;
using System.Globalization;
using System.Text;
using System.Text.Unicode;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Ps5;

/// <summary>
/// The file homebrew.js that websrv reads for each homebrew. It is a small JavaScript program. The known values are found in the text and only
/// these places change, so code, comments and indentation stay as they are.
/// </summary>
public sealed class HomebrewScript
{
    private const char Mark = '\uFEFF';

    /// <summary>Is shown in the place of a byte that is no text.</summary>
    private const char Unreadable = '\uFFFD';

    private readonly bool hasMark;

    /// <summary>The code without the byte order mark. A byte that is not UTF-8 is a single half of a surrogate pair in it, see <see cref="TextOf"/>.</summary>
    private string text;

    private HomebrewScript(string text)
    {
        hasMark = text.StartsWith(Mark);
        this.text = hasMark ? text[1..] : text;
    }

    public static HomebrewScript Parse(string text) => new(text);

    public static HomebrewScript Parse(ReadOnlySpan<byte> data) => new(TextOf(data));

    /// <summary>Name in the menu. Null when the script calculates it.</summary>
    public string? Name { get => MenuText("mainText") is { } r ? Decode(r) : null; set => SetText(MenuText("mainText"), value); }

    public string? Description { get => MenuText("secondaryText") is { } r ? Decode(r) : null; set => SetText(MenuText("secondaryText"), value); }

    /// <summary>Path of the program below the homebrew folder, for example "/emulator.elf".</summary>
    public string? Payload { get => PathOf("PAYLOAD"); set => SetText(PathText("PAYLOAD"), value); }

    /// <summary>True when nothing stands in front of the path of the program, for example "window.workingDir". See <see cref="Homebrew.ContentFolder"/>.</summary>
    public bool IsPayloadComplete => IsComplete("PAYLOAD");

    /// <summary>Folder with the ROM files, normally below the homebrew folder.</summary>
    public string? RomFolder { get => PathOf("ROMDIR"); set => SetText(PathText("ROMDIR"), value); }

    public bool IsRomFolderComplete => IsComplete("ROMDIR");

    public string? MediaFolder { get => PathOf("MEDIADIR"); set => SetText(PathText("MEDIADIR"), value); }

    public bool IsMediaFolderComplete => IsComplete("MEDIADIR");

    /// <summary>JavaScript list of the arguments without the outer brackets, for example "'-fullscreen', '-joy'".</summary>
    public string? Arguments
    {
        get => Constant("ARGS") is { } r && text[r.Start] == '[' && text[r.End - 1] == ']' ? Readable(text[(r.Start + 1)..(r.End - 1)]).Trim() : null;
        set
        {
            if (value is null || value.Trim() == Arguments || Constant("ARGS") is not { } r) return;
            text = $"{text[..r.Start]}[{Checked(value.Trim(), T("Arguments"))}]{text[r.End..]}";
        }
    }

    /// <summary>JavaScript object with the environment variables, with its braces.</summary>
    public string? Environment
    {
        get => Variables is { } r ? Readable(text[r.Start..r.End]) : null;
        set
        {
            if (value is null || value.Trim() == Environment || Variables is not { } r) return;
            string code = value.Trim();
            if (code.Length == 0) code = "{}";
            if (code[0] != '{' || code[^1] != '}') throw new UserException(T("The environment variables have to be in braces, for example {HOME: '/data'}."));
            text = text[..r.Start] + Checked(code, T("Environment variables")) + text[r.End..];
        }
    }

    /// <summary>The scripts of websrv use both names.</summary>
    private Place? Variables => Constant("ENVVARS") ?? Constant("ENV");

    /// <summary>File extension of the ROM pictures this script looks for.</summary>
    public string PictureExtension => new[] { ".png'", ".png\"", ".png`" }.Any(end => text.Contains(end, StringComparison.OrdinalIgnoreCase)) ? ".png" : ".jpg";

    public override string ToString() => Readable(text);

    /// <summary>The content of the file. A script without changes is the same as before, byte for byte.</summary>
    public byte[] ToBytes()
    {
        var data = new MemoryStream(text.Length);
        if (hasMark) data.Write(Encoding.UTF8.Preamble);
        int start = 0;
        for (int i = 0; i < text.Length; i++)
        {
            if (!IsForeign(text, i)) continue;
            data.Write(Encoding.UTF8.GetBytes(text[start..i]));
            data.WriteByte((byte)(text[i] & 0xFF));
            start = i + 1;
        }
        data.Write(Encoding.UTF8.GetBytes(text[start..]));
        return data.ToArray();
    }

    /// <summary>
    /// Reads UTF-8. A byte that does not belong to it becomes the second half of a surrogate pair without a first one, which no text has, so <see cref="ToBytes"/>
    /// finds it again.
    /// </summary>
    private static string TextOf(ReadOnlySpan<byte> data)
    {
        char[] text = new char[data.Length];
        int length = 0;
        while (true)
        {
            var status = Utf8.ToUtf16(data, text.AsSpan(length), out int read, out int written, replaceInvalidSequences: false);
            length += written;
            if (status == OperationStatus.Done) return new string(text, 0, length);
            data = data[read..];
            Rune.DecodeFromUtf8(data, out _, out int foreign);
            foreach (byte b in data[..foreign]) text[length++] = (char)(0xDC00 | b);
            data = data[foreign..];
        }
    }

    /// <summary>The text without the characters that stand for bytes.</summary>
    private static string Readable(string text)
        => string.Create(text.Length, text, static (result, text) => { for (int i = 0; i < result.Length; i++) result[i] = IsForeign(text, i) ? Unreadable : text[i]; });

    /// <summary>True for a character that stands for a byte. The second half of a pair is a part of a normal character.</summary>
    private static bool IsForeign(string text, int i) => text[i] is >= '\uDC80' and <= '\uDCFF' && (i == 0 || !char.IsHighSurrogate(text[i - 1]));

    private readonly record struct Place(int Start, int End);

    /// <summary>A text or a part of one, without its quotation marks.</summary>
    private readonly record struct TextPlace(int Start, int End, char Quote)
    {
        public bool IsEmpty => Start == End;
    }

    /// <summary>The value of "const NAME = value;". Values can go over several lines.</summary>
    private Place? Constant(string name)
    {
        foreach (var (token, _, _) in Words())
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
    /// The text behind "mainText:" or "secondaryText:". Scripts can have more menu entries inside of functions, so the one with the lowest nesting counts. Null when
    /// all of this level are calculated, because then they cannot be edited as text.
    /// </summary>
    private TextPlace? MenuText(string name)
    {
        TextPlace? best = null;
        int bestDepth = int.MaxValue;
        foreach (var (token, depth, isName) in Words())
        {
            if (!isName || depth > bestDepth || (depth == bestDepth && best is not null) || !text.AsSpan(token.Start, token.End - token.Start).SequenceEqual(name)) continue;
            int i = SkipSpace(token.End);
            if (i >= text.Length || text[i] != ':') continue;
            i = SkipSpace(i + 1);
            (best, bestDepth) = (null, depth);
            if (i >= text.Length || !IsQuote(text[i])) continue;
            int end = SkipText(i);
            // "text" + variable, or code inside of the text.
            if (SkipSpace(end) is var next && next < text.Length && text[next] is not (',' or '}')) continue;
            if (PartsOf(i, end) is [var whole]) best = whole;
        }
        return best;
    }

    /// <summary>The last text in "window.workingDir + '/roms/'" or `${window.workingDir}/roms/`. An empty one only counts when there is no other.</summary>
    private TextPlace? PathText(string name)
    {
        if (Constant(name) is not { } value) return null;
        TextPlace? last = null;
        for (int i = value.Start; i < value.End;)
        {
            int next = SkipComment(i);
            if (next > i) { i = next; continue; }
            if (!IsQuote(text[i])) { i++; continue; }
            int end = SkipText(i);
            foreach (var part in PartsOf(i, end)) if (!part.IsEmpty || last is null or { IsEmpty: true }) last = part;
            i = end;
        }
        return last;
    }

    /// <summary>The parts of a text: one, or with code such as "${name}" those around it. None when the text has no end.</summary>
    private List<TextPlace> PartsOf(int start, int end)
    {
        char quote = text[start];
        var parts = new List<TextPlace>();
        if (end - start < 2 || text[end - 1] != quote) return parts;
        int first = start + 1;
        for (int i = first; i < end - 1; i++)
        {
            if (text[i] == '\\') i++;
            else if (IsCode(i, quote))
            {
                parts.Add(new TextPlace(first, i, quote));
                first = SkipCode(i);
                i = first - 1;
            }
        }
        parts.Add(new TextPlace(first, end - 1, quote));
        return parts;
    }

    private string? PathOf(string name) => PathText(name) is { } place ? Decode(place) : null;

    /// <summary>True when a path starts with its text. Only the quotation mark stands in front of it then.</summary>
    private bool IsComplete(string name) => Constant(name) is { } value && PathText(name) is { } place && place.Start == value.Start + 1;

    private void SetText(TextPlace? place, string? value)
    {
        if (place is not { } p || value is null || value == Decode(p)) return;
        var code = new StringBuilder();
        foreach (char c in value)
        {
            if (c == p.Quote || c == '\\' || (p.Quote == '`' && c == '$')) code.Append('\\').Append(c);
            else if (c == '\n') code.Append("\\n");
            else if (c >= ' ') code.Append(c);
        }
        text = text[..p.Start] + code + text[p.End..];
    }

    private string Decode(TextPlace place)
    {
        var result = new StringBuilder();
        for (int i = place.Start; i < place.End; i++)
        {
            char c = text[i];
            if (c != '\\' || i + 1 >= place.End) { result.Append(c); continue; }
            c = text[++i];
            switch (c)
            {
                case 'n': result.Append('\n'); break;
                case 't': result.Append('\t'); break;
                case 'r': break;
                case 'u' or 'x' when ReadCode(i + 1, place.End, c == 'u') is var (code, next): result.Append(code); i = next - 1; break;
                default: result.Append(c); break;
            }
        }
        return Readable(result.ToString());
    }

    /// <summary>The character of a code such as 00e4, {1F3AE} or, with two digits, e4, and the position behind it. Null when there is none.</summary>
    private (string Text, int Next)? ReadCode(int start, int end, bool isLong)
    {
        if (isLong && start < end && text[start] == '{')
        {
            int close = text.IndexOf('}', start, end - start);
            return close > 0 && NumberOf(start + 1, close) is { } number && Rune.IsValid(number) ? (new Rune(number).ToString(), close + 1) : null;
        }
        int next = start + (isLong ? 4 : 2);
        if (next > end || NumberOf(start, next) is not { } code) return null;
        if (!char.IsSurrogate((char)code)) return (((char)code).ToString(), next);
        // Two codes can stand for one character.
        return next + 6 <= end && text[next] == '\\' && text[next + 1] == 'u' && NumberOf(next + 2, next + 6) is { } second && char.IsSurrogatePair((char)code, (char)second)
            ? (new string([(char)code, (char)second]), next + 6) : (Unreadable.ToString(), next);
    }

    private int? NumberOf(int start, int end)
        => end - start <= 6 && int.TryParse(text.AsSpan(start, end - start), NumberStyles.AllowHexSpecifier, CultureInfo.InvariantCulture, out int number) ? number : null;

    /// <summary>All words of the code with their nesting depth, and whether they are at a place where an object has the names of its values. Comments and texts are skipped.</summary>
    private IEnumerable<(Place Token, int Depth, bool IsName)> Words()
    {
        int depth = 0;
        // The last sign that is no blank or comment.
        char before = ',';
        for (int i = 0; i < text.Length;)
        {
            int next = SkipComment(i);
            if (next > i) { i = next; continue; }
            char c = text[i], last = before;
            if (!char.IsWhiteSpace(c)) before = c;
            if (IsQuote(c)) { i = SkipText(i); continue; }
            if (c is '{' or '[' or '(') { depth++; i++; continue; }
            if (c is '}' or ']' or ')') { depth--; i++; continue; }
            if (!IsWord(c)) { i++; continue; }
            int start = i;
            while (i < text.Length && IsWord(text[i])) i++;
            yield return (new Place(start, i), depth, last is ',' or '{');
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
            if (IsQuote(c)) { end = i = SkipText(i); continue; }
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

    /// <summary>The end of a text with its quotation marks.</summary>
    private int SkipText(int start)
    {
        char quote = text[start];
        for (int i = start + 1; i < text.Length; i++)
        {
            if (text[i] == '\\') i++;
            else if (IsCode(i, quote)) i = SkipCode(i) - 1;
            else if (text[i] == quote || (text[i] == '\n' && quote != '`')) return i + 1;
        }
        return text.Length;
    }

    /// <summary>The end of "${code}" in a text. The code can have braces and texts itself, and these can have code again.</summary>
    private int SkipCode(int start)
    {
        // What is open: a brace of the code or the quotation mark of a text.
        var open = new Stack<char>(['{']);
        for (int i = start + 2; i < text.Length; i++)
        {
            char c = text[i], last = open.Peek();
            if (last == '{')
            {
                if (SkipComment(i) is var next && next > i) i = next - 1;
                else if (c == '{' || IsQuote(c)) open.Push(c);
                else if (c == '}')
                {
                    open.Pop();
                    if (open.Count == 0) return i + 1;
                }
            }
            else if (c == '\\') i++;
            else if (IsCode(i, last)) { open.Push('{'); i++; }
            else if (c == last || (c == '\n' && last != '`')) open.Pop();
        }
        return text.Length;
    }

    /// <summary>True for "${" in a text with backticks.</summary>
    private bool IsCode(int i, char quote) => quote == '`' && text[i] == '$' && i + 1 < text.Length && text[i + 1] == '{';

    private static bool IsQuote(char c) => c is '\'' or '"' or '`';

    private static bool IsWord(char c) => char.IsLetterOrDigit(c) || c is '_' or '$';

    /// <summary>Returns the code for the script. An open bracket or quotation mark would break the whole script.</summary>
    private static string Checked(string code, string what)
    {
        var open = new Stack<char>();
        bool isLineComment = false, isLongComment = false;
        for (int i = 0; i < code.Length; i++)
        {
            char c = code[i], next = i + 1 < code.Length ? code[i + 1] : '\0';
            if (c == ';') throw new UserException(T($"{what}: There is a semicolon outside of a text."));
            if (isLineComment) isLineComment = c != '\n';
            else if (isLongComment)
            {
                if ((c, next) is ('*', '/')) { isLongComment = false; i++; }
            }
            else if ((c, next) is ('/', '/')) isLineComment = true;
            else if ((c, next) is ('/', '*')) { isLongComment = true; i++; }
            else if (IsQuote(c)) i = EndOfText(code, i, what);
            else if (c is '(' or '[' or '{') open.Push(c);
            else if (c is ')' or ']' or '}')
            {
                if (open.Count == 0 || "([{".IndexOf(open.Pop()) != ")]}".IndexOf(c)) throw new UserException(T($"{what}: The brackets do not match."));
            }
        }
        if (open.Count > 0 || isLongComment) throw new UserException(T($"{what}: A bracket is not closed."));
        // Without a new line everything that follows would be a part of the comment.
        return isLineComment ? code + "\n" : code;
    }

    /// <summary>The position of the quotation mark that ends a text.</summary>
    private static int EndOfText(string code, int start, string what)
    {
        char quote = code[start];
        int i = start + 1;
        // Only texts in backticks can go over several lines.
        while (i < code.Length && code[i] != quote && (code[i] != '\n' || quote == '`')) i += code[i] == '\\' ? 2 : 1;
        return i < code.Length && code[i] == quote ? i : throw new UserException(T($"{what}: A quotation mark is not closed."));
    }
}
