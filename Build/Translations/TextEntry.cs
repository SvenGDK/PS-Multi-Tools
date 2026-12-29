namespace Translations;

/// <summary>A text of the program with everything that helps to translate it.</summary>
/// <param name="Id">The English text. {0}, {1} and so on stand for values.</param>
/// <param name="Plural">The English text for several things, or null.</param>
/// <param name="Context">Tells which meaning of a word is meant, or null.</param>
/// <param name="IsFormat">True when the text has places for values.</param>
internal sealed record TextEntry(string Id, string? Plural, string? Context, bool IsFormat)
{
    /// <summary>What the values are.</summary>
    public SortedSet<string> Notes { get; } = new(StringComparer.Ordinal);

    public List<string> Files { get; } = [];

    /// <summary>What makes a text different from all others.</summary>
    public (string Id, string? Context) Key => (Id, Context);
}

/// <summary>All texts in the order of the source code.</summary>
internal sealed class TextList
{
    private readonly Dictionary<(string, string?), TextEntry> known = [];

    public List<TextEntry> Entries { get; } = [];

    public List<string> Problems { get; } = [];

    public void Add(TextEntry entry, string file, params IEnumerable<string> notes)
    {
        if (!entry.Id.Any(char.IsLetter)) return;
        if (!known.TryGetValue(entry.Key, out var first))
        {
            known.Add(entry.Key, first = entry);
            Entries.Add(entry);
        }
        else if (first.Plural != entry.Plural) Problems.Add($"{file}: \"{entry.Id}\" is used with and without a number, or with two different texts for several things.");
        foreach (string note in notes) if (first.Notes.Count < 8) first.Notes.Add(note);
        if (!first.Files.Contains(file)) first.Files.Add(file);
    }

    /// <summary>Adds the texts of another program. A text that both have keeps the places and notes that it has here.</summary>
    public void AddMissing(TextList others)
    {
        foreach (var entry in others.Entries)
        {
            if (known.TryAdd(entry.Key, entry)) Entries.Add(entry);
            else if (known[entry.Key].Plural != entry.Plural) Problems.Add($"{entry.Files[0]}: \"{entry.Id}\" is used with and without a number, or with two different texts for several things.");
        }
        Problems.AddRange(others.Problems);
    }
}
