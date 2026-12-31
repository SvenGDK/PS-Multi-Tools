using System.Text.RegularExpressions;
using PSMultiTools.Core.Languages;

namespace Translations;

/// <summary>
/// The texts of the installation scripts for Linux and FreeBSD: t "..." and packages "...". The scripts take the translations from one table with the code of the language, the English text and the
/// translation in each line.
/// </summary>
internal static partial class ScriptTexts
{
    private const string Folder = "Installers", Table = "Installers/Texts.tsv";

    public static void AddTexts(string root, TextList texts)
    {
        foreach (string path in Directory.EnumerateFiles(Path.Combine(root, Folder), "*.sh").Order(StringComparer.Ordinal))
        {
            string file = $"{Folder}/{Path.GetFileName(path)}";
            foreach (Match call in Call().Matches(File.ReadAllText(path)))
            {
                string text = call.Groups["text"].Value, value = call.Groups["value"].Value;
                if (text.Contains('\\')) texts.Problems.Add($"{file}: a text cannot have a backslash: {text}");
                texts.Add(new TextEntry(text, null, null, text.Contains("{0}", StringComparison.Ordinal)), file, value.Length > 0 ? [$"{{0}} = {value}"] : []);
            }
        }
    }

    /// <summary>The path of the table in the repository with the contents that it should have.</summary>
    /// <param name="translate">Gives the translation of a text, or null.</param>
    public static (string Path, string Content) Create(string root, Func<Language, string, string?> translate)
    {
        var texts = new TextList();
        AddTexts(root, texts);
        var lines = from language in Language.All
                    where language != Language.English
                    from entry in texts.Entries
                    let own = translate(language, entry.Id)
                    where own is not null
                    select $"{language.Code}\t{entry.Id}\t{own}\n";
        return (Table, string.Concat(lines));
    }

    [GeneratedRegex("""(?<![\w-])(?:t|packages) "(?<text>[^"$]+)"(?: "(?<value>[^"]*)")?""")]
    private static partial Regex Call();
}
