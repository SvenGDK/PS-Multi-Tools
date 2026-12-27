using System.Text;
using PSMultiTools.Core.Languages;

namespace Translations;

/// <summary>A PO file with its translations. Texts that are not in the program any more disappear when it is written.</summary>
internal sealed class PoFile
{
    private readonly Dictionary<(string Id, string? Context), Translation> translations = [];

    /// <param name="Forms">The translated text, one for each plural form of the language.</param>
    /// <param name="Remarks">Notes of the translators ("# ...").</param>
    /// <param name="IsUnfinished">Marked as "fuzzy": the program does not use it.</param>
    public sealed record Translation(string[] Forms, IReadOnlyList<string> Remarks, bool IsUnfinished)
    {
        public bool IsComplete => !IsUnfinished && Forms.All(f => f.Length > 0);
    }

    public Translation? Find(TextEntry entry) => translations.GetValueOrDefault(entry.Key);

    public static PoFile Load(string path)
    {
        var file = new PoFile();
        if (!File.Exists(path)) return file;
        var remarks = new List<string>();
        var forms = new List<string>();
        string? context = null, id = null, word = null;
        bool isUnfinished = false;
        var text = new StringBuilder();

        void EndWord()
        {
            if (word == "msgctxt") context = text.ToString();
            else if (word == "msgid") id = text.ToString();
            else if (word?.StartsWith("msgstr", StringComparison.Ordinal) == true) forms.Add(text.ToString());
            (word, _) = (null, text.Clear());
        }

        void EndEntry()
        {
            EndWord();
            if (forms.Count == 0) return;
            if (id is { Length: > 0 }) file.translations[(id, context)] = new Translation([.. forms], [.. remarks], isUnfinished);
            (context, id, isUnfinished) = (null, null, false);
            forms.Clear();
            remarks.Clear();
        }

        foreach (string line in File.ReadLines(path))
        {
            if (line.Length == 0) { EndEntry(); continue; }
            if (line[0] == '#')
            {
                EndEntry();
                if (line.StartsWith("#,", StringComparison.Ordinal)) isUnfinished = line.Contains("fuzzy", StringComparison.Ordinal);
                else if (line == "#" || line.StartsWith("# ", StringComparison.Ordinal)) remarks.Add(line);
                continue;
            }
            int quote = line.IndexOf('"');
            if (quote > 0)
            {
                EndWord();
                word = line[..quote].Trim();
                if (forms.Count > 0 && !word.StartsWith("msgstr", StringComparison.Ordinal)) { string next = word; word = null; EndEntry(); word = next; }
            }
            text.Append(Unescape(line[(quote + 1)..line.LastIndexOf('"')]));
        }
        EndEntry();
        return file;
    }

    /// <summary>Writes all texts of the program with the known translations.</summary>
    /// <param name="own">Texts that a language with a parent translates itself. The others come from the parent.</param>
    public void Save(string path, Language language, IReadOnlyList<TextEntry> texts, bool own)
    {
        var output = new StringBuilder();
        output.Append($"# {language.Name}: texts of PS Multi Tools\n# How to translate: Docs/Translations.md\nmsgid \"\"\nmsgstr \"\"\n");
        foreach (string line in new[]
                 {
                     "Project-Id-Version: PS Multi Tools", $"Language: {language.Code.Replace('-', '_')}", "MIME-Version: 1.0", "Content-Type: text/plain; charset=UTF-8", "Content-Transfer-Encoding: 8bit",
                     $"Plural-Forms: {Plurals.Describe(language.Plural)}",
                 }) output.Append($"\"{line}\\n\"\n");
        foreach (var entry in texts)
        {
            var known = Find(entry);
            if (own && known is null) continue;
            output.Append('\n');
            foreach (string remark in known?.Remarks ?? []) output.Append(remark).Append('\n');
            foreach (string note in entry.Notes.Where(n => n.Length > 0)) output.Append("#. ").Append(note).Append('\n');
            foreach (string file in entry.Files.Take(3)) output.Append("#: ").Append(file).Append('\n');
            string flags = (known?.IsUnfinished == true ? ", fuzzy" : "") + (entry.IsFormat ? ", csharp-format" : "");
            if (flags.Length > 0) output.Append('#').Append(flags).Append('\n');
            if (entry.Context is { } context) Write(output, "msgctxt", context);
            Write(output, "msgid", entry.Id);
            if (entry.Plural is null) { Write(output, "msgstr", known?.Forms[0] ?? ""); continue; }
            Write(output, "msgid_plural", entry.Plural);
            for (int i = 0; i < language.PluralForms; i++) Write(output, $"msgstr[{i}]", known?.Forms.Length > i ? known.Forms[i] : "");
        }
        byte[] data = new UTF8Encoding(false).GetBytes(output.ToString());
        if (!File.Exists(path) || !File.ReadAllBytes(path).AsSpan().SequenceEqual(data)) File.WriteAllBytes(path, data);
    }

    private static void Write(StringBuilder output, string word, string text)
        => output.Append(word).Append(" \"").Append(text.Replace("\\", "\\\\").Replace("\"", "\\\"").Replace("\n", "\\n").Replace("\t", "\\t").Replace("\r", "\\r")).Append("\"\n");

    private static string Unescape(string text)
    {
        if (!text.Contains('\\')) return text;
        var result = new StringBuilder(text.Length);
        for (int i = 0; i < text.Length; i++)
            result.Append(text[i] == '\\' && i + 1 < text.Length ? text[++i] switch { 'n' => '\n', 't' => '\t', 'r' => '\r', var c => c } : text[i]);
        return result.ToString();
    }
}
