using System.Globalization;
using System.Text;

namespace Translations;

/// <summary>
/// Finds the texts in the source code of the Android app: t("..."), t("... {0}", value), t(number, "...", "...", value), mark("..."), mark("explanation", "...") and t(mark("explanation", "... {0}"), value).
/// The app and the desktop program share their translations.
/// </summary>
internal static class KotlinScanner
{
    private static readonly string[] Folders = ["PSMultiTools.Android/core/src/main/kotlin", "PSMultiTools.Android/app/src/main/kotlin"];

    public static void Scan(string root, TextList texts)
    {
        var found = new TextList();
        foreach (string folder in Folders.Select(f => Path.Combine(root, f)).Where(Directory.Exists))
            foreach (string path in Directory.EnumerateFiles(folder, "*.kt", SearchOption.AllDirectories).Order(StringComparer.Ordinal))
                new Reader(File.ReadAllText(path), Path.GetRelativePath(root, path).Replace('\\', '/'), found).Scan();
        texts.AddMissing(found);
    }

    /// <summary>An argument of a call: its text when it is a constant, and its source code.</summary>
    private sealed record Argument(string? Text, bool HasTemplate, string Code);

    private sealed class Reader(string code, string file, TextList texts)
    {
        public void Scan()
        {
            for (int i = 0; i < code.Length;)
            {
                if (SkipComment(ref i) || SkipString(ref i)) continue;
                if (!IsPart(code[i])) { i++; continue; }
                int start = i;
                while (i < code.Length && IsPart(code[i])) i++;
                string name = code[start..i];
                if (name is not ("t" or "mark") || i == code.Length || code[i] != '(') continue;
                // The declarations of the two functions themselves, and functions of other classes.
                string before = code[..start].TrimEnd(' ');
                if (before.EndsWith('.') || before.EndsWith("fun", StringComparison.Ordinal)) continue;
                // Only looks ahead: the arguments can have calls of their own.
                Take(name, Arguments(i + 1), code.AsSpan(0, start).Count('\n') + 1);
            }
        }

        private void Take(string name, List<Argument> arguments, int line)
        {
            string place = $"{file}({line})";
            if (arguments.Find(a => a is { Text: not null, HasTemplate: true }) is { } joined && arguments.IndexOf(joined) < 3)
            {
                texts.Problems.Add($"{place}: use {{0}} for the value in \"{joined.Text}\".");
                return;
            }
            switch (name, arguments)
            {
                case ("mark", [{ Text: { } text }]): texts.Add(new TextEntry(text, null, null, false), file); break;
                case ("mark", [{ Text: { } explanation }, { Text: { } word }]): texts.Add(new TextEntry(word, null, explanation, false), file, explanation); break;
                case ("t", [{ Text: { } text }]): texts.Add(new TextEntry(text, null, null, false), file); break;
                case ("t", [{ Text: { } text }, .. var values]):
                    Compare(place, text, values.Count);
                    texts.Add(new TextEntry(text, null, null, true), file, Describe(values));
                    break;
                case ("t", [{ Text: null } first, .. var values]) when Marked(first) is var (explanation, text):
                    Compare(place, text, values.Count);
                    texts.Add(new TextEntry(text, null, explanation, values.Count > 0), file, [explanation, .. Describe(values)]);
                    break;
                case ("t", [{ Text: null }, { Text: { } one }, { Text: { } other }, .. var values]):
                    Compare(place, one, values.Count);
                    Compare(place, other, values.Count);
                    texts.Add(new TextEntry(one, other, null, true), file, Describe(values));
                    break;
                case (_, [{ Text: null }]): break;
                default: texts.Problems.Add($"{place}: {name}(...) needs constant texts."); break;
            }
        }

        /// <summary>The parts of mark("explanation", "text") when an argument is such a call.</summary>
        private (string Explanation, string Text)? Marked(Argument argument)
        {
            const string Start = "mark(";
            return argument.Code.StartsWith(Start, StringComparison.Ordinal) && new Reader(argument.Code, file, texts).Arguments(Start.Length) is [{ Text: { } explanation }, { Text: { } text }] ? (explanation, text) : null;
        }

        private void Compare(string place, string text, int values)
        {
            for (int i = 0; i < values; i++)
                if (!text.Contains(string.Create(CultureInfo.InvariantCulture, $"{{{i}}}"), StringComparison.Ordinal)) texts.Problems.Add($"{place}: \"{text}\" does not use the value {{{i}}}.");
            if (text.Contains(string.Create(CultureInfo.InvariantCulture, $"{{{values}}}"), StringComparison.Ordinal)) texts.Problems.Add($"{place}: \"{text}\" has no value for {{{values}}}.");
        }

