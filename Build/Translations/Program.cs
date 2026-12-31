using System.Text.RegularExpressions;
using PSMultiTools.Core.Languages;
using Translations;

// Without argument: writes the texts of the program into all files of the folder Translations, and those of the guides into Translations/Guides, and keeps the translations. Then writes the texts for the menus of Linux and macOS and for the installation scripts.
// check: changes nothing and fails when a file is not up to date, or a translation is missing or has other values than the English text.
// library folder: reads the messages of LibProsperoPkg from its source code, needed after an update of the library.
bool isCheck = args is ["check"];
if (args.Length > 0 && !isCheck && args is not ["library", _]) { Console.Error.WriteLine("Usage: Translations [check | library <folder with the source code of LibProsperoPkg>]"); return 2; }

string root = AppContext.BaseDirectory;
while (!File.Exists(Path.Combine(root, "PSMultiTools.slnx"))) root = Path.GetDirectoryName(root) ?? throw new InvalidOperationException("This program has to stand in the repository.");
string folder = Path.Combine(root, "Translations");

if (args is ["library", var library])
{
    var messages = LibraryScanner.Scan(library);
    File.WriteAllLines(Path.Combine(root, LibraryScanner.ListFile), ["# Messages of LibProsperoPkg, written by this program: dotnet run --project Build/Translations -- library <folder>", .. messages]);
    Console.WriteLine($"{messages.Count} messages of the library");
}

int errors = 0;
var texts = SourceScanner.Scan(root);
var plain = Translate(texts, folder, "texts");
string? Translated(Language language, string id) => plain.GetValueOrDefault((language.Code, id)) ?? (language.Parent is { } parent ? plain.GetValueOrDefault((parent, id)) : null);
foreach (var (path, content) in SystemFiles.Create(root, Translated)) Write(path, content);
var (table, lines) = ScriptTexts.Create(root, Translated);
Write(table, lines);

var guideTexts = Guides.Scan(root);
var guides = Translate(guideTexts, Path.Combine(root, Guides.Folder), "texts of the guides", Guides.Compare);
foreach (var language in Language.All.Where(l => l != Language.English))
{
    string? Own(string text) => guides.GetValueOrDefault((language.Code, text)) ?? (language.Parent is { } parent ? guides.GetValueOrDefault((parent, text)) : null);
    var files = Guides.Create(root, language, Own);
    foreach (var (path, content) in files) Write(path, content);
    string own = Path.Combine(root, "Docs", language.Code);
    foreach (string old in Directory.Exists(own) ? Directory.EnumerateFiles(own, "*.md") : [])
    {
        string path = Path.GetRelativePath(root, old).Replace('\\', '/');
        if (files.ContainsKey(path)) continue;
        if (isCheck) { errors++; Console.Error.WriteLine($"{path} has no English guide any more. Run this program without an argument."); } else File.Delete(old);
    }
}
int all = texts.Entries.Count + guideTexts.Entries.Count, words = texts.Entries.Concat(guideTexts.Entries).Sum(e => e.Id.Split(' ').Length);
Console.WriteLine($"{all} texts, {words} words, {errors} problems");
return errors == 0 ? 0 : 1;

// Writes the texts into the files of all languages and keeps the translations, or only checks the files. Returns the translations by language and English text.
Dictionary<(string Code, string Id), string> Translate(TextList list, string folder, string name, Func<string, string, IEnumerable<string>>? compare = null)
{
    errors += list.Problems.Count;
    foreach (string problem in list.Problems) Console.Error.WriteLine(problem);
    var complete = new Dictionary<string, HashSet<(string, string?)>>();
    var plain = new Dictionary<(string Code, string Id), string>();
    Directory.CreateDirectory(folder);
    foreach (var language in Language.All.Where(l => l != Language.English).OrderBy(l => l.Parent is null ? 0 : 1))
    {
        string path = Path.Combine(folder, language.Code + ".po");
        var file = PoFile.Load(path);
        // A variant such as Latin American Spanish only has the texts that differ. The others come from its parent.
        var fromParent = language.Parent is { } parent ? complete[parent] : [];
        int missing = 0;
        var ready = complete[language.Code] = [];
        foreach (var entry in list.Entries)
        {
            if (file.Find(entry) is not { IsComplete: true } translation)
            {
                if (fromParent.Contains(entry.Key)) ready.Add(entry.Key); else missing++;
                continue;
            }
            ready.Add(entry.Key);
            if (entry is { Context: null, Plural: null }) plain[(language.Code, entry.Id)] = translation.Forms[0];
            foreach (string problem in Compare(entry, translation.Forms, language).Concat(compare?.Invoke(entry.Id, translation.Forms[0]) ?? []))
            {
                errors++;
                Console.Error.WriteLine($"{language.Code}: {problem}\n    {entry.Id}\n    {string.Join(" | ", translation.Forms)}");
            }
        }
        Console.WriteLine($"{language.Code,-8} {list.Entries.Count - missing} of {list.Entries.Count} {name}");
        if (isCheck) errors += missing; else file.Save(path, language, list.Entries, own: language.Parent is not null);
    }
    return plain;
}

// Writes a file that comes from the translations, or only checks it.
void Write(string path, string content)
{
    if (SystemFiles.Current(root, path) == content) return;
    if (isCheck) { errors++; Console.Error.WriteLine($"{path} is not up to date. Run this program without an argument."); return; }
    Directory.CreateDirectory(Path.GetDirectoryName(Path.Combine(root, path))!);
    File.WriteAllText(Path.Combine(root, path), content);
}

static IEnumerable<string> Compare(TextEntry entry, string[] forms, Language language)
{
    if (forms.Length != (entry.Plural is null ? 1 : language.PluralForms)) { yield return $"{forms.Length} plural forms instead of {language.PluralForms}"; yield break; }
    var wanted = Values(entry.Plural ?? entry.Id);
    foreach (string form in forms)
    {
        var found = Values(form);
        // "One file" does not need the number.
        if (entry.IsFormat && (!found.IsSubsetOf(wanted) || wanted.Except(found).Count() > (entry.Plural is null ? 0 : 1))) yield return "other values";
        if (form.Length > 0 && (char.IsWhiteSpace(form[0]) != char.IsWhiteSpace(entry.Id[0]) || char.IsWhiteSpace(form[^1]) != char.IsWhiteSpace(entry.Id[^1]))) yield return "a space at the start or end";
        if (form.Count(c => c == '\n') != entry.Id.Count(c => c == '\n')) yield return "other line breaks";
    }
}

static HashSet<string> Values(string text) => [.. Regex.Matches(text.Replace("{{", "").Replace("}}", ""), @"\{\d+(:[^}]*)?\}").Select(m => m.Value)];
