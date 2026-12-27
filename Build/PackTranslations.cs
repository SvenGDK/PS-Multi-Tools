using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using Microsoft.Build.Framework;
using Microsoft.Build.Utilities;

/// <summary>
/// Packs the PO files of the folder Translations for the program: "english.txt" with all English texts, and for each language a file with its translations in the same order.
/// Without comments and repeated texts they need much less space and are read faster. The build of PSMultiTools.Core runs this class, Texts.Load reads the files.
/// </summary>
public sealed class PackTranslations : Task
{
    /// <summary>Between two texts, between the plural forms of a text, and between the explanation of a text and the text itself.</summary>
    private const char TextEnd = '\0', FormEnd = '\u0001', ContextEnd = '\u0004';

    /// <summary>A value such as {0}, one word of Latin text with the signs that belong to it, and several of them in a row: "/system_ex", "*.pkg", "{0}:{1}", "2 KB", "SITE CHMOD 777 /data/file".</summary>
    private const string Value = @"\{\d+(?::[^}]*)?\}", Letter = "(?:" + Value + "|[A-Za-z0-9_])",
        Word = @"[/\\.~%$*#@+-]*" + Letter + "(?:" + Letter + @"|[/\\.:~%$*#@+=&?-]+(?=[A-Za-z0-9_{]))*(?:--|://|[/\\*+#]+)?";
    private static readonly Regex LatinWords = new Regex(@"(?<![A-Za-z0-9_{}/\\.~%$*#@+-])" + Word + "(?: " + Word + ")*");

    /// <summary>Words that stay in order without help: they begin with a letter and end with a letter or digit, or are only digits.</summary>
    private static readonly Regex PlainWord = new Regex(@"^(?:[A-Za-z](?:[A-Za-z0-9_.:/\\-]*[A-Za-z0-9])?|[0-9.,:]+)$");
    private static readonly Regex OnlyValue = new Regex("^" + Value + "$");
    private static readonly Regex Unit = new Regex("^(?:[KMGT]?i?B(?:/s)?|kbit/s|[kMG]?Hz|ms|hex)$");

    [Required]
    public ITaskItem[] Files { get; set; }

    [Required]
    public string Folder { get; set; }

    public override bool Execute()
    {
        var languages = Files.OrderBy(f => f.ItemSpec, StringComparer.Ordinal).Select(f => new KeyValuePair<string, Dictionary<string, string>>(Path.GetFileNameWithoutExtension(f.ItemSpec), Read(f.GetMetadata("FullPath")))).ToList();
        var english = new List<string>();
        var known = new HashSet<string>(StringComparer.Ordinal);
        foreach (var language in languages) english.AddRange(language.Value.Keys.Where(known.Add));
        Directory.CreateDirectory(Folder);
        Write("english", english);
        foreach (var language in languages)
        {
            bool isRightToLeft = language.Key == "ar" || language.Key == "fa";
            Write(language.Key, english.Select(t => !language.Value.TryGetValue(t, out string forms) ? "" : isRightToLeft ? KeepOrder(forms) : forms));
        }
        return !Log.HasLoggedErrors;
    }

    private void Write(string name, IEnumerable<string> texts) => File.WriteAllText(Path.Combine(Folder, name + ".txt"), string.Join(TextEnd.ToString(), texts), new UTF8Encoding(false));

    /// <summary>
    /// Puts invisible marks around Latin text inside of a text that runs from right to left. Without them "/system_ex" is shown as "system_ex/" and "2 KB" as "KB 2".
    /// A value alone needs none, because the program puts marks around every value.
    /// </summary>
    private static string KeepOrder(string text) => LatinWords.Replace(text, found =>
    {
        string[] words = found.Value.Split(' ');
        var result = new StringBuilder();
        for (int i = 0; i < words.Length;)
        {
            if (result.Length > 0) result.Append(' ');
            // "{0} KB" belongs together, "{0} PS5" are two things.
            int end = i;
            while (end < words.Length && (!OnlyValue.IsMatch(words[end]) || (end + 1 < words.Length && Unit.IsMatch(words[end + 1])))) end++;
            if (end == i) { result.Append(words[i++]); continue; }
            var part = words.Skip(i).Take(end - i).ToList();
            bool isNumberFirst = char.IsDigit(part[0][0]) && part.Count > 1;
            bool needsMarks = isNumberFirst || part.Any(w => !PlainWord.IsMatch(w));
            result.Append(needsMarks ? "\u2066" : "").Append(string.Join(" ", part)).Append(needsMarks ? "\u2069" : "");
            i = end;
        }
        return result.ToString();
    });

    /// <summary>All finished translations of a file by their English text.</summary>
    private static Dictionary<string, string> Read(string path)
    {
        var texts = new Dictionary<string, string>(StringComparer.Ordinal);
        string context = null, id = null, word = null;
        var forms = new List<string>();
        var value = new StringBuilder();
        bool isUnfinished = false;

        void EndWord()
        {
            if (word == "msgctxt") context = value.ToString();
            else if (word == "msgid") id = value.ToString();
            else if (word != null && word.StartsWith("msgstr", StringComparison.Ordinal)) forms.Add(value.ToString());
            word = null;
            value.Clear();
        }

        void EndText()
        {
            EndWord();
            if (forms.Count == 0) return;
            if (!string.IsNullOrEmpty(id) && !isUnfinished && forms.All(f => f.Length > 0)) texts[context == null ? id : context + ContextEnd + id] = string.Join(FormEnd.ToString(), forms);
            context = id = null;
            isUnfinished = false;
            forms.Clear();
        }

        foreach (string line in File.ReadLines(path))
        {
            if (line.Length == 0) { EndText(); continue; }
            if (line[0] == '#')
            {
                // A comment belongs to the next text.
                EndText();
                if (line.StartsWith("#,", StringComparison.Ordinal)) isUnfinished = line.Contains("fuzzy");
                continue;
            }
            int quote = line.IndexOf('"');
            if (quote < 0) continue;
            if (quote > 0)
            {
                string next = line.Substring(0, quote).Trim();
                EndWord();
                if (forms.Count > 0 && !next.StartsWith("msgstr", StringComparison.Ordinal)) EndText();
                word = next;
            }
            Unescape(line, quote + 1, line.LastIndexOf('"'), value);
        }
        EndText();
        return texts;
    }

    private static void Unescape(string line, int start, int end, StringBuilder target)
    {
        for (int i = start; i < end; i++)
        {
            char c = line[i];
            if (c == '\\' && i + 1 < end)
            {
                c = line[++i];
                c = c == 'n' ? '\n' : c == 't' ? '\t' : c == 'r' ? '\r' : c;
            }
            target.Append(c);
        }
    }
}
