using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Formats;

namespace PSMultiTools.Tools;

/// <summary>All tools of the program.</summary>
public sealed class ToolRegistry
{
    private readonly Dictionary<string, ToolInfo> tools = [];

    public IReadOnlyCollection<ToolInfo> All => tools.Values;

    public void Add(ToolInfo tool)
    {
        if (!tools.TryAdd(tool.Id, tool)) throw new InvalidOperationException($"The tool id {tool.Id} is used twice.");
    }

    public ToolInfo? Find(string id) => tools.GetValueOrDefault(id);

    public IEnumerable<ToolInfo> For(ConsoleId console) => tools.Values.Where(t => t.Consoles.Contains(console));

    /// <summary>Tools that can open a file of this kind.</summary>
    public IEnumerable<ToolInfo> Accepting(FileKind kind) => tools.Values.Where(t => t.Accepts.Contains(kind));

    /// <summary>Tools that have all words. Hits in the title come first.</summary>
    public IEnumerable<ToolInfo> Search(SearchWords words)
    {
        return tools.Values
            .Where(t => words.FitIn($"{TitlesOf(t)} {t.Description} {t.Keywords} {t.ConsolesText}"))
            .OrderByDescending(t => words.HitsIn(TitlesOf(t)))
            .ThenBy(t => t.Title, StringComparer.CurrentCultureIgnoreCase);

        // Guides and videos mostly use the English names.
        static string TitlesOf(ToolInfo tool) => $"{tool.Title} {Texts.InEnglish(tool.Title)}";
    }
}
