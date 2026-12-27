using System.Text.Json;
using System.Text.Json.Serialization;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Files;

/// <summary>Notes every rename of the last run in a file, so it can be undone, also after a restart of the program.</summary>
public sealed class RenameHistory(string file)
{
    /// <summary>The history of the program.</summary>
    public static RenameHistory Default => new(Path.Combine(AppPaths.UserData, "rename-history.jsonl"));

    /// <summary>Number of renamed entries that can be undone.</summary>
    public int Count => ReadSteps().Select(s => s.Entry).Distinct().Count();

    /// <summary>
    /// Gives everything its old name again. Entries that cannot be undone, for example because the old name is taken, stay in the history.
    /// </summary>
    /// <returns>Number of undone entries and the messages about the others.</returns>
    public (int Undone, IReadOnlyList<string> Problems) Undo(Operation operation)
    {
        // The last entry comes first, because it may have got a name that an earlier one gave up.
        var entries = ReadSteps().GroupBy(s => s.Entry).Select(g => g.ToList()).Reverse().ToList();
        var problems = new List<string>();
        var remaining = new List<HistoryStep>();
        int next = 0;
        try
        {
            for (; next < entries.Count; next++)
            {
                string name = entries[next][^1].To;
                operation.Report(next, entries.Count, Path.GetFileName(name));
                try { UndoEntry(entries[next], operation); }
                catch (Exception ex) when (ex is UserException or IOException or UnauthorizedAccessException)
                {
                    problems.Add(Titled(name, UserException.Describe(ex)));
                    remaining.InsertRange(0, entries[next]);
                }
            }
        }
        finally
        {
            // After a cancellation the other entries can still be undone.
            for (; next < entries.Count; next++) remaining.InsertRange(0, entries[next]);
            if (remaining.Count == 0) File.Delete(file);
            else OutputFile.WriteAllText(file, string.Concat(remaining.Select(s => JsonSerializer.Serialize(s, HistoryJson.Default.HistoryStep) + "\n")));
        }
        return (entries.Count - problems.Count, problems);
    }

    private static void UndoEntry(List<HistoryStep> steps, Operation operation)
    {
        var moves = steps.Where(s => s.From is not null).Select(s => (From: s.To, To: s.From!)).Reverse().ToList();
        var changed = steps.Find(s => s.Content is not null);
        // The changed file has its old name when its old content is written.
        string? path = changed is null ? null : moves.Find(m => m.From == changed.To).To ?? changed.To;
        RenameRun.MoveAll(moves, path is null ? null : () => OutputFile.WriteAllBytes(path, changed!.Content!));
        foreach (var (from, to) in moves) operation.Log($"{from} -> {Path.GetFileName(to)}");
    }

    /// <summary>Starts a new history. The old one is replaced.</summary>
    internal StreamWriter Begin()
    {
        Folders.Create(Path.GetDirectoryName(file)!);
        return new StreamWriter(file, append: false) { AutoFlush = true, NewLine = "\n" };
    }

    internal static void Note(StreamWriter history, HistoryStep step) => history.WriteLine(JsonSerializer.Serialize(step, HistoryJson.Default.HistoryStep));

    private List<HistoryStep> ReadSteps()
    {
        var steps = new List<HistoryStep>();
        if (!File.Exists(file)) return steps;
        foreach (string line in File.ReadLines(file))
        {
            // The last line is incomplete when the program was closed in the middle of a run.
            try { if (JsonSerializer.Deserialize(line, HistoryJson.Default.HistoryStep) is { } step) steps.Add(step); }
            catch (JsonException) { break; }
        }
        return steps;
    }
}

/// <summary>One step of a run: a new name, or the old content of a CUE sheet that was changed.</summary>
/// <param name="Entry">Number of the entry in the run. An entry can have several files.</param>
/// <param name="To">Present path.</param>
/// <param name="From">Old path, null for a changed content.</param>
/// <param name="Content">Old content of the file.</param>
internal sealed record HistoryStep(int Entry, string To, string? From = null, byte[]? Content = null);

[JsonSerializable(typeof(HistoryStep))]
[JsonSourceGenerationOptions(PropertyNamingPolicy = JsonKnownNamingPolicy.CamelCase, DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull)]
internal sealed partial class HistoryJson : JsonSerializerContext;
