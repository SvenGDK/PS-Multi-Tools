using System.Text.RegularExpressions;
using PSMultiTools.Core.Languages;
using Translations;

// Without argument: writes the texts of the program into all files of the folder Translations and keeps the translations. Then writes the texts for the menus of Linux and macOS.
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

var texts = SourceScanner.Scan(root);
int errors = texts.Problems.Count;
foreach (string problem in texts.Problems) Console.Error.WriteLine(problem);

var complete = new Dictionary<string, HashSet<(string, string?)>>();
var plain = new Dictionary<(string Code, string Id), string>();
foreach (var language in Language.All.Where(l => l != Language.English).OrderBy(l => l.Parent is null ? 0 : 1))
{
    string path = Path.Combine(folder, language.Code + ".po");
    var file = PoFile.Load(path);
    // A variant such as Latin American Spanish only has the texts that differ. The others come from its parent.
    var fromParent = language.Parent is { } parent ? complete[parent] : [];
    int missing = 0;
    var ready = complete[language.Code] = [];
    foreach (var entry in texts.Entries)
    {
        if (file.Find(entry) is not { IsComplete: true } translation)
        {
            if (fromParent.Contains(entry.Key)) ready.Add(entry.Key); else missing++;
            continue;
        }
        ready.Add(entry.Key);
        if (entry is { Context: null, Plural: null }) plain[(language.Code, entry.Id)] = translation.Forms[0];
        foreach (string problem in Compare(entry, translation.Forms, language)) { errors++; Console.Error.WriteLine($"{language.Code}: {problem}\n    {entry.Id}\n    {string.Join(" | ", translation.Forms)}"); }
    }
    Console.WriteLine($"{language.Code,-8} {texts.Entries.Count - missing} of {texts.Entries.Count} texts");
    if (isCheck) errors += missing; else file.Save(path, language, texts.Entries, own: language.Parent is not null);
}
foreach (var (path, content) in SystemFiles.Create(root, (l, id) => plain.GetValueOrDefault((l.Code, id)) ?? (l.Parent is { } parent ? plain.GetValueOrDefault((parent, id)) : null)))
{
    if (SystemFiles.Current(root, path) == content) continue;
    if (isCheck) { errors++; Console.Error.WriteLine($"{path} is not up to date. Run this program without an argument."); continue; }
    Directory.CreateDirectory(Path.GetDirectoryName(Path.Combine(root, path))!);
    File.WriteAllText(Path.Combine(root, path), content);
}
Console.WriteLine($"{texts.Entries.Count} texts, {texts.Entries.Sum(e => e.Id.Split(' ').Length)} words, {errors} problems");
return errors == 0 ? 0 : 1;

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