        private static IEnumerable<string> Describe(List<Argument> values) => values.Select((v, i) => $"{{{i}}} = {(v.Code.Length > 70 ? v.Code[..70] + "..." : v.Code).ReplaceLineEndings(" ")}");

        /// <summary>The arguments that start at a place, up to the closing bracket.</summary>
        private List<Argument> Arguments(int i)
        {
            var found = new List<Argument>();
            while (i < code.Length)
            {
                int start = i, depth = 0;
                var text = new StringBuilder();
                bool isText = false, isOther = false, hasTemplate = false;
                while (i < code.Length)
                {
                    char c = code[i];
                    if (SkipComment(ref i)) continue;
                    if (c == '"' && depth == 0) { hasTemplate |= ReadString(ref i, text); isText = true; continue; }
                    if (SkipString(ref i)) continue;
                    if (depth == 0 && c is ',' or ')') break;
                    if (c is '(' or '[' or '{') depth++;
                    else if (c is ')' or ']' or '}') depth--;
                    if (!char.IsWhiteSpace(c) && c != '+') isOther = true;
                    i++;
                }
                string source = code[start..Math.Min(i, code.Length)].Trim();
                // A comma before the closing bracket adds no argument.
                if (source.Length > 0) found.Add(new Argument(isText && !isOther ? text.ToString() : null, hasTemplate, source));
                if (i >= code.Length || code[i++] == ')') break;
            }
            return found;
        }

        private static bool IsPart(char c) => char.IsLetterOrDigit(c) || c == '_';

        private bool SkipComment(ref int i)
        {
            if (code[i] != '/' || i + 1 == code.Length || code[i + 1] is not ('/' or '*')) return false;
            bool isLine = code[i + 1] == '/';
            int end = code.IndexOf(isLine ? "\n" : "*/", i + 2, StringComparison.Ordinal);
            i = end < 0 ? code.Length : isLine ? end : end + 2;
            return true;
        }

        private bool SkipString(ref int i)
        {
            if (code[i] == '\'')
            {
                // A single letter, also '\'' and '\u2068'.
                i += i + 1 < code.Length && code[i + 1] == '\\' ? 3 : 2;
                while (i < code.Length && code[i] != '\'') i++;
                i++;
                return true;
            }
            if (code[i] != '"') return false;
            int start = i;
            ReadString(ref i, new StringBuilder());
            // The code inside of a text can have texts of its own.
            for (int at = code.IndexOf("${", start, i - start, StringComparison.Ordinal); at >= 0 && at < i; at = at + 2 < i ? code.IndexOf("${", at + 2, i - at - 2, StringComparison.Ordinal) : -1)
            {
                int end = at + 2;
                SkipCode(ref end);
                new Reader(code[(at + 2)..Math.Max(at + 2, end - 1)], file, texts).Scan();
            }
            return true;
        }

        /// <summary>Reads a text with its escaped letters. Returns true when it has values such as $name.</summary>
        private bool ReadString(ref int i, StringBuilder text)
        {
            bool isRaw = string.CompareOrdinal(code, i, "\"\"\"", 0, 3) == 0, hasTemplate = false;
            i += isRaw ? 3 : 1;
            while (i < code.Length)
            {
                char c = code[i];
                if (isRaw ? string.CompareOrdinal(code, i, "\"\"\"", 0, 3) == 0 : c == '"') { i += isRaw ? 3 : 1; break; }
                if (c == '$' && i + 1 < code.Length && (code[i + 1] == '{' || char.IsLetter(code[i + 1])))
                {
                    hasTemplate = true;
                    i++;
                    if (code[i] == '{') { i++; SkipCode(ref i); }
                    continue;
                }
                if (c != '\\' || isRaw) { text.Append(c); i++; continue; }
                char next = code[i + 1];
                if (next == 'u') { text.Append((char)int.Parse(code.AsSpan(i + 2, 4), NumberStyles.HexNumber, CultureInfo.InvariantCulture)); i += 6; continue; }
                text.Append(next switch { 'n' => '\n', 't' => '\t', 'r' => '\r', _ => next });
                i += 2;
            }
            return hasTemplate;
        }

        /// <summary>Goes behind the bracket that ends a block of code.</summary>
        private void SkipCode(ref int i)
        {
            for (int depth = 1; i < code.Length && depth > 0;)
            {
                if (code[i] == '"') { ReadString(ref i, new StringBuilder()); continue; }
                if (code[i] == '{') depth++;
                else if (code[i] == '}') depth--;
                i++;
            }
        }
    }
}
