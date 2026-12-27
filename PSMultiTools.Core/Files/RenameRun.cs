using PSMultiTools.Core.Common;
using PSMultiTools.Core.Formats;

namespace PSMultiTools.Core.Files;

/// <summary>Calculates the new names of a list, marks conflicts and renames.</summary>
public static class RenameRun
{
    /// <summary>
    /// Sets the new name and the state of all entries. Nothing is renamed. Existing files are never replaced: such entries are conflicts.
    /// </summary>
    /// <param name="withCompanions">Covers and other files with the same name move along.</param>
    public static void Plan(IReadOnlyList<RenameItem> items, string pattern, bool withCompanions, CancellationToken token = default)
    {
        var claimed = new Dictionary<string, RenameItem>(StringComparer.OrdinalIgnoreCase);
        foreach (var item in items)
        {
            token.ThrowIfCancellationRequested();
            (item.NewName, item.Note) = ("", item.Problem ?? "");
            item.State = RenameState.Skipped;
            if (item.Info is not { } info || item.Problem is not null) continue;
            if (NamePattern.Apply(pattern, info, item.Stem, () => info.Console == Consoles.ConsoleId.PS3 ? RedumpTitles.Find(info.Id, item.Size, info.Version) : null, out string? problem) is not { } stem)
            {
                item.Note = problem!;
                continue;
            }
            item.NewName = stem + item.Ending;
            var moves = MovesOf(item, withCompanions);
            if (moves.All(m => m.From == m.To)) { item.State = RenameState.Unchanged; claimed.TryAdd(item.Path, item); continue; }

            if (!item.IsIncluded) { item.State = RenameState.Excluded; continue; }
            item.State = RenameState.Ready;
            foreach (var (from, to) in moves.Where(m => m.From != m.To))
            {
                if (claimed.TryGetValue(to, out var other)) SetConflict(item, T($"Same name as {other.Name}. Fields such as {{Version}} or {{Name}} tell them apart."));
                else if (Exists(to) && !IsSameEntry(from, to)) SetConflict(item, T($"Already exists: {Path.GetFileName(to)}"));
            }
            if (item.State == RenameState.Ready) foreach (var (_, to) in moves) claimed.TryAdd(to, item);
        }

        static void SetConflict(RenameItem item, string note) => (item.State, item.Note) = (RenameState.Conflict, note);
    }

    /// <summary>
    /// Renames the entries that are ready. An error with one entry does not stop the others.
    /// </summary>
    /// <returns>Number of renamed and of failed entries.</returns>
    public static (int Renamed, int Failed) Run(IReadOnlyList<RenameItem> items, bool withCompanions, RenameHistory history, Operation operation)
    {
        var ready = items.Where(i => i.State == RenameState.Ready).ToList();
        if (ready.Count == 0) return (0, 0);
        int renamed = 0, failed = 0;
        // The history of the run before is only given up when something was renamed.
        StreamWriter? notes = null;
        try
        {
            for (int i = 0; i < ready.Count; i++) RenameOne(ready[i], i);
        }
        finally { notes?.Dispose(); }
        operation.Report(1, 1);
        return (renamed, failed);

        void RenameOne(RenameItem item, int i)
        {
            operation.Report(i, ready.Count, item.Name);
            string before = item.Path;
            try
            {
                var steps = Rename(item, withCompanions, i);
                notes ??= history.Begin();
                foreach (var step in steps) RenameHistory.Note(notes, step);
                renamed++;
                item.State = RenameState.Done;
                operation.Log($"{before} -> {item.Name}");
            }
            catch (Exception ex) when (ex is UserException or IOException or UnauthorizedAccessException)
            {
                failed++;
                item.State = RenameState.Failed;
                item.Note = ex is UnauthorizedAccessException ? T("Access denied. Close programs that use it, or check your permissions for this folder.") : UserException.Describe(ex);
                operation.Log(Titled(before, item.Note));
            }
        }
    }

    internal static bool Exists(string path) => File.Exists(path) || Directory.Exists(path);

    /// <summary>True when only upper and lower case differ and both names are the same file for the system.</summary>
    internal static bool IsSameEntry(string a, string b) => RenameFiles.PathComparer.Equals(a, b);

    /// <summary>Moves the files of one entry and runs a last step. When anything fails, all of them get their old names again.</summary>
    internal static void MoveAll(IReadOnlyList<(string From, string To)> moves, Action? last)
    {
        int done = 0;
        try
        {
            for (; done < moves.Count; done++)
            {
                var (from, to) = moves[done];
                if (Exists(to) && !IsSameEntry(from, to)) throw new UserException(T($"{Path.GetFileName(to)} already exists."));
                Move(from, to);
            }
            last?.Invoke();
        }
        catch
        {
            while (--done >= 0)
            {
                try { Move(moves[done].To, moves[done].From); }
                catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { App.AppLog.Error($"{moves[done].To} could not get its old name again", ex); }
            }
            throw;
        }

        static void Move(string from, string to)
        {
            if (Directory.Exists(from)) Directory.Move(from, to);
            else File.Move(from, to, overwrite: false);
        }
    }

    /// <returns>What has to be noted for undo.</returns>
    private static List<HistoryStep> Rename(RenameItem item, bool withCompanions, int entry)
    {
        var moves = MovesOf(item, withCompanions).Where(m => m.From != m.To).ToList();
        string target = Path.Combine(item.Folder, item.NewName);
        byte[]? sheet = item.Kind == FileKind.Cue ? File.ReadAllBytes(item.Path) : null;
        var tracks = sheet is null ? [] : RenameFiles.TrackNames(item.Sheet, NewStemOf(item));
        MoveAll(moves, sheet is null ? null : () => OutputFile.WriteAllBytes(target, RenameFiles.ReplaceNames(sheet, tracks)));

        List<HistoryStep> steps = [.. moves.Select(m => new HistoryStep(entry, m.To, m.From))];
        if (sheet is not null) steps.Add(new HistoryStep(entry, target, Content: sheet));
        var names = moves.ToDictionary(m => m.From, m => m.To);
        item.Parts = [.. item.Parts.Select(p => names.GetValueOrDefault(p, p))];
        item.Companions = [.. item.Companions.Select(p => names.GetValueOrDefault(p, p))];
        string stem = NewStemOf(item);
        (item.Path, item.Stem) = (target, stem);
        return steps;
    }

    /// <summary>Everything that gets a new name together with the entry. The entry itself is the last one.</summary>
    private static List<(string From, string To)> MovesOf(RenameItem item, bool withCompanions)
    {
        string folder = item.Folder, stem = NewStemOf(item);
        var moves = new List<(string From, string To)>();
        if (item.Kind == FileKind.Cue)
        {
            // Sheets of other folders are possible, their files stay where they are.
            moves.AddRange(RenameFiles.TrackNames(item.Sheet, stem).Select(t => (t.From, Path.Combine(Path.GetDirectoryName(t.From)!, t.To))));
        }
        else moves.AddRange(item.Parts.Select(p => (p, Path.Combine(folder, RenameFiles.NewNameFor(p, item.Stem, stem)))));
        if (withCompanions) moves.AddRange(item.Companions.Select(c => (c, Path.Combine(folder, RenameFiles.NewNameFor(c, item.Stem, stem)))));
        moves.Add((item.Path, Path.Combine(folder, item.NewName)));
        return moves;
    }

    private static string NewStemOf(RenameItem item) => item.NewName[..(item.NewName.Length - item.Ending.Length)];
}
