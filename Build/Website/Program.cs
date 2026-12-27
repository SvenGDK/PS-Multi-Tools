using System.Text.Encodings.Web;
using System.Text.Json;
using PSMultiTools;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Downloads;
using PSMultiTools.Core.Languages;
using PSMultiTools.Features;
using PSMultiTools.Tools;
using static PSMultiTools.Core.Languages.Texts;

// The website shows the tools of the program with the same names and descriptions. This program writes them into www/src/data.
// check: changes nothing and fails when a file is not up to date.
if (args is not ([] or ["check"])) { Console.Error.WriteLine("Usage: Website [check]"); return 2; }

string root = AppContext.BaseDirectory;
while (!File.Exists(Path.Combine(root, "PSMultiTools.slnx"))) root = Path.GetDirectoryName(root) ?? throw new InvalidOperationException("This program has to stand in the repository.");
var options = new JsonSerializerOptions { WriteIndented = true, IndentSize = 1, NewLine = "\n", Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping, PropertyNamingPolicy = JsonNamingPolicy.CamelCase };

Texts.Use("en");
FeatureSetup.RegisterAll();
// Newer consoles come last, as on the start page of the website.
ConsoleId[] order = [ConsoleId.PS1, ConsoleId.PS2, ConsoleId.PSX, ConsoleId.PSP, ConsoleId.PS3, ConsoleId.Vita, ConsoleId.PS4, ConsoleId.PS5];
var tools = AppHost.Tools.All.OrderBy(t => t.Group).ToList();
var files = new Dictionary<string, object>
{
    ["program.json"] = new
    {
        version = AppInfo.VersionText,
        languages = Language.All.Select(l => new { code = l.Code, name = l.Name, isRightToLeft = l.IsRightToLeft }),
        consoles = order.Select(ConsoleInfo.Of).Select(c => new { id = IdOf(c.Id), name = c.Name, fullName = c.FullName, tools = AppHost.Tools.For(c.Id).Count(), downloads = DownloadCatalog.Current.Entries.Count(d => d.Console == c.Id) }),
        tools = tools.Select(t => new { id = IdFor(t), group = t.Group.ToString(), consoles = order.Where(t.Consoles.Contains).Select(IdOf), keywords = t.Keywords }),
    },
};
foreach (var language in Language.All)
{
    Texts.Use(language.Code);
    files[$"texts/{language.Code}.json"] = new
    {
        consoles = order.ToDictionary(IdOf, c => Plain(ConsoleInfo.Of(c).Description)),
        groups = Enum.GetValues<ToolGroup>().ToDictionary(g => g.ToString(), g => Plain(ToolInfo.NameOf(g))),
        tools = tools.ToDictionary(IdFor, t => new[] { Plain(t.Title), Plain(t.Description) }),
        toolCounts = order.Select(c => (Id: IdOf(c), Count: AppHost.Tools.For(c).Count())).Append((Id: "all", Count: tools.Count)).ToDictionary(c => c.Id, c => Plain(T(c.Count, $"{c.Count} tool", $"{c.Count} tools"))),
    };
}

int old = 0;
foreach (var (name, content) in files)
{
    string path = Path.Combine(root, "www", "src", "data", name), text = JsonSerializer.Serialize(content, options) + "\n";
    if (File.Exists(path) && File.ReadAllText(path).ReplaceLineEndings("\n") == text) continue;
    old++;
    if (args is ["check"]) { Console.Error.WriteLine($"www/src/data/{name} is not up to date. Run this program without an argument."); continue; }
    Directory.CreateDirectory(Path.GetDirectoryName(path)!);
    File.WriteAllText(path, text);
}
Console.WriteLine($"{tools.Count} tools, {files.Count} files, {old} changed");
return args is ["check"] && old > 0 ? 1 : 0;

static string IdOf(ConsoleId id) => id == ConsoleId.Vita ? "ps-vita" : id.ToString().ToLowerInvariant();

// "ps5.pkg.builder" is also the mark in the address of the page, so it has no dots.
static string IdFor(ToolInfo tool) => tool.Id.Replace('.', '-');

// A web page keeps the order of Latin words in Arabic texts itself.
static string Plain(string text) => text.Replace("\u2066", "").Replace("\u2067", "").Replace("\u2068", "").Replace("\u2069", "");
